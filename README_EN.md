<p align="center"><img src="assets/brand/sableen.png" alt="Sableen" width="76"></p>
<h1 align="center">Sableen</h1>
<p align="center"><a href="README.md">简体中文</a> · <a href="https://github.com/blueokanna/Sableen/actions/workflows/stable.yml">GitHub Actions</a> · <a href="https://github.com/blueokanna/Sableen/releases">GitHub Releases</a></p>

Sableen is an independently maintained, cross-platform player for Chinese short dramas and animated series. Flutter provides the interface and playback controls. The Rust core parses catalogs, validates media records and encodes viewing history. The current version offers guest access and stores viewing history and preferences on the device.

**Catalog status.** The two bundled catalogs list 1,596 episodes across 20 live-action titles and 6,804 across 20 animated titles. All 40 media records describe first-episode previews. Comparing the recorded video durations with the publisher’s listed durations gives **0 full episodes**. This snapshot does not meet the stable release requirements. [Live-action catalog](assets/catalogs/hongguo.json) · [Animated catalog](assets/catalogs/comic.json)

<p align="center"><img src="docs/theater.webp" alt="The theater at phone and desktop widths" width="900"></p>

## Playback and offline storage

Search by title or genre and combine the results with catalog and favorites filters. Save favorites on this device from the shelf or player. Swipe up or down in fullscreen playback to move to the next or previous episode. On a keyboard, use ↑ for the previous episode, ↓ for the next, Space to play or pause, and ← and → to seek by 10 seconds.

Autoplay follows the published order. Catalog entries in the same verified series are sorted by season number. Switch seasons from the desktop episode panel or the mobile sheet. Playback can cross adjacent seasons when the outgoing final episode and incoming first episode are available in full. A missing episode or season stops the sequence. After the final season, the player can continue with a recommended title that has full media and has yet to play in the current session. Recommendations start in random order and adapt to actual viewing time, genre and recency as history accumulates.

The player supports speed and rendition selection and resumes from local progress. The app retains up to 512 entries keyed by series and episode ID. “暂无正片” marks episodes awaiting a full file. Hongguo sign-in and cross-device history require an authorized provider integration. Version 1.0.2 supports on-device resume. [Hongguo privacy policy](https://reading.snssdk.com/wap-hongguo/dr-privacy-v3.html) · [Pangle content SDK documentation](https://www.csjplatform.com/en/supportcenter/28549)

The interface uses `material_ui 1.12.0`, with Material 3 theming, the library’s Expressive icon and elevated button variants, and the newer slider and progress indicator geometry. The native player prefers available hardware decoders. Browsers select their own decoding path. Actual acceleration depends on the device, drivers and codec.

Native downloads follow system proxy settings and process up to two episodes concurrently, with up to two HTTP range requests per episode. Transfers can pause, resume and retry using a cataloged mirror. A file becomes available offline after byte-count and SHA-256 verification. The Web app uses the site’s Cache Storage. Clearing site data removes those copies.

## Build and verification

The release version is `1.0.2`. CI checks version alignment across the Flutter application, Rust core, Flutter FFI plugin and Apple pods. `pubspec.yaml` supplies the build number. CI pins Flutter `3.47.9` (Dart `3.13.7`), Rust `1.99.1` and flutter_rust_bridge `2.13.0`. Run these checks from the repository root. Release tooling requires Python 3.11 or newer.

```sh
flutter pub get --enforce-lockfile
dart pub get --directory rust_builder/cargokit/build_tool --enforce-lockfile
cargo +1.99.1 fmt --manifest-path rust/Cargo.toml --check
cargo +1.99.1 clippy --locked --manifest-path rust/Cargo.toml --all-targets -- -D warnings
cargo +1.99.1 test --locked --manifest-path rust/Cargo.toml
flutter analyze --no-pub
flutter test --no-pub test
python -m unittest discover -s tool/ci -p "test_*.py"
```

The workflow specifies system dependencies, compiler invocations and playback tests for Windows, Linux, macOS, iOS, Android and Web. The Web ZIP contains the Rust Wasm module, Flutter frontend and offline app shell. The browser streams episodes from the media CDN and verifies SHA-256 before saving offline copies. Serve the app over HTTPS with HTTP byte-range support. Serve Wasm as `application/wasm` and set `Cross-Origin-Opener-Policy: same-origin` and `Cross-Origin-Embedder-Policy: credentialless`. [Build workflow](.github/workflows/stable.yml) · [Web asset staging](tool/stage_web.py)

## Media verification

Run the command below with `curl`, FFmpeg and ffprobe installed. The verifier compares each season’s episode count, IDs and order with the publisher, checks file digests, measures video tracks and decodes a frame near the end. Stable publication requires full coverage of every season, at least one 1920 × 1080 or 1080 × 1920 rendition per episode, and coverage of the published interchangeable resolutions.

```sh
python tool/ci/check_streams.py --require-episodes --report source-measurements.json
```

Use `--probe-url` with HTTPS URLs for the Hongguo home page, rankings, details or players. Detail reports include the declared season count, episode order and public identifiers. Player reports measure the listed files’ duration, dimensions and SHA-256. A reachable player with no listed media reports the verified episode number and an empty `files` array.

Run `python tool/refresh_catalogs.py --season-metadata` to update series membership and season order for the bundled titles. The original title takes the first season position when it shares the official group with an explicitly named second season, matches the sequel’s base title and was published earlier. The command updates the series and season fields.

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
