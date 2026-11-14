# Android-only CI: turn off iOS/web icon & splash generation (no ios/ or web/ folder there).
# Changes pubspec.yaml only inside the GitHub runner, never in the repo.
import re
lines=open('pubspec.yaml').read().split('\n'); out=[]; blk=None
for l in lines:
    m=re.match(r'^([A-Za-z_][\w-]*):',l)
    if m: blk=m.group(1)
    if blk in('flutter_launcher_icons','flutter_native_splash') and re.match(r'^  (ios|web):\s*\S',l) and not l.strip().endswith(':'):
        continue
    out.append(l)
    if m and blk=='flutter_launcher_icons': out.append('  ios: false')
    if m and blk=='flutter_native_splash': out+=['  ios: false','  web: false']
open('pubspec.yaml','w').write('\n'.join(out))

print('pubspec patched for Android-only build')
