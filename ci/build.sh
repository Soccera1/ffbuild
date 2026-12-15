#!/usr/bin/env bash
set -euo pipefail
mkdir -p out
cd src
asset="../out/firefox-$PLATFORM-$ARCH"

# Check every Mach-O, including embedded frameworks supplied by dependencies.
# Remove existing signatures without providing a signing identity.
unsigned_bundle() {
    local file
    find "$1" -type f -print0 | xargs -0 file -N -F '|' > file-types.txt
    while IFS='|' read -r file kind; do
        [[ $kind == *Mach-O* ]] || continue
        if codesign --display "$file" 2>/dev/null; then
            codesign --remove-signature "$file"
        fi
        otool -l "$file" > commands.txt
        if grep -q 'LC_CODE_SIGNATURE' commands.txt; then
            echo "Unexpected signature on $file" >&2
            exit 1
        fi
    done < file-types.txt
    grep -q 'Mach-O' file-types.txt
    find "$1" -type d -name _CodeSignature -prune -exec rm -rf {} +
}

if [[ $PLATFORM == ios ]]; then
    bash ./bootstrap.sh
    # Keep the host Swift macro executables runnable on the build machine.
    cat > device.xcconfig <<'EOF'
OTHER_LDFLAGS[sdk=iphoneos*] = $(inherited) -Xlinker -no_adhoc_codesign
EOF
    xcodebuild -project firefox-ios/Client.xcodeproj -scheme Firefox \
        -configuration Firefox -destination 'generic/platform=iOS' \
        -derivedDataPath "$PWD/derived" -skipPackagePluginValidation -skipMacroValidation \
        CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY='' \
        -xcconfig device.xcconfig ARCHS=arm64 build
    mkdir Payload
    mv derived/Build/Products/Firefox-iphoneos/Client.app Payload/
    lipo Payload/Client.app/Client -verify_arch arm64
    unsigned_bundle Payload
    ditto -c -k --keepParent Payload "$asset.ipa"
    exit 0
fi

unset ANDROID_HOME ANDROID_SDK_ROOT ANDROID_NDK_HOME ANDROID_NDK_ROOT
export MOZBUILD_STATE_PATH="$HOME/.mozbuild"
# Never wait for desktop notification services on a headless runner.
export MOZ_NOSPAM=1
mkdir -p "$MOZBUILD_STATE_PATH"
application=browser
if [[ $PLATFORM == android ]]; then
    application=mobile_android
fi
if [[ $PLATFORM == macos ]]; then
    # Xcode and GNU tar are preinstalled. Avoid building optional desktop utilities.
    ./mach bootstrap --no-system-changes --no-agentic-tools --application-choice=browser
else
    ./mach bootstrap --no-agentic-tools --application-choice="$application"
fi
cat > mozconfig <<'EOF'
mk_add_options MOZ_OBJDIR=@TOPSRCDIR@/obj
ac_add_options --disable-debug-symbols
ac_add_options --disable-tests
ac_add_options --disable-updater
EOF
case "$PLATFORM" in
    macos)
        if [[ $ARCH == aarch64 ]]; then
            # Apply the linker option to target programs and libraries only.
            # Rust host plugins must remain loadable on Apple silicon.
            cat >> config/rules.mk <<'EOF'

MOZ_PROGRAM_LDFLAGS += -Wl,-no_adhoc_codesign
EXTRA_DSO_LDOPTS += -Wl,-no_adhoc_codesign
EOF
            target=aarch64-apple-darwin
        else
            target=x86_64-apple-darwin
        fi
        rustup target add "$target"
        echo "ac_add_options --target=$target" >> mozconfig
        echo 'ac_add_options --enable-bootstrap=no-update' >> mozconfig
        ;;
    android)
        export ORG_GRADLE_PROJECT_disableDebugSigning=true
        # Avoid the memory-intensive R8/resource shrink step on hosted runners.
        # This only affects the Android wrapper, Gecko stays optimized.
        export ORG_GRADLE_PROJECT_disableOptimization=true
        mkdir -p "$HOME/.gradle"
        echo 'org.gradle.workers.max=2' >> "$HOME/.gradle/gradle.properties"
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
            echo 'ac_add_options --target=aarch64-pc-windows-msvc' >> mozconfig
            # Fetch target-only dependencies (notably the ARM64 Windows App SDK)
            # that the x64 host bootstrap did not install.
            echo 'ac_add_options --enable-bootstrap=no-update' >> mozconfig
        fi
        ;;
esac
android_build() {
    local attempt status
    for attempt in 1 2 3; do
        if ./mach "$@" 2>&1 | tee android-build.log; then
            return 0
        else
            status=$?
        fi
        if [[ $attempt == 3 ]] || ! grep -Eiq 'could not resolve plugin artifact|could not (GET|HEAD|download)|connection timed out' android-build.log; then
            return "$status"
        fi
        echo "Retrying Gradle dependency resolution in $((attempt * 30)) seconds"
        sleep "$((attempt * 30))"
    done
}

if [[ $PLATFORM == android ]]; then
    android_build build
    android_build gradle fenix:assembleRelease
    find . -path '*/outputs/apk/release/*.apk' > apks.txt
    cat apks.txt
    apk=$(grep -F -- "-$ARCH-" apks.txt | head -1 || true)
    if [[ -z "$apk" ]]; then
        find . -name '*.apk'
        exit 1
    fi
    unzip -Z1 "$apk" > entries.txt
    grep -Fx "lib/$ARCH/libxul.so" entries.txt
    if grep -Ei '^META-INF/.*\.(RSA|DSA|EC|SF)$' entries.txt || LC_ALL=C grep -aFq 'APK Sig Block 42' "$apk"; then
        echo "Unexpected APK signature" >&2
        exit 1
    fi
    cp "$apk" "$asset.apk"
elif [[ $PLATFORM == macos ]]; then
    ./mach build
    # Stage the redistributable app without creating an intermediate disk image.
    ./mach build stage-package || ./mach package
    mkdir unsigned
    ditto obj/dist/firefox/*.app unsigned/Firefox.app
    if [[ $ARCH == aarch64 ]]; then
        lipo unsigned/Firefox.app/Contents/MacOS/firefox -verify_arch arm64
    else
        lipo unsigned/Firefox.app/Contents/MacOS/firefox -verify_arch x86_64
    fi
    unsigned_bundle unsigned
    hdiutil create -srcfolder unsigned -format UDZO "$asset.dmg"
else
    ./mach build
    ./mach package
    case "$PLATFORM" in
        linux) cp obj/dist/*.tar.xz "$asset.tar.xz" ;;
        windows)
            suffix=win64
            if [[ $ARCH == aarch64 ]]; then
                suffix=win64-aarch64
            fi
            cp obj/dist/firefox-*.en-US."$suffix".zip "$asset.zip"
            ;;
    esac
fi
