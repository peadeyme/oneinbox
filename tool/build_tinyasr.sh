#!/usr/bin/env bash
# The speech library of voice typing (native/tinyasr, Rust, no dependencies) for one platform.
#   android  → android/app/src/main/jniLibs/<abi>/libtinyasr.so   (needs ANDROID_NDK)
#   ios      → packages/inzo_native/ios/Frameworks/tinyasr.framework
#   windows  → build/tinyasr/tinyasr.dll
#   linux    → build/tinyasr/libtinyasr.so                        (the tests)
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
crate="$root/native/tinyasr"
export CARGO_TARGET_DIR="$root/build/tinyasr-target"
mkdir -p "$root/build/tinyasr"
one() { # target [extra rustc args…]
  local t="$1"; shift
  rustup target add "$t"
  (cd "$crate" && cargo rustc --locked --release --lib --crate-type cdylib --features c-api --target "$t" -- "$@")
}
case "${1:?android | ios | windows | linux}" in
  android)
    bin="$(echo "$ANDROID_NDK"/toolchains/llvm/prebuilt/*/bin)"
    for x in aarch64-linux-android:arm64-v8a:aarch64-linux-android24 armv7-linux-androideabi:armeabi-v7a:armv7a-linux-androideabi24; do
      IFS=: read -r t abi cc <<< "$x"
      v="CARGO_TARGET_$(echo "$t" | tr 'a-z-' 'A-Z_')_LINKER"
      export "$v=$bin/$cc-clang"
      # NEON: every 32-bit phone with Android 7 has it (the library's own fast path needs it)
      extra=(); [ "$abi" = armeabi-v7a ] && extra=(-C target-feature=+neon)
      # 16 KB pages: Google Play asks for it
      one "$t" ${extra[@]+"${extra[@]}"} -C link-arg=-Wl,-z,max-page-size=16384 -C link-arg=-Wl,-soname,libtinyasr.so
      mkdir -p "$root/android/app/src/main/jniLibs/$abi"
      cp "$CARGO_TARGET_DIR/$t/release/libtinyasr.so" "$root/android/app/src/main/jniLibs/$abi/"
      "$bin/llvm-strip" --strip-unneeded "$root/android/app/src/main/jniLibs/$abi/libtinyasr.so"
    done
    ;;
  ios)
    export IPHONEOS_DEPLOYMENT_TARGET=15.6
    one aarch64-apple-ios -C link-arg=-Wl,-install_name,@rpath/tinyasr.framework/tinyasr
    fw="$root/packages/inzo_native/ios/Frameworks/tinyasr.framework"
    rm -rf "$fw"; mkdir -p "$fw"
    cp "$CARGO_TARGET_DIR/aarch64-apple-ios/release/libtinyasr.dylib" "$fw/tinyasr"
    cat > "$fw/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleExecutable</key><string>tinyasr</string>
<key>CFBundleIdentifier</key><string>com.peadey.tinyasr</string>
<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
<key>CFBundleName</key><string>tinyasr</string>
<key>CFBundlePackageType</key><string>FMWK</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleSupportedPlatforms</key><array><string>iPhoneOS</string></array>
<key>MinimumOSVersion</key><string>15.6</string>
</dict></plist>
P
    file "$fw/tinyasr"
    ;;
  windows) one x86_64-pc-windows-msvc -C target-feature=+crt-static; cp "$CARGO_TARGET_DIR/x86_64-pc-windows-msvc/release/tinyasr.dll" "$root/build/tinyasr/" ;;
  linux) one x86_64-unknown-linux-gnu; cp "$CARGO_TARGET_DIR/x86_64-unknown-linux-gnu/release/libtinyasr.so" "$root/build/tinyasr/" ;;
esac
