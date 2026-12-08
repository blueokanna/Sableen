<p align="center"><img src="assets/brand/sableen.png" alt="Sableen" width="76"></p>
<h1 align="center">Sableen</h1>
<p align="center"><a href="README.md">简体中文</a> · <a href="https://github.com/blueokanna/Sableen/actions/workflows/stable.yml">GitHub Actions</a> · <a href="https://github.com/blueokanna/Sableen/releases">GitHub Releases</a></p>

Sableen is an independently maintained, cross-platform player for Chinese short dramas and animated series. Flutter provides the interface and playback controls. Rust fetches public charts, ranks recommendations, parses catalogs, validates media and encodes viewing history. Guest viewing is available, with viewing history and preferences stored on the device.

The theater opens on “猜你喜欢”. On startup, Rust fetches up to five pages each from Hongguo’s public live-action and animated charts. New viewers get a weighted random order based on chart positions. With viewing history, recently watched genres receive priority. Search and favorites use the broader catalog. When the charts are unavailable, the theater uses the last successful charts and bundled catalog.

**Catalog status.** The bundled catalogs list 1,596 episodes across 20 live-action titles and 6,804 across 20 animated titles. All 40 titles link to the first three episodes on Hongguo’s official website. In the native player, guests can play episodes 1–12 of *The Lady from the Northeast Season 3* and episodes 1–19 of the FlickReels edition of *Reborn at 18: The Great-Grandma Takes Charge Season 5*. Of the remaining 38 titles, 37 have a ten-second first-episode preview. [Live-action catalog](assets/catalogs/hongguo.json) · [Animated catalog](assets/catalogs/comic.json) · [Hongguo player links](assets/publishers/hongguo-guests.json) · [FlickReels records](assets/publishers/flickreels.json)

Hongguo lists 102 episodes for *Reborn at 18* season 5 and FlickReels lists 103. The episode picker lets viewers switch editions and saves progress using each edition’s own episode order.

<p align="center"><img src="docs/theater.webp" alt="The theater at phone and desktop widths" width="900"></p>

## Playback and offline storage

In the episode picker, select “官网观看” or the external-link icon to open the episode on Hongguo’s website. Sableen checks the link against the published title and episode number. The website controls access to its episodes and manages viewing progress there.

Live charts add links for episodes explicitly marked open and supplied with a public episode identifier. For bundled titles, Sableen matches the new links against the known episode order. In-app playback of a complete season requires authorized media for every episode in that season.

Episodes 1–12 of *The Lady from the Northeast Season 3* (《少夫人来自东北3》) use public HLS streams from FlickReels in Sableen’s native 9:16 player. The player supports seeking, resume and offline playback after the downloaded segments pass whole-episode verification. The publisher’s guest pages for episodes 13–96 direct viewers to its app. Sableen marks episodes with neither an in-app source nor an official player link as “暂无正片”. [Publisher’s episode 1](https://www.flickreels.net/playlist/the-lady-from-the-northeast-season-3/16829/episode-1) · [Episode 96](https://www.flickreels.net/playlist/the-lady-from-the-northeast-season-3/16829/episode-96)

Select an episode marked “播放片段” to play its preview in Sableen. Playback stops at the end of the preview. Episodes with saved Sableen history show a resume time or completion status.

Search by title or genre and combine the results with catalog and favorites filters. Reuse, remove or clear the ten latest searches. In the episode picker, select or copy the title, open the synopsis and see the published cast credits. Select a credited actor to view their work on Hongguo’s website. During playback, swipe up or down to change episodes. Use ↑ or Page Up for the previous episode, ↓ or Page Down for the next, Space or K to play or pause, and ← or → to seek by ten seconds. F or a double-click toggles fullscreen, and J toggles the episode picker.

The player fits the video’s actual aspect ratio and offers a fill mode. Import timed comments for the current episode as a JSON array, for example `[{"time_ms":1500,"text":"Comment"}]`. Rust validates the text and timestamps. The player lets you adjust rows, scrolling speed and opacity. Near the end of an episode, the native player can fetch and validate the next episode’s public publisher HLS playlist.

Autoplay follows the published order. Catalog entries in the same verified series are sorted by season number. Switch seasons from the desktop episode panel or the mobile sheet. Playback can cross adjacent seasons when the outgoing final episode and incoming first episode are available in full. A missing episode or season stops the sequence. After the final season, the player can continue with a recommended title that has full media and has yet to play in the current session. Recommendations start in random order and adapt to actual viewing time, genre and recency as history accumulates.

The player supports speed and rendition selection and resumes from local progress. The app retains up to 512 entries keyed by series and episode ID. “暂无正片” marks episodes awaiting a full file. Hongguo sign-in and cross-device history require an authorized provider integration. [Hongguo privacy policy](https://reading.snssdk.com/wap-hongguo/dr-privacy-v3.html) · [Pangle content SDK documentation](https://www.csjplatform.com/en/supportcenter/28549)

Sableen’s interface and built-in player have no ad placements. “红果官网登录” opens Hongguo’s website, where official episode pages use the browser’s Hongguo session. Hongguo controls sign-in prompts, ads and playback availability on its website.

The interface uses `material_ui 1.12.0`, with Material 3 theming, the library’s Expressive icon and elevated button variants, and the newer slider and progress indicator geometry. The native player prefers available hardware decoders. Browsers select their own decoding path. Actual acceleration depends on the device, drivers and codec.

Native downloads follow system proxy settings and process up to two episodes concurrently. New downloads of at least 1 MiB use eight HTTP ranges. Older two-part transfers resume at their saved offsets. Servers that ignore ranges fall back to a whole-file download. Transfers can pause and retry using a cataloged mirror. A file becomes available offline after byte-count and SHA-256 verification. The Web app uses the site’s Cache Storage. Clearing site data removes those copies.

### Native CENC playback

In the episode record under `assets/catalogs`, supply the encrypted MP4’s HTTPS `url`, ciphertext `bytes` and `sha256`, and the publisher’s HTTPS `clearKeyUrl`. Include the corresponding `clearKeyUrl` on each encrypted entry in `encodings`. Rust reads track KIDs from `tenc` and sends a JSON POST with session type `temporary`. The publisher endpoint must accept this request and return a `keys` array of `oct` JWKs with unpadded base64url `kid` and `k` values.

Opening an episode for streaming reads HTTPS ranges through the system proxy. Rust handles keys, ciphertext and decrypted ranges in memory. The native player opens the session’s loopback URL directly with its media disk cache disabled. Switching episodes or leaving the player revokes that URL. An encrypted copy opened from Downloads still requires a connection for its temporary license. Viewing progress, preferences and explicit downloads use their own storage.

The reader supports non-fragmented MP4 with AES-CTR `cenc`, inline `senc` in `stbl`, 8- or 16-byte IVs, and whole-sample or subsample encryption. The proxy restores the codec from `frma` and replaces `sinf` and encryption tables with equal-sized `free` boxes to preserve byte offsets. The bundled catalogs currently have no publisher Clear Key endpoint configured.

Web streaming requires a Sableen service worker controlling the current page. It fetches clear media with anonymous CORS and `no-store`, preserving byte ranges. If the browser disables service workers, the player displays a message before requesting media. Downloaded episodes play from local blobs.

Run these commands in Windows PowerShell to exercise the synthetic fixture. The native player test supplies the test key in memory and checks decoding, episode changes and session revocation. The Rust tests cover temporary license exchange, byte ranges and FFmpeg audio and video digest comparisons. The digest test requires `ffmpeg` on `PATH`.

```powershell
$fixture = (Resolve-Path rust/tests/data/cenc-av.mp4).Path
flutter test --no-pub "--dart-define=SABLEEN_CENC_TEST_FILE=$fixture" --name="Native theater decodes CENC" integration_test/playback_test.dart -d windows
cargo test --locked --manifest-path rust/Cargo.toml --features web-server -- --include-ignored
```

## Build and verification

The release version is `1.0.3`. CI checks version alignment across the Flutter application, Rust core, Flutter FFI plugin and Apple pods. `pubspec.yaml` supplies the build number. CI pins Flutter `3.47.9` (Dart `3.13.7`), Rust `1.99.1` and flutter_rust_bridge `2.13.0`. Run these checks from the repository root. Release tooling requires Python 3.11 or newer.

Rust uses NextJSON for JSON and RustBinary for on-device viewing history. Courierust supplies the Rust HTTP client and Web server. The native player uses the Rust client to fetch and validate public publisher HLS playlists, with proxy routes resolved by the app.

```sh
flutter pub get --enforce-lockfile
dart pub get --directory rust_builder/cargokit/build_tool --enforce-lockfile
cargo +1.99.1 fmt --manifest-path rust/Cargo.toml --check
cargo +1.99.1 clippy --locked --manifest-path rust/Cargo.toml --features web-server --all-targets -- -D warnings
cargo +1.99.1 test --locked --manifest-path rust/Cargo.toml --features web-server
flutter analyze --no-pub
flutter test --no-pub test
python -m unittest discover -s tool/ci -p "test_*.py"
```

### Live charts on the Web

Serve the compiled or extracted Flutter Web release with the Rust server below and open `http://127.0.0.1:8080`. It serves the Flutter files, charts and cast credits and supplies the headers required by Wasm. For production, route `/api/discovery` and `/api/series/{id}/cast` to this service under the same HTTPS origin as the app. A static-only deployment uses the saved charts and bundled catalog. Set `SABLEEN_LISTEN` to change the listen address.

```sh
cargo run --release --locked --manifest-path rust/Cargo.toml --features web-server --bin sableen-web -- build/web
```

Set `SABLEEN_MEDIA_DIR` to a directory of prepared media cleared for distribution to serve it read-only under `/authorized-media/`. The Rust server supports HTTP Range for clear MP4 files. Add the HTTPS URLs, durations and SHA-256 digests to the authorized publisher feed to use those files in the episode picker.

The workflow specifies system dependencies, compiler invocations and playback tests for Windows, Linux, macOS, iOS, Android and Web. The Web ZIP contains the Rust Wasm module, Flutter frontend and offline app shell. The browser streams episodes from the media CDN and verifies SHA-256 before saving offline copies. Serve the app over HTTPS with HTTP byte-range support. Serve Wasm as `application/wasm` and set `Cross-Origin-Opener-Policy: same-origin` and `Cross-Origin-Embedder-Policy: credentialless`. [Build workflow](.github/workflows/stable.yml) · [Web asset staging](tool/stage_web.py)

## Media verification

Run the command below with `curl`, FFmpeg and ffprobe installed. The verifier compares each season’s episode count, IDs and order with the publisher, checks file digests, measures video tracks and decodes a frame near the end. Stable publication requires full coverage of every season, at least one 1920 × 1080 or 1080 × 1920 rendition per episode, and coverage of the published interchangeable resolutions.

```sh
python tool/ci/check_streams.py --require-episodes --report source-measurements.json
```

Run `python tool/ci/check_flickreels.py` to fetch fresh guest playlists, decode every audio and video segment, and check each episode’s duration, 1080 × 1920 resolution, byte count and SHA-256. The PLK110 and Windows playback checks reached episode 2 automatically. On the PLK110, episode 2 resumed from history and episode 12 played from Downloads.

Use `--report publisher-measurements.json` to record each result as it completes. To recheck a specific episode, use `--series SERIES_ID --episode NUMBER`. CI runs `--check-catalog` to validate the bundled episode order, media URLs and digests before building, without making network requests.

```sh
flutter test --no-pub --dart-define=SABLEEN_VERIFY_PLAYBACK=false --dart-define=SABLEEN_VERIFY_PUBLISHER_STREAM=true --name="Guest plays past ten seconds" integration_test/playback_test.dart -d DEVICE
```

For a publisher feed covering one title, run `python tool/refresh_catalogs.py --series SERIES_ID` to import it, then `python tool/ci/check_streams.py --require-episodes --series SERIES_ID --report season-measurements.json` to verify it. Set `SABLEEN_PUBLISHER_FEED` for both commands. Export its current episode IDs with `python tool/publisher_feed.py inventory --series SERIES_ID inventory.json`.

Run `python tool/ci/audit_public.py --report guest-public.json` locally to inspect the guest player pages linked from each public season. The report records listed and measured durations, the number of frames decoded from start to finish, and HTTP 206 samples from the beginning, middle and end compared with the full download. `full_episodes_observed` counts verified full episodes and `errors` counts probe failures. Release verification also checks catalog coverage and file digests across episodes in each season.

Add `--refresh-matching-previews` to update URLs for byte-identical previews. The tool checks the original player page, episode position, listed duration, size and SHA-256. For a Windows or Android player test, use the SHA-256 of a file corresponding to a `matched_preview_ids` entry in the report and a `DEVICE` ID from `flutter devices`. The test reads the preview from the packaged catalog, plays it, seeks, reaches EOF, restores its history and verifies a download.

```sh
flutter test --no-pub --dart-define=SABLEEN_VERIFY_PLAYBACK=false --dart-define=SABLEEN_PUBLIC_PROBE_SHA256=SHA256 integration_test/playback_test.dart -d DEVICE
```

The local Android test used Android Emulator 37.3.10 on Windows, an API 35 x86_64 image and `-gpu host`. It opens the episode picker from the home screen, seeks while paused, leaves the player and resumes through history. On Android it also checks that the native video output is configured.

Use `--probe-url` with HTTPS URLs for the Hongguo home page, rankings, details or players. Detail reports include the declared season count, episode order and public identifiers. Player reports measure the listed files’ duration, dimensions and SHA-256. A reachable player with no listed media reports the verified episode number and an empty `files` array.

Run `python tool/refresh_catalogs.py --season-metadata` to update series membership and season order for the bundled titles. The original title takes the first season position when it shares the official group with an explicitly named second season, matches the sequel’s base title and was published earlier. The command updates the series and season fields.

After updating the catalog, run `python tool/refresh_catalogs.py --guest-pages` to refresh the official player links from Hongguo’s title pages. Package verification checks these links against the bundled titles and episode IDs.

```sh
python tool/ci/check_streams.py --probe-url https://hongguoduanju.com/
python tool/ci/check_streams.py --probe-url https://hongguoduanju.com/rank/hot-real-drama
python tool/ci/check_streams.py --probe-season 'https://hongguoduanju.com/detail?series_id=7706512650816982040'
python tool/ci/check_streams.py --probe-public https://hongguoduanju.com/player/7706512650816982040
```

A publisher can supply a public HTTPS feed through `SABLEEN_PUBLISHER_FEED`. The top-level object contains integer `version` (`1`) and an `episodes` array. Each entry specifies string `seriesId` and `episodeId`, a one-based integer `episodeNumber`, the full cut’s `durationMs`, and a `files` array of HTTPS `url` and SHA-256 `sha256` pairs. If the public page omits or obscures episode identities, the authorized feed must cover the published season count and agree with every recognizable public episode ID. Run `python tool/refresh_catalogs.py`, review the generated assets and commit them together. Actions reads the repository variable of the same name to verify the committed content. [Feed parser](tool/publisher_feed.py) · [Catalog refresh](tool/refresh_catalogs.py)

### Obtaining a publisher feed

Request a complete season manifest from the rights holder or an authorized content supplier. Delivery requires stable HTTPS MP4 URLs that GitHub-hosted runners can reach directly, file SHA-256 digests, full-cut durations and episode order. Supply at least one Full HD rendition per episode, preferably in H.264. Files streamed directly in the browser must support HTTP `206`, `Access-Control-Allow-Origin: *` and expose `Content-Range` through `Access-Control-Expose-Headers`. Confirm that the license covers playback on all six targets and offline downloads.

`hongguoTV` uses third-party services at runtime. The bundled ShortDrama Player backend uses episodes available on the official website. Pangle documents its content SDK for Android and iOS and requires application approval. Ask the provider specifically about cross-platform file delivery and distribution rights. [hongguoTV](https://github.com/N3urda/hongguoTV) · [ShortDrama Player](https://github.com/zuomeizuoyang/shortdrama-player) · [Content SDK onboarding](https://www.csjplatform.com/en/supportcenter/28549)

Export the current series and episode IDs for the supplier. The position in each `episodeIds` array determines the one-based episode number. Append newly published episodes in sequence and preserve existing IDs and positions. After receiving a feed, set `SABLEEN_PUBLISHER_FEED` in the same shell. Import checks the season’s current declared count and recognizable episode IDs, along with episode numbers and durations available on public players. The app uses the authorized catalog IDs for episode selection and resume.

```sh
python tool/publisher_feed.py inventory publisher-inventory.json
python tool/publisher_feed.py check
python tool/refresh_catalogs.py
python tool/ci/check_streams.py --require-episodes --report source-measurements.json
```

During catalog preparation, FFmpeg with a compatible decoder can convert SDR ByteVC2 and other supported codecs to H.264. The converter checks frame count, dimensions and track timing. Its `--benchmark` option reports timings, SSIM and file digests for the supplied input. [Conversion tool](tool/transcode_bytevc2.py)

## Stable releases

Pull requests run verification. For pushes to `main` and manual runs on `main`, publication requires successful quality checks, builds and tests on all six platforms, media verification and digest checks for all four packages. The workflow generates build provenance, compares the draft Release asset digests returned by GitHub with the tested files, and rechecks the `main` commit before publication. [Release workflow](.github/workflows/stable.yml) · [Draft and asset verification](tool/ci/release.py)

Media verification checks full episode coverage before running parallel batches of up to 200 episodes. Every batch verifies the same publisher feed SHA-256. See `source-plan` for preflight failures and `source-measurements-*` for batch results. Platform jobs still build the app and run installation and catalog checks. Publisher playback tests, distribution signing and package uploads require successful media verification.

| Platform | Distribution | Verification |
| --- | --- | --- |
| Android | Universal APK | Signature, certificate fingerprint and emulator playback |
| Windows x64 | Installer | Installed assets and application window |
| Ubuntu 24.04 x64 | DEB | Installed assets and application window |
| Web | ZIP | Extracted distribution tested in Chrome |
| macOS and iOS | CI builds | macOS and iOS simulator playback, unsigned iOS device build |

Android signing uses repository secrets `ANDROID_RELEASE_KEYSTORE` (Base64 keystore with alias `sableen`) and `ANDROID_RELEASE_PASSWORD` (shared keystore and key password), plus the repository variable `ANDROID_RELEASE_CERT_SHA256` (lowercase hexadecimal fingerprint). Releases include `SHA256SUMS`. Verify a file’s build provenance with `gh attestation verify <file> --repo blueokanna/Sableen`.

## Disclaimer

Sableen is an independently developed and maintained project for technical study and exchange. It has no affiliation, partnership, endorsement or official authorization from Hongguo or its operator. Third-party names and trademarks identify the relevant services and remain the property of their respective owners.

- **Third-party content and services.** Third-party operators control their services, interfaces and content. Rights to videos, cover images, text and other materials belong to their respective owners. The repository license applies to the applicable project code. Use of third-party content or services requires the relevant permissions. [Project license](LICENSE)
- **Permitted use.** Users must comply with applicable law, service terms and permissions from rights holders. Do not circumvent payment requirements, access controls or other protective measures, or download, reproduce, distribute or commercially exploit material without authorization. These obligations also apply to technical study and research.
- **Availability and account risk.** Third parties may change, limit or discontinue their services. Catalog, playback, download and account availability depend on the provider and the scope of authorization. Use of an unofficial client may result in access restrictions or discrepancies in data.
- **Limitation of liability.** The project is provided as is. To the extent permitted by applicable law, maintainers disclaim liability for losses arising from its use. Statutory rights and liabilities that cannot be excluded or limited remain in effect.
- **Rights inquiries.** Rights holders can open an issue identifying the work and the specific material in question and providing evidence of ownership or authority to act. Maintainers will review the report and correct or remove the material or disable the relevant functionality as appropriate. Keep credentials and other sensitive information out of public issues. [Issue tracker](https://github.com/blueokanna/Sableen/issues)
