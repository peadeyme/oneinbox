#!/usr/bin/env python3
"""Makes the two files the phone downloads for the assistant's voice out of tiny-ava v2
(https://github.com/mortezair2-jpg/tiny-ava, weights CC BY 4.0: «Powered by tiny-ava (Mehdi Allahyari / OncillaAI)»):

  inzo-voice.onnx  the voice, with its inputs re-shaped so sherpa_onnx (already in the app) runs it as a
                   «piper» model: one number per phoneme = id + 84 * stress
  inzo-voice.txt   that numbering for sherpa_onnx (one made-up letter per number)
  inzo-g2p.bin     the reading model (a two-layer T5), for lib/media/voice_reader.dart

  python3 export_models.py <tiny-ava folder> <out folder>
"""
import struct, sys, numpy as np, onnx
from onnx import helper as H, numpy_helper as N, TensorProto as T
src, out = sys.argv[1], sys.argv[2]
SYM, BASE = 84, 0xE000 + 16

# ── the voice ──
m = onnx.load(f'{src}/demo/assets/tiny-ava-v2.onnx'); g = m.graph
def const(name, a): g.initializer.append(N.from_array(np.asarray(a), name)); return name
new = [
    # sherpa_onnx puts «^» in front, «$» at the end and «_» after every letter: only ours stay
    H.make_node('Reshape', ['input', const('iz_flat', np.array([-1], np.int64))], ['iz_all']),
    H.make_node('GreaterOrEqual', ['iz_all', const('iz_first', np.array(3, np.int64))], ['iz_ours']),
    H.make_node('Compress', ['iz_all', 'iz_ours'], ['iz_kept'], axis=0),
    H.make_node('Sub', ['iz_kept', 'iz_first'], ['iz_num']),
    H.make_node('Mod', ['iz_num', const('iz_sym', np.array(SYM, np.int64))], ['iz_tok1']),
    H.make_node('Div', ['iz_num', 'iz_sym'], ['iz_str1']),
    H.make_node('Unsqueeze', ['iz_tok1', const('iz_ax0', np.array([0], np.int64))], ['tokens']),
    H.make_node('Unsqueeze', ['iz_str1', 'iz_ax0'], ['stress']),
    H.make_node('Slice', ['scales', const('iz_1', np.array([1], np.int64)), const('iz_2', np.array([2], np.int64))], ['iz_len']),
    H.make_node('Reciprocal', ['iz_len'], ['speed']),
    H.make_node('Identity', ['sid'], ['voice']),
    H.make_node('Identity', [const('iz_shift', np.array([0.0], np.float32))], ['pitch_shift']),
    H.make_node('Identity', [const('iz_range', np.array([1.05], np.float32))], ['pitch_range']),
    H.make_node('Mul', ['input_lengths', const('iz_zero', np.array([0], np.int64))], ['iz_unused']),
]
end = [H.make_node('Cast', ['iz_unused'], ['iz_z'], to=T.FLOAT), H.make_node('Add', ['audio', 'iz_z'], ['iz_a']),
       H.make_node('Reshape', ['iz_a', const('iz_shape', np.array([1, 1, -1], np.int64))], ['output'])]
nodes = new + list(g.node) + end
del g.node[:]; g.node.extend(nodes)
del g.input[:]; g.input.extend([H.make_tensor_value_info('input', T.INT64, [1, None]), H.make_tensor_value_info('input_lengths', T.INT64, [1]),
                                H.make_tensor_value_info('scales', T.FLOAT, [3]), H.make_tensor_value_info('sid', T.INT64, [1])])
del g.output[:]; g.output.extend([H.make_tensor_value_info('output', T.FLOAT, [1, 1, None])])
del g.value_info[:]
del m.metadata_props[:]
for k, v in dict(comment='piper', language='Persian', voice='fa', has_espeak='0', add_blank='1', n_speakers='4', sample_rate='24000',
                 credit='tiny-ava v2 (Mehdi Allahyari / OncillaAI), CC BY 4.0').items():
    p = m.metadata_props.add(); p.key, p.value = k, v
onnx.checker.check_model(m); onnx.save(m, f'{out}/inzo-voice.onnx')
with open(f'{out}/inzo-voice.txt', 'w', encoding='utf-8') as f:
    f.write('_ 0\n^ 1\n$ 2\n' + ''.join(f'{chr(BASE + i)} {i + 3}\n' for i in range(SYM * 3)))

# ── the reading model: 'IZG1' · count · (rows, cols, scale f32, zero f32, uint8 weights | scale 0: float32) ──
parts = []
def weights(path):
    gr = onnx.load(path).graph; ini = {i.name: N.to_array(i) for i in gr.initializer}
    for n in gr.node:
        if n.op_type == 'Constant' and n.attribute[0].type == 4: ini[n.output[0]] = N.to_array(n.attribute[0].t)
    q = {}
    for n in gr.node:
        if n.op_type == 'MatMulInteger':
            b = n.input[1]; zero = float(np.asarray(ini[n.input[3]]).ravel()[0]); scale = float(np.asarray(ini[b.replace('_quantized', '_scale')]).ravel()[0])
            q[n.output[0].split('/MatMul_output')[0].lstrip('/')] = (ini[b], scale, zero)
    for e in ('embed_tokens.weight', 'block.0.layer.0.SelfAttention.relative_attention_bias.weight'):
        for k in ini:
            if k.endswith(e + '_quantized'): q[e] = (ini[k], float(ini[k[:-9] + 'scale'].ravel()[0]), float(ini[k[:-9] + 'zero_point'].ravel()[0]))
    for k, v in ini.items():
        if k.endswith('layer_norm.weight'): q[k.split('.', 1)[1]] = (v.reshape(1, -1), 0.0, 0.0)
    return q
def take(q, side, names):
    for n in names:
        k = n if n in q else f'{side}/{n}'
        parts.append(q[k])
e, d = weights(f'{src}/demo/assets/g2p/g2p_encoder.onnx'), weights(f'{src}/demo/assets/g2p/g2p_decoder.onnx')
sa = lambda b: [f'block.{b}.layer.0.layer_norm.weight'] + [f'block.{b}/layer.0/SelfAttention/{x}' for x in 'qkvo']
ff = lambda b, l: [f'block.{b}.layer.{l}.layer_norm.weight'] + [f'block.{b}/layer.{l}/DenseReluDense/{x}' for x in ('wi_0', 'wi_1', 'wo')]
ca = lambda b: [f'block.{b}.layer.1.layer_norm.weight'] + [f'block.{b}/layer.1/EncDecAttention/{x}' for x in 'qkvo']
first = ['embed_tokens.weight', 'block.0.layer.0.SelfAttention.relative_attention_bias.weight']
if __name__ == '__main__':
    take(e, 'encoder', first + sa(0) + ff(0, 1) + sa(1) + ff(1, 1) + ['final_layer_norm.weight'])
    head = 'logits_output_quantized'  # lm_head
    take(d, 'decoder', first + sa(0) + ca(0) + ff(0, 2) + sa(1) + ca(1) + ff(1, 2) + ['final_layer_norm.weight', head])
    with open(f'{out}/inzo-g2p.bin', 'wb') as f:
        f.write(b'IZG1' + struct.pack('<I', len(parts)))
        for a, s, z in parts:
            f.write(struct.pack('<IIff', a.shape[0], a.shape[1], s, z))
            f.write(a.astype('<f4').tobytes() if s == 0 else a.astype(np.uint8).tobytes())
            f.write(b'\0' * (-f.tell() % 4))
