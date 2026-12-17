"""Fine-tunes Shenava Koochik on Inzo's recordings (CPU is fine).

Only the CTC head (the one the app uses) and the last encoder layers learn, slowly; the rest
stays as it was. A little general Persian (FLEURS) is mixed in so it doesn't forget. After each
round it checks: our held-out speaker (must improve) and FLEURS (must not get worse) — the best
round is saved as koochik-inzo.nemo.

    python train.py                 # full run
    python train.py --quick         # 1 short round, to see everything works (~10 min)

With noise/ present (noise-16k.tar.gz from the release), most clips get background noise mixed
in (cars, streets, cafés, people talking) and the result is checked on noisy clips too.
"""
import argparse
import json
import random
import time

import torch
import torch.nn.functional as F

from common import load_model, read_manifest, load_audio, fleurs, forward_ctc, blank_id, evaluate, Noise

p = argparse.ArgumentParser()
p.add_argument('--epochs', type=int, default=6)
p.add_argument('--lr', type=float, default=2e-5)
p.add_argument('--layers', type=int, default=4, help='last encoder layers that learn')
p.add_argument('--batch', type=int, default=6)
p.add_argument('--fleurs_train', type=int, default=500)
p.add_argument('--fleurs_test', type=int, default=200)
p.add_argument('--quick', action='store_true')
p.add_argument('--clean', type=float, default=0.3, help='share of clips left without noise')
a = p.parse_args()
if a.quick:
    a.epochs, a.fleurs_train, a.fleurs_test = 1, 40, 40

torch.manual_seed(0)
random.seed(0)
torch.set_num_threads(max(1, torch.get_num_threads()))

print('== loading the base model')
m = load_model()
train = read_manifest('train.jsonl')
test_ours = read_manifest('test_ours.jsonl')
if a.quick:
    train, test_ours = train[:60], test_ours[:30]
print('== FLEURS Persian')
fl_train = fleurs('train', a.fleurs_train)
fl_test = fleurs('test', a.fleurs_test, seed=2)

# babble voices come from FLEURS clips that are in neither the training nor the test slice
noise = Noise(fleurs('train', 60, seed=99))
noisy_test = []
if noise.ok():
    # the same noisy test every run (fixed seed): our held-out speaker at 0–10 dB under noise
    tn = Noise(fleurs('train', 60, seed=99), seed=123)
    for r0 in test_ours:
        noisy_test.append({'array': tn.mix(load_audio(r0['audio']), tn.rnd.uniform(0, 10)), 'text': r0['text']})
    print(f'== noise: {len(noise.files)} recordings + Persian babble')
else:
    print('== noise: none (noise/ not here) — clean training')

print('== before training')
base_ours, _ = evaluate(m, test_ours)
base_fl, _ = evaluate(m, fl_test)
base_noisy = evaluate(m, noisy_test)[0] if noisy_test else None
print(f'   our held-out speaker WER {base_ours}%   FLEURS WER {base_fl}%' + (f'   in noise {base_noisy}%' if noisy_test else ''))

# what learns: the CTC head + the last N encoder layers; everything else frozen
for prm in m.parameters():
    prm.requires_grad = False
for prm in m.ctc_decoder.parameters():
    prm.requires_grad = True
for layer in m.encoder.layers[-a.layers:]:
    for prm in layer.parameters():
        prm.requires_grad = True
learn = [prm for prm in m.parameters() if prm.requires_grad]
print(f'   learning {sum(x.numel() for x in learn) / 1e6:.1f}M of {sum(x.numel() for x in m.parameters()) / 1e6:.1f}M parameters')
opt = torch.optim.AdamW(learn, lr=a.lr, weight_decay=1e-3)

items = [{'audio': r['audio'], 'text': r['text'], 'duration': r['duration']} for r in train] + fl_train
blank = blank_id(m)
best = (base_ours, base_fl)
best_noisy = base_noisy
log = []

for ep in range(1, a.epochs + 1):
    m.train()
    # the frozen parts stay in eval mode (no dropout / batch-norm drift there)
    m.preprocessor.eval()
    for i, layer in enumerate(m.encoder.layers):
        layer.train(i >= len(m.encoder.layers) - a.layers)
    random.shuffle(items)
    # similar lengths together → less padding, faster on CPU
    items.sort(key=lambda x: x['duration'] + random.random())
    batches = [items[i:i + a.batch] for i in range(0, len(items), a.batch)]
    random.shuffle(batches)
    t0, tot, n = time.time(), 0.0, 0
    for bi, b in enumerate(batches, 1):
        audio = [x['array'] if 'array' in x else load_audio(x['audio']) for x in b]
        if noise.ok():
            audio = [x if random.random() < a.clean else noise.mix(x, random.uniform(-2, 20)) for x in audio]
        tgt = [m.tokenizer.text_to_ids(x['text']) for x in b]
        keep = [i for i, t in enumerate(tgt) if t]
        if not keep:
            continue
        audio = [audio[i] for i in keep]
        tgt = [tgt[i] for i in keep]
        logp, elen = forward_ctc(m, audio, train=True)
        flat = torch.tensor([t for s in tgt for t in s], dtype=torch.long)
        tlen = torch.tensor([len(s) for s in tgt], dtype=torch.long)
        loss = F.ctc_loss(logp.transpose(0, 1), flat, elen, tlen, blank=blank, zero_infinity=True)
        opt.zero_grad()
        loss.backward()
        torch.nn.utils.clip_grad_norm_(learn, 1.0)
        opt.step()
        tot += loss.item()
        n += 1
        if bi % 20 == 0:
            el = time.time() - t0
            print(f'   round {ep}  {bi}/{len(batches)}  loss {tot / n:.3f}  ~{el / bi * (len(batches) - bi) / 60:.0f} min left in this round')
    ours, _ = evaluate(m, test_ours)
    fl, _ = evaluate(m, fl_test)
    nz = evaluate(m, noisy_test)[0] if noisy_test else None
    log.append({'round': ep, 'loss': round(tot / max(n, 1), 3), 'ours': ours, 'fleurs': fl, 'noisy': nz})
    print(f'== round {ep}: our held-out WER {ours}% (was {base_ours}%)   FLEURS {fl}% (was {base_fl}%)'
          + (f'   in noise {nz}% (was {base_noisy}%)' if nz is not None else ''))
    # with noise: the score is clean + noisy together (noisy must improve, clean must not get worse
    # than the base by more than half a point); FLEURS never more than half a point worse
    if nz is not None:
        good = (best_noisy is None or nz + ours < best_noisy + best[0]) and ours <= base_ours + 0.5 and fl <= base_fl + 0.5
    else:
        good = ours < best[0] and fl <= base_fl + 0.5
    if good:
        best = (ours, fl)
        best_noisy = nz
        m.save_to('koochik-inzo.nemo')
        print('   saved: koochik-inzo.nemo')

json.dump({'base': {'ours': base_ours, 'fleurs': base_fl, 'noisy': base_noisy}, 'rounds': log, 'best': {'ours': best[0], 'fleurs': best[1], 'noisy': best_noisy}},
          open('result.json', 'w'), ensure_ascii=False, indent=1)
print('\n================ RESULT ================')
print(f'base model      : our speaker {base_ours}%   FLEURS {base_fl}%')
print(f'best trained    : our speaker {best[0]}%   FLEURS {best[1]}%' + (f'   in noise {best_noisy}% (was {base_noisy}%)' if noisy_test else ''))
if best[0] < base_ours or (noisy_test and best_noisy is not None and base_noisy is not None and best_noisy < base_noisy):
    print('next: python export.py')
else:
    print('no round was better — keep the current model (nothing to export)')
