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

## Reusing completed builds

Scheduled and manual runs automatically look for each package in published
releases and unexpired Actions artifacts from this workflow on `main`.
The Mozilla repository and commit SHA must match for that platform, as must
the CPU target. An iOS-only update can reuse all desktop and Android packages.
The workflow verifies release SHA-512 checksums or the Actions archive digest
and inspects the packaged binary before accepting a match. Missing or invalid
packages build from source.

Leave both dispatch inputs empty for a normal release. To prioritize specific
successful uploads, put space-separated run IDs in `reuse`. The same checks
apply. To select targets without publishing, use space-separated job names in
`targets`, for example `ios-aarch64 macos-aarch64`. This also checks for
existing packages before compiling.

## Retrying builds

If GitHub fails to assign runners and no build step failed, the recovery
workflow requeues one unassigned job per attempt, up to three attempts
including the original run. It leaves manual cancellations, build failures
and timeouts alone.
