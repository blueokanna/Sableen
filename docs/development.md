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

`media_kit` 1.2.6 调试版为 Dart 热重启保存原生指针，临时文件名只含进程号。为避免 Windows 复用进程号后读取失效指针，调试版在进程启动和正常退出时清理当前进程号对应的文件。同一进程内的热重启仍可复用该记录。[Windows 启动代码](../windows/runner/main.cpp)

### Android

准备 JDK 17、Android SDK Platform 36、CMake 3.22.1、项目指定的 NDK 和 Platform Tools。以下命令生成包含 ARM64、ARMv7 和 x86-64 的通用 APK，并将其覆盖安装到 ADB 已授权的设备上。覆盖安装要求设备上现有应用与 APK 使用相同证书。连接多台设备时，通过 ADB 的 `-s` 选择目标设备。构建时若未配置 `android/key.properties`，Gradle 使用本机调试证书签署 Release 模式 APK。[签名配置](../android/app/build.gradle.kts)

```sh
flutter build apk --release
cargo +1.99.1 run --locked --manifest-path tool/ci-rs/Cargo.toml -- verify-assets build/app/outputs/flutter-apk/app-release.apk
adb devices -l
adb install -r build/app/outputs/flutter-apk/app-release.apk
adb shell am start -W -n com.blue.sableen/.MainActivity
```

仅构建 ARM64 时，运行 `flutter build apk --release --target-platform android-arm64 --split-per-abi`，输出为 `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`。Flutter 为分架构包添加版本号偏移。以 `1.0.4+6` 为例，ARM64 包的 `versionCode` 为 2006，通用包为 6。覆盖安装还需确保新包的 `versionCode` 不低于已安装版本。`verify-assets` 直接检查 APK 时要求通用包包含上述三种架构。

## 首页推荐

「猜你喜欢」和两个红果频道共用本机最近 512 条分集记录。分类只限制候选作品，跨频道的观看记录仍计入兴趣。排序使用实际观看时长，以 21 天为半衰期，匹配题材及与已看作品共有的连续双字。缺少观看记录时按热榜位置加权抽样。手动刷新会重排当前频道，榜单网络请求失败时仍可用缓存换片。[推荐输入](../lib/library.dart) · [兴趣权重](../rust/src/api/library.rs)

正片结束后先查同季下一集，季末再查下一季的首集。内置目录提供系列编号，在线条目使用规范化后的完整剧名和季序匹配。原生端可在季末按完整剧名补查和加载分集。重开已看完的季末记录也会检查下一季。系列结束后按题材和剧名相似度在靠前候选中抽取，相关作品都看过后从较早看过的作品继续。同一系列内有缺集时保留选集入口。[季度匹配](../lib/season_identity.dart) · [相关作品选择](../lib/related_titles.dart)

网络起播或播放中连续 8 秒没有播放或缓冲进展，会触发重新打开片源。打开失败、异常中断和停滞共用每次选集最多两次的自动重试额度，分别延迟 1 秒和 2 秒，保留集数、进度和倍速。退出、切集或进入后台会取消待执行的重试。倍速保存在本机 `playbackRate` 偏好中，旧安装和无效值使用 1×。[播放恢复](../lib/playback.dart) · [停滞判定](../lib/playback_stall.dart)

Windows 上可用以下命令复测《纨绔世子，我的目标是娶公主》。测试将两季最后一集分别定位到片尾前 3 秒，等待实际完成事件，检查第二季首集、后续推荐作品的解码输出和播放倍速。运行时需要在线索引和片源可用。

```powershell
flutter test -d windows --dart-define=SABLEEN_VERIFY_LIVE_SEASONS=true '--name=Live Hongguo index resolves consecutive seasons' integration_test/playback_test.dart
```

## 搜索与播放布局

搜索优先显示本机匹配项。排序综合标题前缀、连续关键字、词序、题材和简介，并以字符二元组相似度识别轻微错字。输入停顿 260 ms 后，原生客户端用与播放相同的匿名安装请求红果 App 关键词接口；该请求复用 7.2.2.32 签名、只接受 branch-0 摘要，并按搜索游标合并最多 3 页。App 接口失败或返回空页时才使用网页索引，网页接口再失败则保留本机结果；若 App 已成功返回空结果，不再显示网络错误。搜索与榜单共用剧目目录、分集查询和播放入口。[排序实现](../lib/search.dart) · [App 搜索](../rust/src/hongguo/search.rs) · [网页回退](../rust/src/api/discovery.rs)

相同搜索词、同一剧目的分集或演职员查询分别合并在途请求。搜索结果按 ID 缓存 60 秒，最多 20 个词，榜单刷新时清空。仅由搜索引入的剧目通常保留最近 384 条，当前响应、榜单、收藏、观看历史和已加载的分集单独保留。定时刷新只在前台显示推荐频道时执行。封面使用公开 HTTPS 地址，受信任图床的 `novel-pic` 对象转换为 640 像素宽的 JPEG 变体。

搜索、分集和播放共用一份访客安装资料。首次初始化完成后可并行读取，过期响应无法覆盖更新后的资料。系统代理只合并相同 URI 的并发解析。固定 API 域名按代理和响应大小限制复用最多 4 个客户端，复用期为 30 秒，每个客户端每主机最多保留 3 条空闲 HTTP/1.1 连接。带凭据的代理不进入缓存。[访客会话](../lib/hongguo_session.dart) · [网络配置](../rust/src/http.rs)

支持原生分集查询的剧目在首次打开前显示「打开加载分集」。加载反馈留在原卡，响应到达后更新片源覆盖。卡片和选集均显示正片、按需播放和公开预览的状态。

`TheaterMotion` 集中定义 Material 3 Expressive 弹簧、面板过渡和海报航迹。顶部、底部控件和遮罩共用一个动画时钟，切集弹簧继承抬手时的位移和速度。系统开启减少动态效果时，控件和面板直接切换，滑动仍可切集，等待加载时显示静态状态图标。Flutter 的 Hero 图层处理海报过渡，视频纹理持续挂载。[动效参数](../lib/theater_motion.dart) · [切集手势](../lib/episode_swipe.dart)

点按画面中央播放或暂停，点按周围区域或按 `C` 显示、隐藏控件。播放时控件闲置 3 秒后收起，缓冲和播放器状态通知不会重新开始计时。暂停、拖动时间轴和打开面板时保留控件，更多菜单与辅助功能操作都提供主动隐藏入口。自动接播保持底栏收起。面板打开期间遇到片尾时，关闭面板后继续接播。[播放状态](../lib/playback.dart) · [播放器控件](../lib/playback_chrome.dart)

Android 真机以红果按需视频起播时，优先使用 `mediacodec` 硬解和 `mediacodec_embed` 直接输出。若起播后只有声音、无法取得画面尺寸，恢复流程可在原有重试额度内切换到通用 GPU 输出。Android 12 及以上根据帧率与倍速的乘积请求同分辨率的无缝显示模式，候选刷新率至少为 60 Hz。暂停或离开前台时撤销请求。最终模式由 Android 决定。[Android 显示模式](../android/app/src/main/kotlin/com/blue/sableen/MainActivity.kt)

紧凑竖屏把剧名、选集和时间轴放在底部安全区。右侧操作的触控区域为 48 dp，间距 12 dp，可用高度不足时并入底栏。横屏入口跟随画面下缘。主动切换横屏时优先等待系统窗口旋转，系统锁定方向时在播放器内旋转。横向可用宽度至少 840 dp 且高度至少 480 dp 时，选集使用侧面板。系统报告铰链或半开折痕时，视频和面板落在同一块连续显示区域。[视口](../lib/playback_window.dart) · [面板](../lib/player_sheet.dart)

手机端设置的「权限与功能」可打开系统应用权限页。支持画中画的 Android 设备还可单独控制播放器是否显示小窗入口，并在同一页查看和管理系统授权。系统授权状态在返回应用后刷新。[权限设置](../lib/device_access_settings.dart)

常规切集与切档复用播放器和视频组件。libmpv 关闭磁盘缓存，移动端前向与回看缓存分别为 8 MiB 和 1 MiB，桌面端为 16 MiB 和 4 MiB。移动端 Flutter 图片缓存上限为 48 项和 16 MiB，海报按显示宽度和最高 2.5 倍像素密度估算解码尺寸。解码帧、纹理和平台资源另计。弹幕最多复用 64 份文字排版，在有弹幕显示或即将出现时按屏幕刷新节奏插值。插值窗口最长 400 ms，暂停、缓冲和减少动态效果模式下停止滚动。[播放缓存](../lib/player_open.dart) · [弹幕排版](../lib/danmaku.dart)

### Android 真机测量

在 PLK110（Android 17，ARM64）上用 Release APK 播放《宝鼎少年传》1080P。每轮在同一进程内从第 1 集滑到第 2 集，再滑回第 1 集。每次滑动后等待 12 秒，退出播放器后等待 7 秒。下表为 `adb -s SERIAL shell dumpsys meminfo com.blue.sableen` 的 `TOTAL PSS`，单位为 KiB。

| 构建 | 首页 | 第 1 集 | 第 2 集 | 返回第 1 集 | 退出播放器 |
| --- | ---: | ---: | ---: | ---: | ---: |
| 1.0.3（2004） | 190310 | 343881–363445 | 352270 | 356630 | 236533 |
| 1.0.4（2006，`nextjson` 0.1.5） | 233903 | 263664 | 264006 | 266480 | 238655 |
| 1.0.4（2006，`nextjson` 0.1.6，1×） | 235582 | 269098 | 269137 | 272985 | 242390 |
| 1.0.4（2006，`nextjson` 0.1.6，1.5×） | 230079 | 267372 | 268166 | 266207 | 237201 |

两份 2006 包的 SHA-256 前 16 位分别为 `ae51315e30c1089a`（0.1.5）和 `eaf9722cdf53bc39`（0.1.6）。与 2004 相比，0.1.6 包在 1× 下两次切集后的 PSS 分别低 81.2 和 81.7 MiB，退出后高 5.7 MiB。不同轮次的续播位置、首页与首集采样时刻有差异。另一次冷启动中，0.1.6 包的首页 PSS 在第 7、15、30 秒分别为 227373、197546、196667 KiB，`.apk mmap` 从 71413 降至 38045 KiB。首页比较需固定冷启动后的等待时间。

用 `adb -s SERIAL shell dumpsys SurfaceFlinger --latency LAYER` 读取播放器 SurfaceView 的实际呈现时间。0.1.6 包在 1× 下的三段播放样本中，帧间隔中位数均约为 33.2 ms，超过 50.5 ms 的间隔依次为 0/61、0/62、1/61。短时样本只覆盖该机型和片源。[播放集成测试](../integration_test/playback_test.dart) · [布局与手势测试](../test/playback_presentation_test.dart)

## 原生 CENC

在剧单分集及相应加密清晰度记录中配置媒体 HTTPS `url`、字节数 `bytes`、密文 `sha256` 和片方 HTTPS `clearKeyUrl`。Rust 从 `tenc` 读取并去重 KID，向端点提交 `type` 为 `temporary` 的 JSON POST。授权端点需返回 `keys` 数组，元素为 `kty` 等于 `oct` 的 JWK，`kid` 和 `k` 使用无填充 base64url。[剧单验证](../rust/src/api/library.rs) · [授权实现](../rust/src/cenc/license.rs)

原生代理支持非分片 MP4、`cenc` AES-CTR、`stbl` 内联 `senc`、8 或 16 字节 IV，以及整样本和子样本加密。代理根据 `frma` 恢复编码标识，并以等长 `free` 盒替换保护信息和相应辅助表，保留字节偏移。[MP4 与字节范围实现](../rust/src/cenc/)

### 红果 App 按需播放

当剧单仅含红果页面或预览时，原生客户端按需补全分集并请求播放信息。访客安装资料保存在本机。加密媒体的内容密钥只保留在 Rust 内存中，本地 CENC 代理按字节范围提供媒体，播放器使用 `127.0.0.1` 地址。[匿名设备与接口](../rust/src/hongguo/) · [Flutter 播放桥接](../lib/hongguo_playback.dart)

清晰度面板按视频短边标记档位，同时显示宽高。仅列出本集返回的可用规格，单档片源只显示当前尺寸。手动切换必须精确匹配，新片源准备失败时继续使用原片源。后续分集缺档时选下一个较低档，若全部更高则选最低档。退出播放器后清除本次偏好。[片源筛选](../rust/src/hongguo/playback.rs) · [清晰度面板](../lib/video_quality.dart)

在 PLK110 上播放《宝鼎少年传》第 1 集时，`adb shell dumpsys media.resource_manager` 显示 1920×1080、1280×720、960×540、854×480 和 640×360 五档均使用 `c2.qti.hevc.decoder`。使用 `nextjson` 0.1.6 的 2006 包逐档切换时保持暂停在 1:51。第 2 集沿用 360P，退出 7 秒后该进程已无活动解码器。重启后再打开第 2 集，清晰度恢复为 1080P，倍速保留为 1.5×。

Windows 在线回归使用《搭讪之王》第 1 集（`7706112726304558105`）和第 2 集，检查暂停切档、播放中切档、准备失败、原会话撤销及下一集沿用选择。运行时需要在线片源提供相应档位。

```powershell
flutter test -d windows --dart-define=SABLEEN_VERIFY_LIVE_QUALITY=true '--name=Live Hongguo quality' integration_test/playback_test.dart
```

原生端将分集列表缓存 12 小时，最多保留 12 部作品。播放进度、收藏和最近搜索记录保存在本机。Web 版使用剧单中的公开预览和已核验片源，清晰度取决于每集提供的媒体文件。

```powershell
$fixture = (Resolve-Path rust/tests/data/cenc-av.mp4).Path
flutter test "--dart-define=SABLEEN_CENC_TEST_FILE=$fixture" --name="Native theater" integration_test/playback_test.dart -d windows

$env:SABLEEN_HONGGUO_LIVE_EPISODE = "7706514645208534041"
cargo test --manifest-path rust/Cargo.toml hongguo:: -- --ignored --nocapture
```

在线测试使用临时访客安装资料。`live_anonymous_playback_decodes` 输出可用档位和选中的短边像素数，并调用 FFmpeg 解码本地代理输出的前 3 秒音视频。默认从 `PATH` 查找 `ffmpeg`，也可用 `SABLEEN_FFMPEG` 指定可执行文件路径。

## Web 部署

Web 发行目录包含 Flutter 前端、Rust Wasm 和离线应用外壳。Flutter 构建完成后运行 `sableen-ci stage-web build/web`，生成 Service Worker 和资源摘要。部署时使用 HTTPS、HTTP 字节范围请求和 `application/wasm`，并配置 `Cross-Origin-Opener-Policy: same-origin` 与 `Cross-Origin-Embedder-Policy: credentialless`。[Web 构建工作流](../.github/workflows/stable.yml) · [离线资源打包](../tool/ci-rs/src/web.rs)

Service Worker 对播放请求使用 `credentials: omit` 和 `cache: no-store`。跨域正片和 HLS 分段需要支持匿名 CORS，跨域下载还需要公开 `Content-Range` 响应头。红果公开的 360P 预览允许视频元素直接嵌入，浏览器会限制脚本读取响应内容，也可能一次读取完整片段。[媒体请求策略](../web/sableen-stream.js)

在 `tool/ci` 运行 `npm ci` 安装 Chrome 测试依赖。随后在项目根目录运行以下命令，验证两个频道的公开预览解码、单档清晰度、跨作品倍速和浏览器支持时的画中画。

```sh
SABLEEN_VERIFY_PLAYBACK=false SABLEEN_VERIFY_PREVIEWS=true node tool/ci/web.cjs build/web
```

未启用片方正片审计时，Web 工作流在解压后的发行包副本中生成横竖屏样片，重新计算离线资源摘要。Chrome 验证自动接播、双向滑动、选集、暂停切档、续播、下载文件的 SHA-256 和断网重开后的实际解码尺寸。临时副本在测试结束后清理。要在本地复测，将 `sableen-ci` 和支持 `libx264`、AAC 的 FFmpeg 加入 `PATH`。片方正片验收仍需已核验的片方清单。[样片生成](../tool/ci/web-playback.cjs) · [浏览器回归](../tool/ci/web.cjs)

```sh
node tool/ci/web-playback.cjs build/web
```

本地服务提供静态资源、实时榜单、搜索和演职员接口。默认监听 `127.0.0.1:8080`，可用 `SABLEEN_LISTEN` 覆盖。生产部署可在应用的同一 HTTPS 站点转发 `/api/discovery`、`/api/search` 和 `/api/series/{id}/cast`。Web 搜索依赖官网索引，接口不可用时保留本机匹配项。可选的 `SABLEEN_MEDIA_DIR` 指向获准分发的媒体目录，服务通过 `/authorized-media/` 提供只读 MP4 与 Range 请求。[Web 服务](../rust/src/bin/web.rs)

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
