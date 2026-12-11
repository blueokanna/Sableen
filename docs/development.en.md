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

## Home recommendations

For You and both publisher channels use up to 512 local episode records. Each channel limits the candidate pool while retaining viewing evidence from other channels. Actual watch time decays with a 21-day half-life. Candidates share genres and title bigrams with watched titles. Chart-weighted sampling supplies a cold start. A manual refresh reranks the active channel, including when the latest chart request fails. [Ranking inputs](../lib/library.dart) · [Affinity weights](../rust/src/api/library.rs)

After the last episode, playback checks for the next season’s premiere. Bundled records carry series identifiers. Online records can match on the complete normalized title and consecutive season numbers. Native clients can look up the full title and load the next season’s episodes on demand. Reopening a completed finale also checks for the following season. After the series ends, autoplay samples similar titles by genre and title overlap, recycling older selections once the related pool is exhausted. A published gap within a season leaves the episode picker available. [Season identity](../lib/season_identity.dart) · [Related titles](../lib/related_titles.dart)

Eight seconds without playhead or buffer progress triggers a source reopen. Transient open errors, unexpected interruptions and stalls share two automatic attempts per selection, delayed by one and two seconds. Recovery retains the episode, position and playback rate. Leaving, switching episodes or backgrounding the player cancels a scheduled retry. The local `playbackRate` preference defaults to 1× on older installs and when invalid. [Player recovery](../lib/playback.dart) · [Stall detection](../lib/playback_stall.dart)

On Windows, the following live regression opens each season finale of *纨绔世子，我的目标是娶公主* and seeks to three seconds before the end. It waits for the player’s completion event and checks decoding and playback speed on the season-two premiere and the subsequent recommended title. The test needs an available index and media origin.

```powershell
flutter test -d windows --dart-define=SABLEEN_VERIFY_LIVE_SEASONS=true '--name=Live Hongguo index resolves consecutive seasons' integration_test/playback_test.dart
```

## Search and playback layout

Search shows local matches first. Ranking considers title prefixes, substrings, term order, genres and synopses, with character-bigram similarity for minor typos. After a 260 ms pause the native client queries the Hongguo App keyword API through the same anonymous installation used for playback. Requests reuse the 7.2.2.32 signer, accept only branch-0 digests, and merge at most three cursor pages. The website index is used when the App request fails or returns an empty page. If it also fails, local results remain; a successful empty App answer does not raise a network warning. Results share the same catalog, episode lookup and playback path as chart entries. [Ranking](../lib/search.dart) · [App search](../rust/src/hongguo/search.rs) · [Website fallback](../rust/src/api/discovery.rs)

Queries and result IDs are cached for 60 seconds, up to 20 entries, and cleared when charts refresh. The App index returns metadata only; episode lists still load through the anonymous series API when a title is opened. Search and playback share one anonymous installation, so a search does not register a second identity. System proxy resolution is cached for 30 seconds. Cover URLs must be public HTTPS; signed `novel-pic` objects from trusted hosts are reduced to 640-wide JPEG variants.

Cards prompt viewers to open a title to load its episodes when native episode lookup is available. The card shows loading in place and updates when the episode list arrives. Cards and the episode picker display source status for full episodes, on-demand streams and public previews.

`TheaterMotion` defines the Material 3 Expressive springs, panel transitions and poster path. One animation drives the header, controls and scrim. Episode swipes settle from their release position and velocity. With reduced motion, controls and panels switch immediately, swipes still change episodes, and a static icon indicates loading. Flutter composites the poster flight and keeps the video texture mounted. [Motion parameters](../lib/theater_motion.dart) · [Episode swipes](../lib/episode_swipe.dart)

Tap the center to play or pause. Tap the surrounding area or press `C` to toggle the controls. They hide after three idle seconds during playback, and buffering and playback events do not restart the timer. Controls stay up while playback is paused, the timeline is being dragged, or a panel is open. The More menu and accessibility actions can hide them on demand. Autoplay keeps the controls hidden and waits for an open panel to close before advancing. [Playback state](../lib/playback.dart) · [Player controls](../lib/playback_chrome.dart)

On Android 12 and later, playback requests a seamless display mode at the same resolution when the current refresh rate is incompatible with the video cadence. Eligible rates start at 60 Hz. The app clears the request when playback pauses or the app leaves the foreground. Android selects the final display mode. [Android display mode handling](../android/app/src/main/kotlin/com/blue/sableen/MainActivity.kt)

Compact portrait layouts place the title, episode picker and timeline in the bottom safe area. Side actions have 48 dp targets with 12 dp gaps and move into the footer when height is limited. The landscape shortcut follows the bottom edge of the video. It waits for system rotation and falls back to local rotation if the window stays in portrait. The episode picker opens in a side panel in landscape when the usable area is at least 840 dp wide and 480 dp high. A reported hinge or half-open fold keeps the player and panels within one continuous display area. [Viewport](../lib/playback_window.dart) · [Player panels](../lib/player_sheet.dart)

On mobile, Permissions and Features opens the OS app settings. Android devices with picture-in-picture support can also toggle the player shortcut and manage system authorization from that page. The system authorization status refreshes on return. [Permission settings](../lib/device_access_settings.dart)

Each theater reuses one player and keeps the video widget mounted across episodes. The libmpv demux limits for forward and backward data are 12 MiB and 2 MiB on mobile and 16 MiB and 4 MiB on desktop. Disk caching is disabled. Decoded frames, textures, and platform resources contribute separately to process memory. Posters are decoded near their display size with a 24 MiB image cache budget. The timed comment overlay reuses up to 64 text layouts and disposes them when it is removed. [Buffer limits](../lib/player_open.dart) · [Comment overlays](../lib/danmaku.dart)

Sample Android playback memory in one process on the same device using the same episodes and quality. Run `adb -s SERIAL shell dumpsys meminfo com.blue.sableen` before entering the player, after the first frame, after switching back and forth, and after returning to the theater. Record `TOTAL PSS`, `Native Heap`, and `Graphics` after the same wait at each stage. The player, CENC sessions, and reduced motion have separate regression tests. [Playback integration tests](../integration_test/playback_test.dart) · [Presentation tests](../test/playback_presentation_test.dart)

An API 35 x86‑64 emulator played the first two publisher HLS episodes of *The Lady from the Northeast, Season 3* at 720 dp wide. Both releases decoded 1080 × 1920 video. The table shows process PSS in KiB from one run per release APK on the same device. The playback clock advanced across each in-player sample.

| Version | Catalog | Episode 1 | Episode 2 | Back to episode 1 | Exit to catalog |
| --- | ---: | ---: | ---: | ---: | ---: |
| 1.0.2 | 135713 | 155959 | 152033 | 160173 | 153742 |
| 1.0.3 (`66acfb4`) | 150819 | 167419 | 168387 | 168337 | 163937 |

In this run the 1.0.3 process used about 16 MiB more PSS during episode 2. The separate CENC fixture test reported `mediacodec` on the API 35 emulator and `d3d11va-copy` on Windows. Handset memory and power consumption require measurements on physical devices.

## Native CENC

On each encrypted episode and its encrypted renditions, configure the media HTTPS `url`, ciphertext `bytes` and `sha256`, and the publisher’s HTTPS `clearKeyUrl`. Rust reads and deduplicates KIDs from `tenc` and sends a JSON POST with `type` set to `temporary`. The endpoint must return a `keys` array of JWKs with `kty` set to `oct`, using unpadded base64url for `kid` and `k`. [Catalog validation](../rust/src/api/library.rs) · [License exchange](../rust/src/cenc/license.rs)

The native proxy supports non-fragmented MP4, `cenc` AES-CTR, inline `senc` in `stbl`, 8- or 16-byte IVs, and whole-sample or subsample encryption. It restores the format from `frma` and replaces protection information and the applicable auxiliary tables with equal-length `free` boxes to preserve offsets. [MP4 and byte-range implementation](../rust/src/cenc/)

### Hongguo app playback

When a catalog entry only has a `hongguoduanju.com` page and a preview clip, the native client can complete the episode list and stream episodes on demand through the anonymous device API. On first playback Rust registers an anonymous installation with no account information and stores its `device_id`, `install_id` and guest cookies. Later requests reuse the same identity; empty responses or device rejection rotate the installation. Playback requests use the app's v5 parameter order and signature, then derive a 16-byte content key from `spade_a`. The key remains in Rust memory while the loopback CENC proxy decrypts byte ranges and rewrites the container, so Flutter only sees a `127.0.0.1` URL. [Anonymous device and API](../rust/src/hongguo/) · [Flutter playback bridge](../lib/hongguo_playback.dart)

App episode lists are cached per title for 12 hours, with at most 12 titles retained. Progress, favorites and searches remain local. Web builds omit this path and continue to use publisher HLS or verified MP4 files.

```powershell
$fixture = (Resolve-Path rust/tests/data/cenc-av.mp4).Path
flutter test "--dart-define=SABLEEN_CENC_TEST_FILE=$fixture" --name="Native theater" integration_test/playback_test.dart -d windows

$env:SABLEEN_HONGGUO_LIVE_EPISODE = "7706514645208534041"
cargo test --manifest-path rust/Cargo.toml hongguo:: -- --ignored --nocapture
```

Live anonymous-device and episode-list tests create a temporary installation and do not modify account data. When `SABLEEN_FFMPEG` is set, the playback test also decodes the first three seconds through FFmpeg; otherwise it verifies resolution, key derivation and proxy startup only.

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
