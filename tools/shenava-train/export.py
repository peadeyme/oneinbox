"""koochik-inzo.nemo → shenava-koochik-int8.onnx, the same shape the app already loads
(CTC only, 80 features, same tokens file), then checks it with sherpa-onnx — the decoder the
phone uses — on the held-out speaker and FLEURS, next to the current app model if it's here.

    python export.py
    python export.py --model base/shenava-koochik-v1.0.nemo   (base model, only to test the export)
"""
import argparse
import os
import shutil
import sys

import numpy as np
import onnx
from onnxruntime.quantization import QuantType, quantize_dynamic

from common import load_model, read_manifest, fleurs, load_audio, wer

ap = argparse.ArgumentParser()
ap.add_argument('--model', default='koochik-inzo.nemo')
args = ap.parse_args()
if not os.path.exists(args.model):
    sys.exit(f'{args.model} is not here: train.py saves it only when a round beat the current model. Nothing to export.')
m = load_model(args.model)
# only the CTC branch, no streaming cache inputs — like the published sherpa-onnx bundle
m.set_export_config({'decoder_type': 'ctc'})
m.encoder.export_cache_support = False   # set directly: NeMo reads a string 'false' as True
m.export('model.onnx')

# the app reads these (same as the current model's file)
meta = {'vocab_size': str(m.ctc_decoder.num_classes_with_blank), 'subsampling_factor': '8', 'normalize_type': '',
        'model_type': 'EncDecCTCModel', 'feat_dim': '80'}
mo = onnx.load('model.onnx')
del mo.metadata_props[:]
for k, v in meta.items():
    e = mo.metadata_props.add()
    e.key, e.value = k, v
names = ([i.name for i in mo.graph.input], [o.name for o in mo.graph.output])
print('onnx inputs/outputs:', names)
assert names[0] == ['audio_signal', 'length'], 'export has extra inputs — the app could not load it'
onnx.save(mo, 'model.onnx')
quantize_dynamic(model_input='model.onnx', model_output='shenava-koochik-int8.onnx', weight_type=QuantType.QUInt8)

# tokens: training doesn't change the tokenizer → the app's own tokens file, as it is
shutil.copy('current/shenava-tokens.txt', 'shenava-tokens.txt')
assert sum(1 for _ in open('shenava-tokens.txt', encoding='utf-8')) == m.ctc_decoder.num_classes_with_blank, 'tokens file does not match the model'
print('written: shenava-koochik-int8.onnx', round(os.path.getsize('shenava-koochik-int8.onnx') / 1e6), 'MB, shenava-tokens.txt')

# check with the phone's decoder
import sherpa_onnx as so


def run(model, tokens, items):
    rec = so.OfflineRecognizer.from_nemo_ctc(model=model, tokens=tokens, num_threads=4)
    hyps = []
    for it in items:
        a = it['array'] if 'array' in it else load_audio(it['audio'])
        s = rec.create_stream()
        s.accept_waveform(16000, np.concatenate([np.zeros(2400, np.float32), a, np.zeros(7200, np.float32)]))
        rec.decode_stream(s)
        hyps.append(s.result.text)
    return wer([i['text'] for i in items], hyps)


ours = read_manifest('test_ours.jsonl')
fl = fleurs('test', 200, seed=2)
new = (run('shenava-koochik-int8.onnx', 'shenava-tokens.txt', ours), run('shenava-koochik-int8.onnx', 'shenava-tokens.txt', fl))
print(f'NEW  int8 (as on the phone): our speaker {new[0]}%   FLEURS {new[1]}%')
old_dir = 'current'
if os.path.exists(f'{old_dir}/shenava-koochik-int8.onnx'):
    old = (run(f'{old_dir}/shenava-koochik-int8.onnx', f'{old_dir}/shenava-tokens.txt', ours), run(f'{old_dir}/shenava-koochik-int8.onnx', f'{old_dir}/shenava-tokens.txt', fl))
    print(f'NOW  int8 (the app today)  : our speaker {old[0]}%   FLEURS {old[1]}%')
os.makedirs('for-server', exist_ok=True)
for f in ('shenava-koochik-int8.onnx', 'shenava-tokens.txt'):
    shutil.copy(f, f'for-server/{f}')
print('\nfor-server/ holds the two files to upload (only if NEW is better).')
