#!/bin/bash
# Opens the APK on an Android 14 emulator and fails if the app closes by itself.
set -u
apk=$1; pkg=com.peadey.inzo; img="system-images;android-34;google_apis;x86_64"
echo 'KERNEL=="kvm", GROUP="kvm", MODE="0666", OPTIONS+="static_node=kvm"' | sudo tee /etc/udev/rules.d/99-kvm4all.rules >/dev/null
sudo udevadm control --reload-rules; sudo udevadm trigger --name-match=kvm
sudo rm -rf /usr/share/dotnet /opt/ghc /usr/local/.ghcup /opt/hostedtoolcache/CodeQL
mkdir -p "$ANDROID_AVD_HOME"
bin="$ANDROID_HOME/cmdline-tools/latest/bin"
export PATH=$ANDROID_HOME/platform-tools:$ANDROID_HOME/emulator:$PATH
yes | "$bin/sdkmanager" --licenses >/dev/null || true
"$bin/sdkmanager" --install emulator platform-tools "$img" >/dev/null
echo no | "$bin/avdmanager" create avd -n t -k "$img" -d pixel_6 >/dev/null
emulator -avd t -no-window -no-audio -no-boot-anim -no-snapshot -gpu swiftshader_indirect -memory 4096 >emu.log 2>&1 &
timeout 240 adb wait-for-device || { tail -20 emu.log; exit 1; }
timeout 300 bash -c 'until [ "$(adb shell getprop sys.boot_completed | tr -d "\r")" = 1 ]; do sleep 3; done' || exit 1
sleep 10
# -g: permissions given, so no Android window covers the app
adb install -r -g "$apk" || exit 1
adb logcat -G 8M; adb logcat -c
bad=0
for round in first second; do
  timeout 60 adb shell am start -W -n $pkg/.MainActivity
  sleep 40
  pid=$(adb shell pidof $pkg | tr -d '\r')
  echo "OPENS ($round): pid=${pid:-none}"
  [ -n "$pid" ] || bad=1
  adb exec-out screencap -p > shot.png
  python3 -c "from PIL import Image" 2>/dev/null || pip install -q pillow
  python3 -c "from PIL import Image; i=Image.open('shot.png').convert('RGB'); i.thumbnail((360,900)); i.save('s.jpg',quality=60)"
  echo "SHOT-$round $(base64 -w0 s.jpg)"
  adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1; adb shell cat /sdcard/u.xml | grep -o 'content-desc="[^"]\+"' | head -20
  adb shell input keyevent HOME; sleep 6
  echo "in the background: pid=$(adb shell pidof $pkg | tr -d '\r')"
  adb shell am force-stop $pkg; sleep 3
done
echo "=== crashes"; adb logcat -d -b crash | grep -vE "beginning of" | head -120
echo "=== app log"; adb logcat -d | grep -iE " flutter |AndroidRuntime|F libc|F DEBUG" | head -80
adb logcat -d -b crash | grep -q "$pkg" && bad=1
[ $bad = 0 ] && echo "THE APP OPENS" || echo "THE APP DOES NOT OPEN"
exit $bad
