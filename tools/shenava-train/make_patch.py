"""A small update for phones that already have the previous model.

    python make_patch.py OLD.onnx NEW.onnx FROM_VER TO_VER

Writes for-server/shenava-patch-FROM-TO.bin: only the byte ranges that changed. Works when
both files have the same layout (same export, only the trained values differ) — true from
one training to the next. If they don't (a different exporter), it says so and writes
nothing: phones then download the whole model as before.

Format (read by lib/media/shenava_stt.dart), little-endian:
'IZP1' · old length u64 · old SHA-256 · new length u64 · new SHA-256 · count u32 ·
count × (offset u64 · length u32 · bytes)
"""
import hashlib
import os
import struct
import sys

BLOCK = 4096


def main():
    if len(sys.argv) != 5:
        sys.exit(__doc__)
    old_p, new_p, a, b = sys.argv[1:]
    old, new = open(old_p, 'rb').read(), open(new_p, 'rb').read()
    if len(old) != len(new):
        sys.exit(f'different sizes ({len(old)} vs {len(new)}): different layout, no patch — phones take the whole model')
    runs = []
    i = 0
    while i < len(new):
        if old[i:i + BLOCK] != new[i:i + BLOCK]:
            start = i
            while i < len(new) and old[i:i + BLOCK] != new[i:i + BLOCK]:
                i += BLOCK
            runs.append((start, min(i, len(new)) - start))
        else:
            i += BLOCK
    out = bytearray(b'IZP1')
    out += struct.pack('<Q', len(old)) + hashlib.sha256(old).digest()
    out += struct.pack('<Q', len(new)) + hashlib.sha256(new).digest()
    out += struct.pack('<I', len(runs))
    for off, n in runs:
        out += struct.pack('<QI', off, n) + new[off:off + n]
    os.makedirs('for-server', exist_ok=True)
    path = f'for-server/shenava-patch-{a}-{b}.bin'
    open(path, 'wb').write(out)
    mb = len(out) / 1e6
    print(f'written: {path}  {mb:.1f} MB  (whole model {len(new) / 1e6:.0f} MB, {100 * len(out) / len(new):.0f}%)')
    if len(out) > 0.7 * len(new):
        print('note: most of the file changed — the patch saves little; uploading it is optional')


if __name__ == '__main__':
    main()
