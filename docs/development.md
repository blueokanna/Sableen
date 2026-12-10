# 本地构建、媒体接入与发布

[English](development.en.md) · [项目主页](../README.md)

## 本地构建

CI 固定 Flutter `3.47.9`、Dart `3.13.7`、Rust `1.99.1` 和 flutter_rust_bridge `2.13.0`。版本检查、验包和发布由 `sableen-ci` 执行。现有片源维护脚本及其测试使用 Python 3.11 或更高版本。在仓库根目录按锁文件恢复 Flutter 和 Cargokit 依赖。Flutter、Rust crate、FFI 插件和 Apple Pod 的发行版本由 CI 核对，应用构建号以 `pubspec.yaml` 为准。[工具链配置](../.github/actions/setup/action.yml)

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

安装 Visual Studio 的「使用 C++ 的桌面开发」工作负载与 Inno Setup 6。项目打包脚本从 `build/windows/x64/runner/Release` 收录应用和运行资源。从仓库根目录执行构建，并将 `APP_VERSION` 设置为应用版本、`SABLEEN_VC_REDIST` 设置为含 `vcruntime140_1.dll` 的 x64 Visual C++ CRT 目录。使用 Inno Setup 编译器编译 `tool/ci/windows.iss`，默认产物为 `dist/Sableen-windows-x64-setup.exe`。可通过编译器的输出目录选项指定其他路径。[安装包定义](../tool/ci/windows.iss) · [运行库定位与安装验证](../.github/workflows/stable.yml)

```powershell
flutter build windows --release --no-pub
```

### Android

准备 JDK 17、Android SDK Platform 36、CMake 3.22.1、项目指定的 NDK 和 Platform Tools。以下命令生成包含 ARM64、ARMv7 和 x86-64 的通用 APK，并将其覆盖安装到 ADB 已授权的设备上。覆盖安装要求设备上现有应用与 APK 使用相同证书。连接多台设备时，通过 ADB 的 `-s` 选择目标设备。构建时若未配置 `android/key.properties`，Gradle 使用本机调试证书签署 Release 模式 APK。[签名配置](../android/app/build.gradle.kts)

```sh
flutter build apk --release
cargo +1.99.1 run --locked --manifest-path tool/ci-rs/Cargo.toml -- verify-assets build/app/outputs/flutter-apk/app-release.apk
adb devices -l
adb install -r build/app/outputs/flutter-apk/app-release.apk
adb shell am start -W -n com.blue.sableen/.MainActivity
```

## 首页推荐

“全部”随机排列当前剧单，手动换批时保证首部变化；后台榜单更新保留现有顺序，把新剧追加到末尾。“猜你喜欢”在本机读取最近 512 条分集记录。每集的贡献为实际观看时长（上限为片长）除以片长加 60 秒，再按 21 天半衰期折算。同剧同集取最大贡献，每部剧的总贡献经 `ln(1 + 总贡献)` 压缩并均分给去重的题材。候选剧按题材匹配的平均值排序，较少见的题材权重更高。同分时优先热榜，再按榜单位置加权随机抽取。 [推荐实现](../rust/src/api/library.rs) · [排序回归](../rust/src/tests.rs)

## 搜索与播放布局

搜索优先显示本机匹配项。排序综合标题前缀、连续关键字、词序、题材和简介，并以字符二元组相似度识别轻微错字。输入停顿 260 ms 后请求公开关键词索引，最多合并前 5 页。搜索与榜单共用剧目目录、分集查询和播放入口。远端失败时保留本机结果，并提供重试。[排序实现](../lib/search.dart) · [远端检索](../rust/src/api/discovery.rs)

搜索词和结果按 60 秒缓存，最多 20 条；榜单刷新时清空缓存。公开索引只返回元数据，剧集列表仍在打开剧目时按需获取。

支持原生分集查询的剧目在首次打开前显示「打开加载分集」。加载反馈留在原卡，响应到达后更新片源覆盖。卡片和选集均显示正片、按需播放和公开预览的状态。

`TheaterMotion` 集中定义 Material 3 Expressive 弹簧、面板过渡和海报航迹。播放器的顶部、底部控件和遮罩共用一个 Flutter 动画时钟，切集弹簧从抬手时的位移和速度开始。海报由 Flutter 的 Hero 图层合成，视频纹理持续挂载。导航栏模糊裁切在圆角范围内。[动效参数](../lib/theater_motion.dart) · [切集手势](../lib/episode_swipe.dart)

手机竖屏将剧名、集数、选集和时间轴固定在底部安全区。收藏、下载和更多设置贴右排列，倍速与清晰度从更多设置进入。横版画面按原比例显示，横屏按钮按实际画面下缘定位。横屏和桌面使用可自动隐藏的控制条。选集面板以同一滚动区域容纳剧目信息和分集。遮罩直接绘制，透明度合成限于控件区域。[播放器控件](../lib/playback_chrome.dart) · [选集面板](../lib/episode_picker.dart)

Android 12 及以上只在当前刷新率无法整倍匹配视频帧率时请求同分辨率的无缝显示模式，候选刷新率至少为 60 Hz。应用离开前台或暂停播放时撤销请求。最终模式由 Android 决定。[Android 显示模式](../android/app/src/main/kotlin/com/blue/sableen/MainActivity.kt)

手机上下滑动切集，播放器可在系统锁定方向时局部旋转，同时旋转状态栏和手势区的内边距。窗口宽度达到 900 dp 时，选集使用右侧面板。平板和桌面增加上集、下集按钮，键盘仍可用 `↑`、`↓` 切集，`J` 选集，`F` 切换全屏。系统开启减少动态效果时，滑动照常切集，画面保持静止。 [播放布局](../lib/playback_chrome.dart) · [切集手势](../lib/episode_swipe.dart)

切集复用同一个播放器，视频组件持续挂载。libmpv 解复用缓存的前向与回看上限在移动端分别为 12 MiB 和 2 MiB，在桌面分别为 16 MiB 和 4 MiB。磁盘缓存保持关闭。解码帧、纹理和系统播放器资源有各自的开销，进程总内存需单独测量。海报按显示尺寸解码，图像缓存上限为 24 MiB。滚动弹幕最多复用 64 份文字排版，离开弹幕层时释放。 [播放缓存](../lib/player_open.dart) · [弹幕排版](../lib/danmaku.dart)

测量 Android 播放内存时，在同一台设备、同一进程内播放同一组剧集和清晰度。分别在进入前、首帧后、往返切集后和返回剧场后运行 `adb -s SERIAL shell dumpsys meminfo com.blue.sableen`，记录 `TOTAL PSS`、`Native Heap` 和 `Graphics`，并在每个阶段使用相同的等待时间。播放器、CENC 会话及减少动态效果的回归可以单独运行。 [播放集成测试](../integration_test/playback_test.dart) · [布局与手势测试](../test/playback_presentation_test.dart)

在 API 35 x86‑64 模拟器上，以 720 dp 宽度播放片方 HLS《少夫人来自东北3》前两集，两个版本均解码为 1080 × 1920。下表为同一设备上两份 Release APK 各一次的进程总 PSS，单位为 KiB。每个播放采样点都检查了播放钟推进。

| 版本 | 目录 | 第 1 集 | 第 2 集 | 返回第 1 集 | 退出到目录 |
| --- | ---: | ---: | ---: | ---: | ---: |
| 1.0.2 | 135713 | 155959 | 152033 | 160173 | 153742 |
| 1.0.3（`66acfb4`） | 150819 | 167419 | 168387 | 168337 | 163937 |

这次采样中，1.0.3 播放第 2 集的 PSS 高出约 16 MiB。独立的 CENC 样片测试中，API 35 模拟器的 `hwdec-current` 为 `mediacodec`，Windows 为 `d3d11va-copy`。模拟器数据无法推断手机芯片上的内存或功耗。

## 原生 CENC

在剧单分集及相应加密清晰度记录中配置媒体 HTTPS `url`、字节数 `bytes`、密文 `sha256` 和片方 HTTPS `clearKeyUrl`。Rust 从 `tenc` 读取并去重 KID，向端点提交 `type` 为 `temporary` 的 JSON POST。授权端点需返回 `keys` 数组，元素为 `kty` 等于 `oct` 的 JWK，`kid` 和 `k` 使用无填充 base64url。[剧单验证](../rust/src/api/library.rs) · [授权实现](../rust/src/cenc/license.rs)

原生代理支持非分片 MP4、`cenc` AES-CTR、`stbl` 内联 `senc`、8 或 16 字节 IV，以及整样本和子样本加密。代理根据 `frma` 恢复编码标识，并以等长 `free` 盒替换保护信息和相应辅助表，保留字节偏移。[MP4 与字节范围实现](../rust/src/cenc/)

### 红果 App 按需播放

剧单只保存 `hongguoduanju.com` 页面和预览片段时，原生客户端可在打开剧目时通过匿名设备接口补全分集并按需取流。Rust 首次播放会注册一个不含账号信息的匿名安装，保存 `device_id`、`install_id` 与访客 Cookie；后续请求复用同一身份，空响应或设备拒绝时轮换安装。播放请求按 App 的 v5 参数顺序签名，随后从 `spade_a` 派生 16 字节内容密钥。密钥只保留在 Rust 内存中，媒体由本地 CENC 代理按 Range 解密并重写容器，Flutter 播放器只看到 `127.0.0.1` 地址。[匿名设备与接口](../rust/src/hongguo/) · [Flutter 播放桥接](../lib/hongguo_playback.dart)

App 分集列表按剧目缓存 12 小时，最多保留 12 部；播放进度、收藏和搜索仍只写入本机。Web 构建不包含该通道，在线播放继续使用片方公开 HLS 或已核验 MP4。

```powershell
$fixture = (Resolve-Path rust/tests/data/cenc-av.mp4).Path
flutter test "--dart-define=SABLEEN_CENC_TEST_FILE=$fixture" --name="Native theater" integration_test/playback_test.dart -d windows

$env:SABLEEN_HONGGUO_LIVE_EPISODE = "7706514645208534041"
cargo test --manifest-path rust/Cargo.toml hongguo:: -- --ignored --nocapture
```

匿名设备注册和分集接口的真实网络测试会临时生成匿名安装，不修改账号数据。若设置 `SABLEEN_FFMPEG`，播放测试还会用 FFmpeg 解码代理输出的前 3 秒；未设置时只验证取址、密钥派生和代理启动。

## Web 部署

Web 发行目录包含 Flutter 前端、Rust Wasm 和离线应用外壳。Flutter 构建完成后运行 `sableen-ci stage-web build/web`，生成 Service Worker 和资源摘要。部署时使用 HTTPS、HTTP 字节范围请求和 `application/wasm`，并配置 `Cross-Origin-Opener-Policy: same-origin` 与 `Cross-Origin-Embedder-Policy: credentialless`。在线播放依赖 Service Worker 和支持匿名 CORS 的片源。跨域下载还需要片源公开 `Content-Range` 响应头。[Web 构建工作流](../.github/workflows/stable.yml) · [离线资源打包](../tool/ci-rs/src/web.rs)

本地可通过以下命令提供静态资源、实时榜单和演职员接口。默认监听 `127.0.0.1:8080`，可用 `SABLEEN_LISTEN` 覆盖。生产部署可在应用的同一 HTTPS 站点转发 `/api/discovery` 和 `/api/series/{id}/cast`。可选的 `SABLEEN_MEDIA_DIR` 指向获准分发的媒体目录，服务通过 `/authorized-media/` 提供只读 MP4 与 Range 请求。[Web 服务](../rust/src/bin/web.rs)

```sh
cargo run --release --locked --manifest-path rust/Cargo.toml --features web-server --bin sableen-web -- build/web
```

## 片源交付与验收

授权内容清单通过 `SABLEEN_PUBLISHER_FEED` 指向可直接访问的 HTTPS 地址。清单顶层包含整数 `version`（`1`）和 `episodes` 数组。每集记录 `seriesId`、`episodeId`、从 1 开始的 `episodeNumber`、正片时长 `durationMs`，以及包含 HTTPS `url` 和 `sha256` 的 `files` 数组。清单应保留发布顺序和既有 ID，覆盖发布方标注的全季集数。完整片源审计要求每集至少一档 Full HD，并覆盖剧单记录的各档清晰度。供 Web 播放的文件优先交付 H.264，支持 HTTP 206、匿名 CORS 和 `Content-Range` 响应头公开。[清单结构](../tool/publisher_feed.py)

```sh
python tool/publisher_feed.py inventory publisher-inventory.json
python tool/publisher_feed.py check
python tool/refresh_catalogs.py
python tool/ci/check_streams.py --require-episodes --report source-measurements.json
```

`check_streams.py` 依赖 curl、FFmpeg 和 ffprobe，核对集序、字节数、SHA-256、时长、分辨率和片尾解码。单剧验收可在库存导出、导入和复核时传入 `--series SERIES_ID`。另可用 `check_flickreels.py --check-catalog` 离线检查原生 HLS 记录，或指定 `--series SERIES_ID --episode NUMBER --report REPORT.json` 实测某一已收录分集。`audit_public.py --report REPORT.json` 记录官方入口、时长、解码数量以及文件各位置 HTTP 206 内容的对照结果。[片源检查器](../tool/ci/check_streams.py) · [HLS 验收](../tool/ci/check_flickreels.py) · [公开入口检查](../tool/ci/audit_public.py)

剧单维护可使用 `--season-metadata` 刷新已核对的系列和季序，使用 `--guest-pages` 更新官网分集入口。对有解码器支持的 SDR ByteVC2 媒体，可以生成 H.264 兼容版本并复核帧数、尺寸和轨道时间。[剧单更新](../tool/refresh_catalogs.py) · [兼容编码转换](../tool/transcode_bytevc2.py)

原生 HLS 回归会检查首集解码、拖动、自动接播以及下载后的完整性。应用使用公开片源时，结果受发行方接口和 CDN 可用性影响。将 `DEVICE` 替换为 `flutter devices` 返回的设备 ID。[播放集成测试](../integration_test/playback_test.dart)

```sh
flutter test --no-pub --dart-define=SABLEEN_VERIFY_PUBLISHER_STREAM=true --name="Guest plays past ten seconds" integration_test/playback_test.dart -d DEVICE
```

全库检查加载应用实际使用的剧单，在每个原生发行版本中按集序检查正片。缺集时，测试列出该版本可选正片数和目录总集数并返回失败。在第一条命令中加入 `--dart-define=SABLEEN_VERIFY_LIVE_CATALOG=true`，可以同时核对当天热榜新增的短剧和漫剧。第二条命令重新获取已收录的全部 FlickReels 正片，逐集解码音视频至片尾，核对时长、字节数和 SHA-256。

```sh
flutter test --no-pub --dart-define=SABLEEN_VERIFY_FULL_CATALOG=true --name="Every catalog episode has a selectable full-length source" integration_test/playback_test.dart -d DEVICE
python tool/ci/check_flickreels.py --report full-episode-decode.json
```

要在原生播放器里逐集复测已收录的正片，运行下列命令。它从应用片库选中每一集，核对实际播放时长与视频输出。当前片库的每集都需要连续播放到 12 秒，每集的结果会写入测试日志。

```sh
flutter test --no-pub --dart-define=SABLEEN_VERIFY_ALL_FULL_MEDIA=true --name="Each available full episode plays in the theater" integration_test/playback_test.dart -d DEVICE
```

## 稳定版发布

拉取请求运行质量检查、平台构建和冒烟测试。`main` 的推送或手动触发通过这些检查、APK 签名与安装包摘要验证后，按 `pubspec.yaml` 的版本发布。将 `ANDROID_RELEASE_KEYSTORE` 和 `ANDROID_RELEASE_PASSWORD` 配置为仓库 Secrets，将 `ANDROID_RELEASE_CERT_SHA256` 配置为仓库变量。密钥库别名为 `sableen`。发布工具核对草稿附件的摘要，发布 `SHA256SUMS` 并附带构建来源证明。[发布工作流](../.github/workflows/stable.yml) · [Rust 发布工具](../tool/ci-rs/src/release.rs)

设置仓库变量 `SABLEEN_REQUIRE_FULL_SOURCE_AUDIT=true` 或 `SABLEEN_PUBLISHER_FEED` 后，完整片源审计成为发布门槛。审计先检查全季覆盖，再按每批最多 200 集核验同一份授权清单。预检和分批报告分别见 `source-plan` 和 `source-measurements-*`。默认工作流使用 CENC 样片验证播放链路，启用片源审计后同时验证授权正片、各档清晰度及相应的在线和离线播放。[片源审计](../tool/ci/check_streams.py)
