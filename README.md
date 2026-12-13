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
branding and have automatic updates disabled. All downloads are unsigned.
Android and iOS packages require signing before installation. The iOS job
targets physical devices. Apple silicon also requires local signing to run
unsigned native macOS applications.

Only the publishing job can write repository contents. It runs after every
build succeeds, checks all ten files and uploads them to a draft with
`sources.json` and `SHA512SUMS` before making it public. To verify a full
download, run `sha512sum -c SHA512SUMS` in the download directory.
