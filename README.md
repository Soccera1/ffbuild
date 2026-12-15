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
Windows ARM64 is cross-compiled on Windows x64. Apple silicon runners build
both macOS targets, cross-compiling for Intel. Desktop builds use development
branding and have automatic updates disabled. All downloads are unsigned.
Android and iOS packages require signing before installation. The iOS job
targets physical devices. Apple silicon also requires local signing to run
unsigned native macOS applications.

Only the publishing job can write repository contents. It runs after every
build succeeds, checks all ten files and uploads them to a draft with
`sources.json` and `SHA512SUMS` before making it public. To verify a full
download, run `sha512sum -c SHA512SUMS` in the download directory.

## Retrying builds

If GitHub fails to assign runners and no build step failed, the recovery
workflow requeues one unassigned job per attempt, up to three attempts
including the original run. It leaves manual cancellations, build failures
and timeouts alone.

Leave both dispatch inputs empty for a normal release. To test selected
jobs without publishing, enter their space-separated names in `targets`,
for example `ios-aarch64 macos-aarch64`. Only selected jobs compile.

For a full release after a partial failure, leave `targets` empty and enter
space-separated run IDs in `reuse`. Choose trusted runs from this workflow
on `main` with a `revisions` artifact. The first successful artifact matching
each target's source revision wins. Missing targets build from scratch. The workflow
checks the collected packages again before generating SHA-512 checksums.
