# Local builds, media integration and releases

[简体中文](development.md) · [Project overview](../README_EN.md)

## Local builds

CI pins Flutter `3.47.9`, Dart `3.13.7`, Rust `1.99.1` and flutter_rust_bridge `2.13.0`. The Rust `sableen-ci` tool checks versions, verifies packages, and publishes releases. The existing media maintenance scripts and their tests use Python 3.11 or later. Restore the Flutter and Cargokit dependencies from their lockfiles at the repository root. CI checks release version alignment across Flutter, Rust, the FFI plugin and Apple pods. The application build number comes from `pubspec.yaml`. [Toolchain setup](../.github/actions/setup/action.yml)

```sh
flutter pub get --enforce-lockfile
dart pub get --directory rust_builder/cargokit/build_tool --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub test
cargo +1.99.1 fmt --check --manifest-path rust/Cargo.toml
cargo +1.99.1 clippy --locked --manifest-path rust/Cargo.toml --features web-server --all-targets -- -D warnings
cargo +1.99.1 test --locked --manifest-path rust/Cargo.toml --features web-server
cargo +1.99.1 test --locked --manifest-path tool/ci-rs/Cargo.toml --all-features
python -m unittest discover -s tool/ci -p 'test_*.py'
```

### Windows x64

Install Visual Studio with the Desktop development with C++ workload and Inno Setup 6. The packaging script includes the application and runtime assets from `build/windows/x64/runner/Release`. Build from the repository root. Set `APP_VERSION` to the application version and `SABLEEN_VC_REDIST` to the x64 Visual C++ CRT directory containing `vcruntime140_1.dll`. Compile `tool/ci/windows.iss` with Inno Setup to produce `dist/Sableen-windows-x64-setup.exe`, or select an output directory using the compiler option. [Installer definition](../tool/ci/windows.iss) · [Runtime discovery and installation checks](../.github/workflows/stable.yml)

```powershell
flutter build windows --release --no-pub
```

### Android

Install JDK 17, Android SDK Platform 36, CMake 3.22.1, the project’s NDK and Platform Tools. These commands produce a universal ARM64, ARMv7 and x86-64 APK and update an ADB-authorized device. An in-place update requires the same signing certificate as the installed copy. With multiple devices connected, select the target using the ADB `-s` option. When `android/key.properties` is absent, Gradle signs the release-mode APK with the local debug certificate. [Signing configuration](../android/app/build.gradle.kts)

```sh
flutter build apk --release
cargo +1.99.1 run --locked --manifest-path tool/ci-rs/Cargo.toml -- verify-assets build/app/outputs/flutter-apk/app-release.apk
adb devices -l
adb install -r build/app/outputs/flutter-apk/app-release.apk
adb shell am start -W -n com.blue.sableen/.MainActivity
```

## Playback layout and memory

Vertical swipes switch episodes on handheld devices. When the OS holds the phone in portrait, the player can rotate its own layout and map system insets into the same coordinates. Episode selection opens at the side of viewports at least 900 dp wide. Tablets and desktops expose previous and next buttons, and keyboard users can press `Up` or `Down` to switch episodes, `J` to open the picker, or `F` to toggle fullscreen. With reduced motion enabled, swipes switch episodes without moving the picture. [Playback layout](../lib/playback_chrome.dart) · [Swipe handling](../lib/episode_swipe.dart)

Each theater reuses one player and keeps the video widget mounted across episodes. The libmpv demux limits for forward and backward data are 12 MiB and 2 MiB on mobile and 16 MiB and 4 MiB on desktop. Disk caching is disabled. Decoded frames, textures, and platform resources contribute separately to process memory. Posters are decoded near their display size with a 24 MiB image cache budget. The timed comment overlay reuses up to 64 text layouts and disposes them when it is removed. [Buffer limits](../lib/player_open.dart) · [Comment overlays](../lib/danmaku.dart)

Sample Android playback memory in one process on the same device using the same episodes and quality. Run `adb -s SERIAL shell dumpsys meminfo com.blue.sableen` before entering the player, after the first frame, after switching back and forth, and after returning to the theater. Record `TOTAL PSS`, `Native Heap`, and `Graphics` after the same wait at each stage. The player, CENC sessions, and reduced motion have separate regression tests. [Playback integration tests](../integration_test/playback_test.dart) · [Presentation tests](../test/playback_presentation_test.dart)

## Native CENC

On each encrypted episode and its encrypted renditions, configure the media HTTPS `url`, ciphertext `bytes` and `sha256`, and the publisher’s HTTPS `clearKeyUrl`. Rust reads and deduplicates KIDs from `tenc` and sends a JSON POST with `type` set to `temporary`. The endpoint must return a `keys` array of JWKs with `kty` set to `oct`, using unpadded base64url for `kid` and `k`. [Catalog validation](../rust/src/api/library.rs) · [License exchange](../rust/src/cenc/license.rs)

The native proxy supports non-fragmented MP4, `cenc` AES-CTR, inline `senc` in `stbl`, 8- or 16-byte IVs, and whole-sample or subsample encryption. It restores the format from `frma` and replaces protection information and the applicable auxiliary tables with equal-length `free` boxes to preserve offsets. [MP4 and byte-range implementation](../rust/src/cenc/)

Hongguo episodes also have an anonymous app path under `rust/src/hongguo`. The first playback generates CDID, OpenUDID, ClientUDID, OAID and a request UUID, then sends a `tt-data`-wrapped registration using the captured `7.3.9.32` envelope. The returned `device_id`, `install_id` and guest cookies are stored under `hongguo.profile.v1`. Playback uses the `7.4.3.32` V5 query order with `X-Khronos`, `X-Helios` and `X-Medusa`; the gzip body is signed before it is sent. Registration and playback describe the same phone but keep the captured version fields for each surface. `spade_a` is unwrapped to an AES-128 content key inside Rust and handed directly to the CENC proxy. The key never crosses FFI into Dart and is never written to disk. Empty playback models and `BaseResp` device-rejection codes trigger at most two fresh anonymous devices. A title without local episode IDs is expanded through the anonymous `video_detail` endpoint, which returns the complete `video_list`; the UI never opens an external web page. The path carries no account token and does not require an app signing service. The proxy accepts only a single muxed MP4; DASH with a separate audio track, HLS and ByteVC2 are rejected explicitly instead of handing silent video to the player.

Some `video_detail` records repeat the full series synopsis in every episode `title`. The parser compares each title with `series_intro` and with the other entries in the same list, keeps genuinely distinct names, and otherwise normalizes the row to `Episode N`. This prevents long prose from overflowing the picker. Hydrated titles, episode IDs, durations and playback URLs are cached in `series.v1.hydrated` (at most 12 series, 4000 episodes each). On a cold start the cache is merged with the bundled and online catalogs before history is validated, so hydrated series and their progress survive a restart. Entries older than 12 hours are refreshed when opened; if that request fails, the cached list remains usable. The cache stores public metadata and playback URLs only; the anonymous device profile remains in `hongguo.profile.v1`.

The module is checked against the reference implementation’s fixed vectors for SM3, field 13, x-helios and x-medusa. The end-to-end check contacts the live service, is ignored by default, and needs an episode ID plus FFmpeg on `PATH`: [anonymous app protocol](../rust/src/hongguo/) · [fixed vectors](../rust/tests/data/hongguo-headers-v5.tsv)

```powershell
$fixture = (Resolve-Path rust/tests/data/cenc-av.mp4).Path
flutter test --no-pub "--dart-define=SABLEEN_CENC_TEST_FILE=$fixture" --name="Native theater decodes CENC" integration_test/playback_test.dart -d windows
flutter test --no-pub "--dart-define=SABLEEN_HONGGUO_EPISODE=<episode-id>" --name="Native theater plays a Hongguo app episode" integration_test/playback_test.dart -d windows

$env:SABLEEN_HONGGUO_LIVE_EPISODE = '<episode-id>'
$env:SABLEEN_FFMPEG = (Get-Command ffmpeg).Source
cargo test --locked --manifest-path rust/Cargo.toml --features web-server -- --include-ignored
```

The anonymous-device check creates a real guest identity and requests one playback model. It does not log response bodies or keys. Repeated runs may rotate the device when the service limits it.

## Web deployment

The Web distribution contains the Flutter frontend, Rust Wasm and an offline application shell. Run `sableen-ci stage-web build/web` after building Flutter to generate the service worker and its asset digests. Serve the app over HTTPS with HTTP byte ranges, `application/wasm`, `Cross-Origin-Opener-Policy: same-origin` and `Cross-Origin-Embedder-Policy: credentialless`. Streaming requires a Service Worker and origins that support anonymous CORS. Cross-origin downloads also require exposure of the `Content-Range` response header. [Web workflow](../.github/workflows/stable.yml) · [Offline asset staging](../tool/ci-rs/src/web.rs)

The local service below provides static assets, live charts and cast credits. It listens on `127.0.0.1:8080` by default, with an override through `SABLEEN_LISTEN`. In production, forward `/api/discovery` and `/api/series/{id}/cast` under the app’s HTTPS origin. The optional `SABLEEN_MEDIA_DIR` points to media cleared for distribution, which the server exposes as read-only MP4 resources with Range support under `/authorized-media/`. [Web server](../rust/src/bin/web.rs)

```sh
cargo run --release --locked --manifest-path rust/Cargo.toml --features web-server --bin sableen-web -- build/web
```

## Publisher delivery and verification

Set `SABLEEN_PUBLISHER_FEED` to a directly accessible HTTPS feed. Its top-level object contains integer `version` (`1`) and an `episodes` array. Each episode specifies `seriesId`, `episodeId`, a one-based `episodeNumber`, the full cut’s `durationMs`, and a `files` array containing HTTPS `url` and `sha256` pairs. Preserve published order and existing identifiers, and cover the entire published season. Full source audits require at least one Full HD rendition per episode and coverage of each cataloged rendition. Prefer H.264 with HTTP 206, anonymous CORS and exposed `Content-Range` for files streamed on the Web. [Feed schema](../tool/publisher_feed.py)

```sh
python tool/publisher_feed.py inventory publisher-inventory.json
python tool/publisher_feed.py check
python tool/refresh_catalogs.py
python tool/ci/check_streams.py --require-episodes --report source-measurements.json
```

`check_streams.py` requires curl, FFmpeg and ffprobe. It verifies episode order, byte counts, digests, duration, resolution and decoding near the end. For a single season, use `--series SERIES_ID` on the inventory export, refresh and verification commands. Use `check_flickreels.py --check-catalog` to validate bundled native HLS records offline, or specify `--series SERIES_ID --episode NUMBER --report REPORT.json` to check a particular episode. `audit_public.py --report REPORT.json` records official entries, duration, decoded frames and comparisons of HTTP 206 samples at different file offsets. [Media verification](../tool/ci/check_streams.py) · [HLS verification](../tool/ci/check_flickreels.py) · [Public entry audit](../tool/ci/audit_public.py)

Use `--season-metadata` to refresh verified series relationships and season numbers, and `--guest-pages` to refresh official episode links. For SDR ByteVC2 media with a compatible decoder, the conversion tool can create an H.264 rendition and verify frame counts, dimensions and track boundaries. [Catalog refresh](../tool/refresh_catalogs.py) · [Compatibility conversion](../tool/transcode_bytevc2.py)

The native HLS integration test checks first-episode decoding, seeking, autoplay and download integrity. Results depend on the publisher endpoint and CDN availability. Replace `DEVICE` with an identifier reported by `flutter devices`. [Playback integration test](../integration_test/playback_test.dart)

```sh
flutter test --no-pub --dart-define=SABLEEN_VERIFY_PUBLISHER_STREAM=true --name="Guest plays past ten seconds" integration_test/playback_test.dart -d DEVICE
```

The catalog test loads the application's bundled library and checks each published episode ID in every native edition for a selectable full episode. It fails on gaps and reports the available and total episode counts for each incomplete edition. Add `--dart-define=SABLEEN_VERIFY_LIVE_CATALOG=true` to the first command to include dramas and animated series from the current charts. The second command fetches every bundled FlickReels episode, decodes audio and video to the end, and checks duration, byte count and SHA-256.

```sh
flutter test --no-pub --dart-define=SABLEEN_VERIFY_FULL_CATALOG=true --name="Every catalog episode has a selectable full-length source" integration_test/playback_test.dart -d DEVICE
python tool/ci/check_flickreels.py --report full-episode-decode.json
```

To exercise every available full episode in the native player, run the command below. It opens each episode from the application's catalog and checks duration and video output. For the current catalog, each episode must play through 12 seconds. The test log includes the result for each episode.

```sh
flutter test --no-pub --dart-define=SABLEEN_VERIFY_ALL_FULL_MEDIA=true --name="Each available full episode plays in the theater" integration_test/playback_test.dart -d DEVICE
```

## Stable releases

Pull requests run quality checks, platform builds, and smoke tests. A push or manual run on `main` can publish the version in `pubspec.yaml` after those checks, APK signing, and package digest verification pass. Set the repository secrets `ANDROID_RELEASE_KEYSTORE` and `ANDROID_RELEASE_PASSWORD` and the repository variable `ANDROID_RELEASE_CERT_SHA256`. The release key alias is `sableen`. The publisher verifies the uploaded draft assets against `SHA256SUMS` before publishing and attaches build provenance. [Release workflow](../.github/workflows/stable.yml) · [Rust release tooling](../tool/ci-rs/src/release.rs)

Configure `SABLEEN_REQUIRE_FULL_SOURCE_AUDIT=true` or `SABLEEN_PUBLISHER_FEED` in repository variables to require the full publisher audit before publication. It checks season coverage and measures batches of up to 200 episodes against the same feed digest. Failed audits block release. See `source-plan` and `source-measurements-*` for diagnostics. The standard workflow tests the application and bundled media with the CENC fixture. The source audit additionally verifies authorized full-duration media, its renditions, and the corresponding online and offline playback. [Source audit](../tool/ci/check_streams.py)
