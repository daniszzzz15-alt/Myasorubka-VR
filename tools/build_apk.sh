#!/usr/bin/env bash
# Builds build/Myasorubka.apk for Quest 2.
# Needs: Godot 4.6 with its Android export templates, the Android build-tools (zipalign, apksigner),
# a JDK, python3 and curl.  Godot must know where the Android SDK and Java are (Editor Settings).
#   GODOT=/path/to/godot tools/build_apk.sh
# KEYSTORE / KEY_ALIAS / KEY_PASS choose the signing key; by default a debug key is created.
set -euo pipefail
cd "$(dirname "$0")/.."

GODOT="${GODOT:-godot}"
LOADER_VERSION=1.1.49
LOADER_SHA=9a731db8a21bfc5c4be47c8862a508a2e4db3d7167062dc65683cedf7563f0cd
mkdir -p build

if [ ! -f build/libopenxr_loader.so ]; then
    curl -sSfL -o build/loader.aar "https://github.com/KhronosGroup/OpenXR-SDK-Source/releases/download/release-$LOADER_VERSION/openxr_loader_for_android-$LOADER_VERSION.aar"
    echo "$LOADER_SHA  build/loader.aar" | sha256sum -c -
    python3 -c "import zipfile; open('build/libopenxr_loader.so','wb').write(zipfile.ZipFile('build/loader.aar').read('prefab/modules/openxr_loader/libs/android.arm64-v8a/libopenxr_loader.so'))"
fi

KEYSTORE="${KEYSTORE:-$PWD/build/debug.keystore}"
KEY_ALIAS="${KEY_ALIAS:-androiddebugkey}"
KEY_PASS="${KEY_PASS:-android}"
if [ ! -f "$KEYSTORE" ]; then
    keytool -genkeypair -keystore "$KEYSTORE" -alias "$KEY_ALIAS" -storepass "$KEY_PASS" -keypass "$KEY_PASS" \
        -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=Android Debug,O=Android,C=US"
fi
export GODOT_ANDROID_KEYSTORE_RELEASE_PATH="$KEYSTORE"
export GODOT_ANDROID_KEYSTORE_RELEASE_USER="$KEY_ALIAS"
export GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD="$KEY_PASS"

"$GODOT" --headless --path . --import
rm -f build/godot.apk
"$GODOT" --headless --path . --export-release Quest build/godot.apk
test -s build/godot.apk

python3 tools/patch_apk.py build/godot.apk build/patched.apk build/libopenxr_loader.so
zipalign -p -f 4 build/patched.apk build/Myasorubka.apk
apksigner sign --ks "$KEYSTORE" --ks-key-alias "$KEY_ALIAS" --ks-pass "pass:$KEY_PASS" --key-pass "pass:$KEY_PASS" build/Myasorubka.apk
apksigner verify build/Myasorubka.apk
rm -f build/godot.apk build/patched.apk build/Myasorubka.apk.idsig
ls -l build/Myasorubka.apk
