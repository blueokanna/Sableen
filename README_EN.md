<p align="center"><img src="assets/brand/sableen.png" alt="Sableen" width="76"></p>
<h1 align="center">Sableen</h1>
<p align="center"><a href="README.md">简体中文</a> · <a href="https://github.com/blueokanna/Sableen/releases">Releases</a> · <a href=".github/workflows/stable.yml">Build and release workflow</a></p>

Sableen is an independently maintained, cross-platform player for Chinese short dramas and animated series. Flutter provides the catalog, episode picker and player interface. Rust handles public charts, recommendation ranking, catalog validation, media verification and viewing history encoding. Guest access is available, with progress, favorites, recent searches and preferences stored on the device.

<p align="center"><img src="docs/screenshots/windows-theater.webp" alt="Windows catalog with category filters, search and a two-column shelf" width="960"></p>

## Screenshots

The screenshots below show locally built Windows and Android applications.

| Android catalog | Animation filter | Episode picker |
| :---: | :---: | :---: |
| <img src="docs/screenshots/android-theater.webp" alt="Android catalog with search and category filters" width="256"> | <img src="docs/screenshots/android-animation.webp" alt="Android catalog filtered to animated series" width="256"> | <img src="docs/screenshots/android-episodes.webp" alt="Android episode picker with range navigation and the current episode" width="256"> |

| Previews and official links | Title details | Appearance settings |
| :---: | :---: | :---: |
| <img src="docs/screenshots/android-preview-picker.webp" alt="Episode picker showing a preview, official links and unavailable episodes" width="256"> | <img src="docs/screenshots/android-details.webp" alt="Android title details panel" width="256"> | <img src="docs/screenshots/android-settings.webp" alt="Android layout, language, color and navigation styles" width="256"> |

| Windows portrait playback | Offline download panel |
| :---: | :---: |
| <img src="docs/screenshots/windows-playback.webp" alt="Fullscreen Windows player with portrait video, timeline and current resolution" width="480"> | <img src="docs/screenshots/windows-downloads.webp" alt="Offline download panel in the Windows player" width="480"> |

## Features and catalog

| Feature | Behavior |
| --- | --- |
| Catalog and search | Browse public live-action and animated charts. Filter by title, genre, category and favorites. Recommendations consider chart position, watch time, genre and recency. Cached charts and the bundled catalog are available when live requests fail. |
| Episode selection and resume | View episodes in published order, with range navigation, progress and official links. Switch between verified seasons or editions. Autoplay advances through consecutive full episodes and stops at a gap. |
| Playback controls | Seek, change speed or available renditions, adjust picture fit, use fullscreen and enter picture-in-picture on supported devices. Import time-stamped comments for the current episode and adjust row count, speed and opacity. |
| Local records | Retains up to 512 episode history entries and ten recent searches. Progress is recorded by title, edition and episode. |
| Offline downloads | Downloads start explicitly from the download panel. Native transfers support pause, resume, mirror retries and eight concurrent HTTP ranges for eligible files. Copies become playable from Downloads after byte count and SHA-256 verification. |

The bundled catalogs index 1,596 episodes across 20 live-action titles and 6,804 episodes across 20 animated titles. Each of the 40 titles includes official Hongguo links for its first three episodes. Of the 38 titles outside the table below, 37 have a first-episode preview. The index records published order and available links. The official website controls access and playback conditions. [Live-action catalog](assets/catalogs/hongguo.json) · [Animated catalog](assets/catalogs/comic.json) · [Official episode index](assets/publishers/hongguo-guests.json)

The native player includes the following full episodes via public FlickReels HLS streams. Availability depends on the publisher. The episode picker labels previews. [Publisher media records](assets/publishers/flickreels.json)

| Title | Edition | Bundled full episodes |
| --- | --- | --- |
| The Lady from the Northeast Season 3 (少夫人来自东北3) | FlickReels | Episodes 1–12 |
| Reborn at 18: The Great-Grandma Takes Charge Season 5 (十八岁太奶奶驾到，重整家族荣耀第五部) | FlickReels, 103 episodes listed by the publisher | Episodes 1–19 |

### Playback shortcuts

| Action | Input |
| --- | --- |
| Previous or next episode | `↑` or `↓`, and `Page Up` or `Page Down`. On touchscreens, swipe up for the next episode and down for the previous episode. |
| Play or pause | `Space` or `K` |
| Seek back or forward by ten seconds | `←` or `→` |
| Toggle fullscreen | `F` or double-click the video |
| Open or close the episode picker | `J` |

## Installation

Obtain the package for the target platform from the release page. Official release assets include SHA-256 checksums. The Android APK uses the release signing certificate. [Releases](https://github.com/blueokanna/Sableen/releases)

| Platform | Distribution | Build or verification target |
| --- | --- | --- |
| Windows x64 | Inno Setup installer | Installation, asset verification and application launch |
| Android 7.0 and later | Universal APK | ARM64, ARMv7 and x86-64, with ADB installation |
| Ubuntu 24.04 x64 | DEB | Installation, asset verification and application launch |
| Web | ZIP | Flutter frontend, Rust Wasm and offline application shell |
| macOS and iOS | CI builds | macOS application, iOS simulator tests and unsigned iOS device build |

Local builds use Flutter `3.47.9`, Dart `3.13.7` and Rust `1.99.1`. Windows requires the Visual Studio desktop C++ workload, x64 Visual C++ runtime and Inno Setup 6. Android requires JDK 17, the project’s Android SDK and NDK, and Platform Tools for deployment. [Local builds](docs/development.en.md#local-builds) · [Toolchain setup](.github/actions/setup/action.yml)

## Media and data

Native streaming disables the libmpv disk cache. For native CENC playback, Rust reads encrypted data over HTTPS using byte ranges, obtains temporary keys from the publisher’s Clear Key endpoint, and decrypts on demand in memory. A session-specific loopback URL supplies the media and is revoked on episode change or exit. The bundled catalog currently has no publisher Clear Key endpoints. [CENC integration](docs/development.en.md#native-cenc)

Web streaming requires a Service Worker controlling the page. The worker preserves byte ranges and fetches media using anonymous CORS and `no-store`. Explicit downloads use the site’s Cache Storage and play from local blobs. Clearing site data removes those copies. Previously downloaded encrypted native media still requires a connection for its temporary license. [Web deployment](docs/development.en.md#web-deployment)

## Development and releases

CI checks Rust and Flutter analysis, unit and integration tests, media digests, platform builds and installation. Stable publication also requires authorized media coverage, matching release asset digests and build provenance. [Build and media verification](docs/development.en.md) · [Workflow](.github/workflows/stable.yml)

## Licensing and third-party content

Sableen is an independent project unaffiliated with Hongguo and its operator. The repository license applies to project code. Third-party content and trademarks belong to their respective rights holders. Use of third-party content and services is subject to applicable law, platform terms and the scope of authorization. The project is provided under the terms of its license. [License](LICENSE) · [Issues and rights inquiries](https://github.com/blueokanna/Sableen/issues)
