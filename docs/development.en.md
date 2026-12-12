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

In debug mode, `media_kit` 1.2.6 stores a native pointer for Dart hot restarts in a temporary file keyed by process ID. Windows can reuse a process ID after exit. The debug runner removes the matching file at process startup and on normal exit so a new process cannot load a stale pointer. Hot restarts within that process retain the record. [Windows runner](../windows/runner/main.cpp)

### Android

Install JDK 17, Android SDK Platform 36, CMake 3.22.1, the project’s NDK and Platform Tools. These commands produce a universal ARM64, ARMv7 and x86-64 APK and update an ADB-authorized device. An in-place update requires the same signing certificate as the installed copy. With multiple devices connected, select the target using the ADB `-s` option. When `android/key.properties` is absent, Gradle signs the release-mode APK with the local debug certificate. [Signing configuration](../android/app/build.gradle.kts)

```sh
flutter build apk --release
cargo +1.99.1 run --locked --manifest-path tool/ci-rs/Cargo.toml -- verify-assets build/app/outputs/flutter-apk/app-release.apk
adb devices -l
adb install -r build/app/outputs/flutter-apk/app-release.apk
adb shell am start -W -n com.blue.sableen/.MainActivity
```

To build only for ARM64, run `flutter build apk --release --target-platform android-arm64 --split-per-abi`. The output is `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`. Flutter adds an offset to the version code for each ABI. For `1.0.4+6`, the ARM64 APK has `versionCode` 2006 and the universal APK has 6. An in-place update also requires a version code at least as high as the installed one. When given an APK, `verify-assets` checks for all three architectures in the universal build.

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

Concurrent searches for the same term share one request. Episode lists and cast lookups use the same approach per title. The cache holds up to 20 queries and their result IDs for 60 seconds and resets on chart refresh. The catalog normally keeps 384 recent search-only titles, retaining the current response, chart entries, favorites, history and loaded series separately. Scheduled refreshes run only while a recommendation feed is visible in the foreground. Covers require public HTTPS URLs. Trusted `novel-pic` images use 640-pixel-wide JPEG variants.

Search, episode lookup and playback share one guest installation. Reads can run concurrently after initialization. Late responses cannot overwrite a newer profile. System proxy lookups share work only for identical URIs in flight. The fixed API origin reuses up to four clients for 30 seconds, keyed by proxy and response size limit. Each client caches up to three idle HTTP/1.1 connections per host. Proxies with credentials bypass this cache. [Guest session](../lib/hongguo_session.dart) · [Network configuration](../rust/src/http.rs)

Cards prompt viewers to open a title to load its episodes when native episode lookup is available. The card shows loading in place and updates when the episode list arrives. Cards and the episode picker display source status for full episodes, on-demand streams and public previews.

`TheaterMotion` defines the Material 3 Expressive springs, panel transitions and poster path. One animation drives the header, controls and scrim. Episode swipes settle from their release position and velocity. With reduced motion, controls and panels switch immediately, swipes still change episodes, and a static icon indicates loading. Flutter composites the poster flight and keeps the video texture mounted. [Motion parameters](../lib/theater_motion.dart) · [Episode swipes](../lib/episode_swipe.dart)

Tap the center to play or pause. Tap the surrounding area or press `C` to toggle the controls. They hide after three idle seconds during playback, and buffering and playback events do not restart the timer. Controls stay up while playback is paused, the timeline is being dragged, or a panel is open. The More menu and accessibility actions can hide them on demand. Autoplay keeps the controls hidden and waits for an open panel to close before advancing. [Playback state](../lib/playback.dart) · [Player controls](../lib/playback_chrome.dart)

Playback starting with a Hongguo on-demand stream on an Android handset requests `mediacodec` decoding and direct `mediacodec_embed` output. If audio advances without video dimensions, recovery can switch to GPU output within the existing retry budget. On Android 12 and later, the target cadence is the video frame rate multiplied by playback speed. Eligible seamless display modes retain the resolution and start at 60 Hz. The app clears the request on pause or when leaving the foreground. Android selects the final mode. [Android display mode handling](../android/app/src/main/kotlin/com/blue/sableen/MainActivity.kt)

Compact portrait layouts place the title, episode picker and timeline in the bottom safe area. Side actions have 48 dp targets with 12 dp gaps and move into the footer when height is limited. The landscape shortcut follows the bottom edge of the video. It waits for system rotation and falls back to local rotation if the window stays in portrait. The episode picker opens in a side panel in landscape when the usable area is at least 840 dp wide and 480 dp high. A reported hinge or half-open fold keeps the player and panels within one continuous display area. [Viewport](../lib/playback_window.dart) · [Player panels](../lib/player_sheet.dart)

On mobile, Permissions and Features opens the OS app settings. Android devices with picture-in-picture support can also toggle the player shortcut and manage system authorization from that page. The system authorization status refreshes on return. [Permission settings](../lib/device_access_settings.dart)

Routine episode and quality changes reuse the player and video widget. With disk caching disabled, libmpv limits forward and backward buffers to 8 MiB and 1 MiB on mobile and 16 MiB and 4 MiB on desktop. Flutter’s mobile image cache holds up to 48 entries and 16 MiB. Poster decode sizes use the display width and a pixel ratio capped at 2.5. Decoded frames, textures and platform resources contribute separately to process memory. The comment overlay reuses up to 64 text layouts and interpolates media time for up to 400 ms between samples near active cues. Scrolling stops on pause, buffering and reduced motion. [Buffer limits](../lib/player_open.dart) · [Comment overlays](../lib/danmaku.dart)

### Android handset measurements

The release APKs played *宝鼎少年传* at 1080P on a PLK110 running Android 17 on ARM64. Each run used one process. Swipe from episode 1 to episode 2 and back, waiting 12 seconds after each swipe and 7 seconds after leaving the player. The table shows `TOTAL PSS` in KiB from `adb -s SERIAL shell dumpsys meminfo com.blue.sableen`.

| Build | Home | Episode 1 | Episode 2 | Back to episode 1 | After exit |
| --- | ---: | ---: | ---: | ---: | ---: |
| 1.0.3 (2004) | 190310 | 343881–363445 | 352270 | 356630 | 236533 |
| 1.0.4 (2006, `nextjson` 0.1.5) | 233903 | 263664 | 264006 | 266480 | 238655 |
| 1.0.4 (2006, `nextjson` 0.1.6, 1×) | 235582 | 269098 | 269137 | 272985 | 242390 |
| 1.0.4 (2006, `nextjson` 0.1.6, 1.5×) | 230079 | 267372 | 268166 | 266207 | 237201 |

The APK SHA-256 prefixes for build 2006 are `ae51315e30c1089a` (0.1.5) and `eaf9722cdf53bc39` (0.1.6). At 1× the 0.1.6 build used 81.2 and 81.7 MiB less PSS than build 2004 after the two swipes and 5.7 MiB more after exit. Resume points and sampling times on the home screen and in episode 1 varied across runs. In a separate cold start with 0.1.6, home PSS measured 227373, 197546 and 196667 KiB at 7, 15 and 30 seconds. The `.apk mmap` contribution dropped from 71413 to 38045 KiB. Use the same delay after a cold start for home screen comparisons.

Read actual presentation timestamps for the playback SurfaceView with `adb -s SERIAL shell dumpsys SurfaceFlinger --latency LAYER`. All three playback samples with 0.1.6 at 1× had a median interval of about 33.2 ms. Intervals above 50.5 ms accounted for 0/61, 0/62 and 1/61 respectively. These short samples cover one handset and source. [Playback integration tests](../integration_test/playback_test.dart) · [Presentation tests](../test/playback_presentation_test.dart)

## Native CENC

On each encrypted episode and its encrypted renditions, configure the media HTTPS `url`, ciphertext `bytes` and `sha256`, and the publisher’s HTTPS `clearKeyUrl`. Rust reads and deduplicates KIDs from `tenc` and sends a JSON POST with `type` set to `temporary`. The endpoint must return a `keys` array of JWKs with `kty` set to `oct`, using unpadded base64url for `kid` and `k`. [Catalog validation](../rust/src/api/library.rs) · [License exchange](../rust/src/cenc/license.rs)

The native proxy supports non-fragmented MP4, `cenc` AES-CTR, inline `senc` in `stbl`, 8- or 16-byte IVs, and whole-sample or subsample encryption. It restores the format from `frma` and replaces protection information and the applicable auxiliary tables with equal-length `free` boxes to preserve offsets. [MP4 and byte-range implementation](../rust/src/cenc/)

### Hongguo app playback

For entries with only a Hongguo page or preview, the native client loads the episode list and resolves streams on demand. The guest profile stays on the device. For encrypted media, the content key stays in Rust memory. The local CENC proxy serves byte ranges to the player over `127.0.0.1`. [Anonymous device and API](../rust/src/hongguo/) · [Flutter playback bridge](../lib/hongguo_playback.dart)

Quality labels use the shorter video dimension and show the full pixel dimensions alongside it. Only renditions available for the current episode appear. A single source displays its dimensions. Manual selection requires an exact match. The original source stays active if preparation fails. Later episodes use the next lower quality when the selected one is missing, or the lowest available if all are higher. Closing the player clears this preference. [Source selection](../rust/src/hongguo/playback.rs) · [Quality picker](../lib/video_quality.dart)

On the PLK110, `adb shell dumpsys media.resource_manager` reported `c2.qti.hevc.decoder` for all five sizes of *宝鼎少年传* episode 1 (1920×1080, 1280×720, 960×540, 854×480 and 640×360). Build 2006 with `nextjson` 0.1.6 stayed paused at 1:51 through every change and carried 360P over to episode 2. The process held no active decoder 7 seconds after exit. After an app restart, episode 2 opened at 1080P and retained the 1.5× playback speed.

The Windows regression uses the first two episodes of *搭讪之王*, starting with `7706112726304558105`. It checks changes while paused and playing, preparation failure, revocation of the previous session and the next episode’s quality. It requires the tested renditions to be available online.

```powershell
flutter test -d windows --dart-define=SABLEEN_VERIFY_LIVE_QUALITY=true '--name=Live Hongguo quality' integration_test/playback_test.dart
```

Native clients cache episode lists for up to 12 titles for 12 hours. Progress, favorites and recent search history are stored on the device. Web builds use the catalog’s public previews and verified media. Available resolutions depend on the files supplied for each episode.

```powershell
$fixture = (Resolve-Path rust/tests/data/cenc-av.mp4).Path
flutter test "--dart-define=SABLEEN_CENC_TEST_FILE=$fixture" --name="Native theater" integration_test/playback_test.dart -d windows

$env:SABLEEN_HONGGUO_LIVE_EPISODE = "7706514645208534041"
cargo test --manifest-path rust/Cargo.toml hongguo:: -- --ignored --nocapture
```

Live tests use temporary guest installations. `live_anonymous_playback_decodes` reports the available sizes and the selected short edge in pixels, then runs FFmpeg to decode the first three seconds of video and audio from the local proxy. It looks for `ffmpeg` on `PATH` by default. Set `SABLEEN_FFMPEG` to specify the executable path.

## Web deployment

The Web distribution contains the Flutter frontend, Rust Wasm and an offline application shell. Run `sableen-ci stage-web build/web` after building Flutter to generate the service worker and its asset digests. Serve the app over HTTPS with HTTP byte ranges, `application/wasm`, `Cross-Origin-Opener-Policy: same-origin` and `Cross-Origin-Embedder-Policy: credentialless`. [Web workflow](../.github/workflows/stable.yml) · [Offline asset staging](../tool/ci-rs/src/web.rs)

The service worker uses `credentials: omit` and `cache: no-store` for playback. Cross-origin full episodes and HLS segments require anonymous CORS. Cross-origin downloads also require exposure of the `Content-Range` response header. Public Hongguo 360P previews support direct embedding in a video element. The browser restricts script access to the response and may fetch the entire clip at once. [Media request policy](../web/sableen-stream.js)

Run `npm ci` in `tool/ci` to install the Chrome test dependencies. From the project root, run the following command to check public preview decoding in both channels, single-resolution labels, playback speed across titles and picture-in-picture when supported.

```sh
SABLEEN_VERIFY_PLAYBACK=false SABLEEN_VERIFY_PREVIEWS=true node tool/ci/web.cjs build/web
```

When the publisher audit is disabled, the Web workflow generates portrait and landscape clips in a temporary copy of the unpacked release and recomputes the offline asset digests. Chrome checks autoplay, swiping in both directions, episode selection, quality changes while paused, resume, download SHA-256 and decoded dimensions after reopening offline. The test removes the temporary copy on exit. To run it locally, put `sableen-ci` and FFmpeg with `libx264` and AAC support on `PATH`. Full-episode verification still requires a verified publisher feed. [Test media](../tool/ci/web-playback.cjs) · [Chrome checks](../tool/ci/web.cjs)

```sh
node tool/ci/web-playback.cjs build/web
```

The local service below provides static assets, live charts, search and cast credits. It listens on `127.0.0.1:8080` by default, with an override through `SABLEEN_LISTEN`. In production, forward `/api/discovery`, `/api/search` and `/api/series/{id}/cast` under the app’s HTTPS origin. Web search uses the public website index and retains local matches when the index is unavailable. The optional `SABLEEN_MEDIA_DIR` points to media cleared for distribution, which the server exposes as read-only MP4 resources with Range support under `/authorized-media/`. [Web server](../rust/src/bin/web.rs)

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
