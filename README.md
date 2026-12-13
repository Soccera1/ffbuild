# Firefox native releases

[Download the latest unofficial builds](https://github.com/Soccera1/ffbuild/releases/latest)
or [inspect the build jobs](https://github.com/Soccera1/ffbuild/actions/workflows/firefox.yml).

The workflow checks Mozilla's desktop and Android product details and the
Firefox iOS release feed daily at 05:37 UTC. You can also select **Run workflow**
in Actions. Each distinct combination of stable versions gets one release.
The workflow resolves the three tags to commits before compilation and verifies
each checkout against the resolved commit.

| Platform | Architectures | Download |
| --- | --- | --- |
| Linux | amd64, aarch64 | tar.xz |
| Windows | amd64, aarch64 | ZIP |
| macOS | amd64, aarch64 | DMG |
| Android | arm64-v8a, armeabi-v7a, x86_64 | APK |
| iOS | aarch64 | unsigned IPA |

Desktop and Android jobs compile Gecko from source with Mozilla's build tools.
Windows ARM64 is cross-compiled on Windows x64. Desktop builds use development
branding and have automatic updates disabled. Android release builds use the
runner's local debug key, which can change between builds. Installing a build
with a different key may require uninstalling the old app and losing local data.
The iOS job builds the Firefox scheme for physical devices with Xcode. Sign
and provision the app and its extensions before installation.

Only the publishing job can write repository contents. It runs after every
build succeeds, checks all ten files and uploads them to a draft with
`sources.json` and `SHA256SUMS` before making it public. To verify a full
download, run `sha256sum -c SHA256SUMS` in the download directory.
