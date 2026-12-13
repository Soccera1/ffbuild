#!/usr/bin/env bash
set -euo pipefail
mkdir -p out
cd src
asset="../out/firefox-$PLATFORM-$ARCH"
if [[ $PLATFORM == ios ]]; then
    bash ./bootstrap.sh
    xcodebuild -project firefox-ios/Client.xcodeproj -scheme Firefox \
        -configuration Firefox -destination 'generic/platform=iOS' \
        -derivedDataPath "$PWD/derived" -skipPackagePluginValidation -skipMacroValidation \
        CODE_SIGNING_ALLOWED=NO ARCHS=arm64 build
    mkdir Payload
    mv derived/Build/Products/Firefox-iphoneos/Client.app Payload/
    lipo -verify_arch arm64 Payload/Client.app/Client
    ditto -c -k --keepParent Payload "$asset.ipa"
    exit 0
fi

unset ANDROID_HOME ANDROID_SDK_ROOT ANDROID_NDK_HOME ANDROID_NDK_ROOT
export MOZBUILD_STATE_PATH="$HOME/.mozbuild"
mkdir -p "$MOZBUILD_STATE_PATH"
application=browser
if [[ $PLATFORM == android ]]; then
    application=mobile_android
fi
./mach bootstrap --no-agentic-tools --application-choice="$application"
cat > mozconfig <<'EOF'
mk_add_options MOZ_OBJDIR=@TOPSRCDIR@/obj
ac_add_options --disable-debug-symbols
ac_add_options --disable-tests
ac_add_options --disable-updater
EOF
case "$PLATFORM" in
    android)
        case "$ARCH" in
            arm64-v8a) target=aarch64-linux-android ;;
            armeabi-v7a) target=arm-linux-androideabi ;;
            x86_64) target=x86_64-linux-android ;;
        esac
        echo 'ac_add_options --enable-project=mobile/android' >> mozconfig
        echo "ac_add_options --target=$target" >> mozconfig
        rustup target add "$target"
        ;;
    windows)
        if [[ $ARCH == aarch64 ]]; then
            rustup target add aarch64-pc-windows-msvc
            echo 'ac_add_options --target=aarch64-pc-mingw32' >> mozconfig
        fi
        ;;
esac
./mach build
if [[ $PLATFORM == android ]]; then
    ./mach gradle fenix:assembleRelease
    apk=$(find obj -path "*/outputs/apk/release/*-$ARCH-release.apk" -print -quit)
    unzip -Z1 "$apk" > entries.txt
    grep -Fx "lib/$ARCH/libxul.so" entries.txt
    cp "$apk" "$asset.apk"
else
    ./mach package
    case "$PLATFORM" in
        linux) cp obj/dist/*.tar.xz "$asset.tar.xz" ;;
        macos) cp obj/dist/*.dmg "$asset.dmg" ;;
        windows) cp obj/dist/*.zip "$asset.zip" ;;
    esac
fi
