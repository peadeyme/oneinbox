"""Shared bits: loading the model, the data, CTC greedy decoding, WER."""
import json
import os
import re
import random

import numpy as np
import soundfile as sf
import torch

HERE = os.path.dirname(os.path.abspath(__file__))
BASE_REPO = 'Reza2kn/Shenava-Koochik-v1.0'
BASE_FILE = 'shenava-koochik-v1.0.nemo'
CONTEXT = [70, 13]          # the context the published model is decoded with


def load_model(path=None):
    """The base model (base/shenava-koochik-v1.0.nemo, from the GitHub release), or one you trained."""
    from nemo.collections.asr.models import ASRModel
    path = path or os.path.join(HERE, 'base', BASE_FILE)
    m = ASRModel.restore_from(path, map_location='cpu')
    if hasattr(m.encoder, 'set_default_att_context_size'):
        m.encoder.set_default_att_context_size(CONTEXT)
    m.eval()
    return m


def read_manifest(name):
    rows = []
    with open(os.path.join(HERE, 'data', name), encoding='utf-8') as f:
        for line in f:
            line = line.strip()
            if line:
                r = json.loads(line)
                r['audio'] = os.path.join(HERE, 'data', r['audio_filepath'])
                rows.append(r)
    return rows


def load_audio(path):
    a, sr = sf.read(path, dtype='float32')
    if a.ndim > 1:
        a = a.mean(axis=1)
    if sr != 16000:
        import librosa
        a = librosa.resample(a, orig_sr=sr, target_sr=16000)
    return a


def fleurs(split, n, seed=1):
    """A slice of Google FLEURS Persian (CC-BY-4.0, in fleurs/ from the GitHub release): checks the
    model didn't forget general Persian, and a little of it is mixed into training."""
    rows = []
    with open(os.path.join(HERE, 'fleurs', f'{split}.jsonl'), encoding='utf-8') as f:
        for line in f:
            if line.strip():
                r = json.loads(line)
                r['audio'] = os.path.join(HERE, 'fleurs', r['audio_filepath'])
                rows.append(r)
    random.Random(seed).shuffle(rows)
    return rows[:n]


def blank_id(m):
    return m.ctc_decoder.num_classes_with_blank - 1


def forward_ctc(m, batch_audio, train=False):
    """Audio list → CTC log-probs (B, T, V+1) and lengths."""
    lens = torch.tensor([len(a) for a in batch_audio], dtype=torch.long)
    x = torch.zeros(len(batch_audio), int(lens.max()))
    for i, a in enumerate(batch_audio):
        x[i, :len(a)] = torch.from_numpy(a)
    feats, flen = m.preprocessor(input_signal=x, length=lens)
    if train and getattr(m, 'spec_augmentation', None) is not None:
        feats = m.spec_augmentation(input_spec=feats, length=flen)
    enc, elen = m.encoder(audio_signal=feats, length=flen)
    logp = m.ctc_decoder(encoder_output=enc)
    return logp, elen


def greedy(m, logp, elen):
    b = blank_id(m)
    out = []
    ids = logp.argmax(-1)
    for i in range(ids.shape[0]):
        seq, prev = [], -1
        for t in ids[i, :elen[i]].tolist():
            if t != prev and t != b:
                seq.append(t)
            prev = t
        out.append(m.tokenizer.ids_to_text(seq))
    return out


def norm(s):
    s = s.replace('ي', 'ی').replace('ك', 'ک').replace('‌', ' ')
    s = re.sub(r'[.،,!?؟«»:;"\'()\-]', ' ', s)
    s = s.translate(str.maketrans('0123456789', '۰۱۲۳۴۵۶۷۸۹'))
    return re.sub(r'\s+', ' ', s).strip()


def wer(refs, hyps):
    import jiwer
    r = [norm(x) for x in refs]
    h = [norm(x) for x in hyps]
    keep = [i for i, x in enumerate(r) if x]
    return round(100 * jiwer.wer([r[i] for i in keep], [h[i] for i in keep]), 2)


@torch.no_grad()
def evaluate(m, items, bs=8):
    """items: [{'array'|'audio', 'text'}] → WER %."""
    m.eval()
    refs, hyps = [], []
    for i in range(0, len(items), bs):
        chunk = items[i:i + bs]
        audio = [c['array'] if 'array' in c else load_audio(c['audio']) for c in chunk]
        logp, elen = forward_ctc(m, audio)
        hyps += greedy(m, logp, elen)
        refs += [c['text'] for c in chunk]
    return wer(refs, hyps), list(zip(refs, hyps))
