<p align="center"><img src="assets/brand/sableen.png" alt="Sableen" width="76"></p>
<h1 align="center">Sableen 红果剧场</h1>
<p align="center"><a href="README_EN.md">English</a> · <a href="https://github.com/blueokanna/Sableen/actions/workflows/stable.yml">GitHub Actions</a> · <a href="https://github.com/blueokanna/Sableen/releases">GitHub Releases</a></p>

Sableen 是一个独立维护的跨平台短剧与漫剧客户端。Flutter 负责界面与播放交互，Rust 负责实时热榜、推荐排序、剧单解析、媒体记录验证和历史编码。Sableen 支持游客播放，设备内保存观看记录与偏好。

剧场默认打开「猜你喜欢」。启动时向红果公开短剧和漫剧热榜取数，各读取最多五页。没有观看历史时，Rust 按热榜位置加权随机推荐。有历史时，推荐优先匹配近期观看时长较多的题材。搜索和收藏可以浏览已收录的作品，不受推荐顺序限制。榜单暂时不可达时，剧场使用上次成功加载的榜单和内置剧单。

**当前片库**收录 20 部短剧（1,596 集）和 20 部漫剧（6,804 集）的分集目录。40 部作品的前 3 集均有红果官网观看入口。原生内置播放器另可播放《少夫人来自东北3》第 1–12 集和《十八岁太奶奶驾到，重整家族荣耀第五部》FlickReels 版第 1–19 集。其余 38 部中，37 部收录了 10 秒首集片段。[短剧剧单](assets/catalogs/hongguo.json) · [漫剧剧单](assets/catalogs/comic.json) · [红果官网分集](assets/publishers/hongguo-guests.json) · [FlickReels 分集记录](assets/publishers/flickreels.json)

《十八岁太奶奶驾到，重整家族荣耀第五部》的红果版列有 102 集，FlickReels 版列有 103 集。选集面板可以切换版本，观看进度按各版的集序保存。

<p align="center"><img src="docs/theater.webp" alt="手机与桌面宽度下的剧场界面" width="900"></p>

## 播放与离线存储

在选集里点「官网观看」或分集右侧的外部链接图标，浏览器会打开对应的红果官网分集。Sableen 按官网标注的剧目和集序核对链接。官网决定开放集数和播放条件，并管理在官网产生的观看进度。

实时榜单会带入官网明确标为开放且提供了分集标识的链接。内置剧单根据对应剧目的已知分集标识与官网链接核对新入口。应用内全季播放需要发行方提供覆盖该季所有分集的授权片源。

原生客户端可以在 Sableen 的 9:16 播放器里直接观看《少夫人来自东北3》第 1 至 12 集的 FlickReels 公开 HLS 正片，支持拖动、换集、续播和校验后离线观看。发行方第 13 至 96 集的游客入口提示需使用其 App。Sableen 将缺少本地片源和官网入口的分集标为「暂无正片」。[发行方第 1 集](https://www.flickreels.net/playlist/the-lady-from-the-northeast-season-3/16829/episode-1) · [第 96 集](https://www.flickreels.net/playlist/the-lady-from-the-northeast-season-3/16829/episode-96)

在标有「播放片段」的分集上点行内标题可在 Sableen 播放片段。片段播完后停在片尾。选集面板显示 Sableen 保存的续播时间或「已看完」。

剧场支持按剧名和题材搜索，可同时筛选剧种和本机收藏。搜索框可复用、删除或清空最近 10 条查询。选集面板可以选择和复制剧名。「剧目简介」显示红果公开的简介及演职员信息，点演员可打开官网作品页。海报和播放器都可收藏作品。播放时，上滑切换至下一集，下滑切换至上一集。键盘上，↑ 或 Page Up 切换至上一集，↓ 或 Page Down 切换至下一集，空格或 K 播放或暂停，←、→ 快退或快进 10 秒。F 或双击画面切换全屏，J 打开或关闭选集。

播放器根据实际视频尺寸适配画面，并可在「画面和弹幕」中切换铺满模式。当前集的弹幕可以粘贴为 JSON，例如 `[{"time_ms":1500,"text":"内容"}]`。Rust 校验文本与毫秒时间戳，播放器支持调节行数、滚动速度和不透明度。原生播放器临近换集时会预取并校验下一集的发行方公开 HLS 清单。

播完后按发布集序连播。剧单中属于同一系列的作品按已核对的季号排序，可在桌面选集侧栏或手机选集面板切季。两季相邻且末集、首集完整时，可以直接跨季播放。遇到缺集或缺季时停止。系列最后一季播完后，可继续播放当前会话中尚未看过的正片推荐。没有观看记录时，推荐列表随机排列。后续推荐以有效观看时长、题材和近期观看权重为依据。

分集支持倍速与清晰度选择。历史按作品和分集 ID 保存，最多保留 512 条，重新打开时优先恢复本机进度。缺少正片的分集显示「暂无正片」。红果账号授权和跨设备历史同步需要平台提供可用接口与授权。[红果隐私政策](https://reading.snssdk.com/wap-hongguo/dr-privacy-v3.html) · [穿山甲内容 SDK 说明](https://www.csjplatform.com/supportcenter/28549)

Sableen 界面和内置播放器没有广告位。右上角的「红果官网登录」打开红果官网，官网分集使用同一浏览器的红果登录状态。官网上的登录提示、广告和可观看的剧集由红果决定。

应用采用 `material_ui 1.12.0`。主题启用 Material 3，并使用库提供的 Expressive 图标按钮与抬升按钮，以及新版滑块和进度指示器。原生播放器优先使用平台可用的硬件解码能力。Web 端由浏览器选择解码路径，实际能力取决于设备、驱动和编码格式。

原生下载队列使用系统代理，最多同时下载两集。新的下载任务对至少 1 MiB 的文件使用八路 HTTP Range；旧版的两段下载可从原位置续传。服务器忽略 Range 时自动改为下载整个文件。任务支持暂停和镜像重试，文件通过字节数与 SHA-256 校验后才标记为已保存。Web 端使用当前站点的 Cache Storage，清除站点数据会移除离线副本。

### 原生 CENC 播放

在 `assets/catalogs` 的分集记录中填写密文 MP4 的 HTTPS 地址 `url`、字节数 `bytes`、SHA-256 `sha256` 和片方的 HTTPS Clear Key 地址 `clearKeyUrl`。有多种清晰度时，在每个加密 `encodings` 条目上填写对应的 `clearKeyUrl`。Rust 从 MP4 的 `tenc` 读取音视频轨的 KID，向片方提交 `type` 为 `temporary` 的 JSON POST。响应的 `keys` 数组使用 `oct` 类型的 JWK，`kid` 与 `k` 均为无填充的 base64url。片方接口需能接受此请求。

从选集在线播放时，Rust 经系统代理读取 HTTPS Range，在内存中处理密钥、密文和解密后的数据。原生播放器直接打开会话专用的回环 URL，关闭媒体磁盘缓存。切集或退出后，旧 URL 失效。从下载页打开已校验的加密副本仍需联网取得临时密钥。观看进度、偏好和用户发起的下载沿用各自的存储机制。

支持非分片 MP4、`cenc` AES-CTR、`stbl` 内联 `senc`、8 或 16 字节 IV、整样本和子样本加密。代理根据 `frma` 恢复编码格式，将 `sinf` 和样本加密表替换为等长 `free`，保持原有字节偏移。当前内置剧单尚未配置片方 Clear Key 接口。

Web 在线播放普通媒体需要当前页面受 Sableen 的 Service Worker 控制。它使用匿名 CORS 和 `no-store` 请求媒体并保留 Range。浏览器禁用 Service Worker 时，播放器会在发起媒体请求前提示。已下载的 Web 媒体通过本地 Blob 播放。

在 Windows PowerShell 中，以下命令用仓库的合成样片检验原生出画、切集和回环地址撤销。Windows 测试直接在内存中提供测试密钥。Rust 测试另行检查临时授权请求、Range 和 FFmpeg 解码后的音视频摘要，最后一项需要 `ffmpeg` 在 `PATH` 上。

```powershell
$fixture = (Resolve-Path rust/tests/data/cenc-av.mp4).Path
flutter test --no-pub "--dart-define=SABLEEN_CENC_TEST_FILE=$fixture" --name="Native theater decodes CENC" integration_test/playback_test.dart -d windows
cargo test --locked --manifest-path rust/Cargo.toml --features web-server -- --include-ignored
```

## 构建与验证

发行版本为 `1.0.3`，Flutter 应用、Rust 核心、Flutter FFI 插件及 Apple Pod 的版本由 CI 核对。Flutter 构建号以 `pubspec.yaml` 为准。CI 固定 Flutter `3.47.9`（Dart `3.13.7`）、Rust `1.99.1` 和 flutter_rust_bridge `2.13.0`。在仓库根目录执行以下质量检查。发布工具需要 Python 3.11 或更高版本。

Rust 使用 NextJSON 处理 JSON，使用 RustBinary 保存本机观看历史。Courierust 提供 Rust HTTP 客户端和 Web 服务。原生播放器通过 Rust 获取和校验发行方公开 HLS 清单，系统代理由客户端解析。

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

Windows、Linux、macOS、iOS、Android 和 Web 的编译命令、系统依赖与播放测试见工作流。Web ZIP 包含 Rust Wasm、Flutter 前端和离线应用资源。浏览器按需从片源 CDN 读取正片，离线下载通过 SHA-256 核验后保存。部署时使用支持 HTTP 字节范围请求的 HTTPS 静态服务器，以 `application/wasm` 提供 Wasm，并配置 `Cross-Origin-Opener-Policy: same-origin` 与 `Cross-Origin-Embedder-Policy: credentialless`。[构建工作流](.github/workflows/stable.yml) · [Web 资源打包](tool/stage_web.py)

### Web 实时热榜

用下面的命令启动 Rust 服务，将 `build/web` 换成已构建或已解压的 Web 发行目录。浏览器打开 `http://127.0.0.1:8080`。Rust 服务提供 Flutter 静态资源、榜单和演职员接口，并设置 Wasm 所需的响应头。线上部署可以在同一 HTTPS 站点将 `/api/discovery` 和 `/api/series/{id}/cast` 转发给 Rust 服务。纯静态部署使用缓存与内置剧单。用 `SABLEEN_LISTEN` 可配置服务监听地址。

```sh
cargo run --release --locked --manifest-path rust/Cargo.toml --features web-server --bin sableen-web -- build/web
```

将 `SABLEEN_MEDIA_DIR` 指向有权分发的已准备媒体目录时，Rust 服务会通过 `/authorized-media/` 提供只读访问。明文 MP4 支持 HTTP Range 请求和拖动。用于 Sableen 分集播放的 HTTPS 地址、时长及 SHA-256 仍通过发行方清单导入。[片源交付说明](#向内容方取得片源)

## 片源验收

准备 `curl`、FFmpeg 与 ffprobe 后，运行以下命令。检查器逐部核对发布页的分集数量、ID 和顺序，并校验媒体摘要、视频轨时长、分辨率和片尾解码结果。稳定版要求每部作品的所有分集均有完整正片，每集至少有一个达到 1920 × 1080 或 1080 × 1920 的版本，且覆盖已发布的可切换分辨率。

```sh
python tool/ci/check_streams.py --require-episodes --report source-measurements.json
```

运行 `python tool/ci/check_flickreels.py` 可重新获取游客清单，逐集下载并解码全部音视频，核对时长、1080 × 1920 分辨率、字节数和 SHA-256。PLK110 和 Windows 已实测第 1 集接播第 2 集。PLK110 从历史页恢复了第 2 集的画面，也从下载列表播放了第 12 集。

用 `--report publisher-measurements.json` 保存逐集复核结果。每集完成后都会写入报告，可用 `--series SERIES_ID --episode NUMBER` 补验指定集。`--check-catalog` 在离线状态下验证内置集序、媒体地址和摘要，CI 构建前会运行此检查。

```sh
flutter test --no-pub --dart-define=SABLEEN_VERIFY_PLAYBACK=false --dart-define=SABLEEN_VERIFY_PUBLISHER_STREAM=true --name="Guest plays past ten seconds" integration_test/playback_test.dart -d DEVICE
```

拿到单部剧的授权正片清单后，可用 `python tool/refresh_catalogs.py --series SERIES_ID` 单独更新该剧，再用 `python tool/ci/check_streams.py --require-episodes --series SERIES_ID --report season-measurements.json` 验收。两个命令使用同一个 `SABLEEN_PUBLISHER_FEED`。单部验收所需的内置分集 ID 可通过 `python tool/publisher_feed.py inventory --series SERIES_ID inventory.json` 导出。

在本地运行 `python tool/ci/audit_public.py --report guest-public.json`，可逐部检查官网详情页列出的游客播放页。报告记录公开视频的标注时长、实测时长、从头到尾解码的帧数，以及首、中、尾三次 HTTP 206 与完整下载内容的对照结果。`full_episodes_observed` 统计核对通过的完整分集，`errors` 记录本次探测失败数。正式片源验收另会核对剧单覆盖率，以及同一季各集的文件摘要。

加上 `--refresh-matching-previews` 可更新内容一致的片段地址。工具核对原播放页、集序、标注时长、字节数与 SHA-256。要在 Windows 或 Android 设备上测试这些片段，可从报告选取 `matched_preview_ids` 对应文件的 SHA-256，运行下列命令，将 `DEVICE` 换成 `flutter devices` 列出的设备 ID。测试从应用资源读取该片段，验证实际播放、拖动、片尾、历史恢复和下载校验。

```sh
flutter test --no-pub --dart-define=SABLEEN_VERIFY_PLAYBACK=false --dart-define=SABLEEN_PUBLIC_PROBE_SHA256=SHA256 integration_test/playback_test.dart -d DEVICE
```

本地 Android 复测使用 Windows 上的 Android Emulator 37.3.10、API 35 x86_64 和 `-gpu host`。测试从首页进入选集，暂停拖动后退出，再从历史页续播，并检查 Android 原生视频输出是否就绪。

`--probe-url` 接受红果官网首页、榜单、详情页和播放器的 HTTPS 地址。详情页报告标注集数、集序及公开分集标识。播放器报告公开文件的实测时长、尺寸和 SHA-256。页面可访问但未列出公开媒体时，报告会保留已核对的集号，`files` 为空。

`python tool/refresh_catalogs.py --season-metadata` 更新现有作品的系列关系和季序。原剧未标季号时，只有在第二季同属一个官网系列、名称与原剧一致且上线时间更晚的情况下，才把原剧排在第一季。该命令只更新系列和季号字段。

更新剧单后，运行 `python tool/refresh_catalogs.py --guest-pages` 从官网详情页刷新公开的分集入口。构建验收会检查这些入口是否归属于剧单中的对应作品和分集。

```sh
python tool/ci/check_streams.py --probe-url https://hongguoduanju.com/
python tool/ci/check_streams.py --probe-url https://hongguoduanju.com/rank/hot-real-drama
python tool/ci/check_streams.py --probe-season 'https://hongguoduanju.com/detail?series_id=7706512650816982040'
python tool/ci/check_streams.py --probe-public https://hongguoduanju.com/player/7706512650816982040
```

内容方可通过 `SABLEEN_PUBLISHER_FEED` 指定公开 HTTPS 清单。顶层包含 `version`（整数 `1`）和 `episodes` 数组。每条记录包含字符串 `seriesId`、`episodeId`、从 1 开始的整数 `episodeNumber`、正片时长 `durationMs`，以及由 HTTPS `url` 和 SHA-256 `sha256` 构成的 `files` 数组。发布页省略或隐藏分集标识时，验收要求授权清单覆盖发布方标注的全季集数，并吻合仍可识别的分集 ID。使用 `python tool/refresh_catalogs.py` 更新剧单后，核对并提交生成的资源。Actions 使用同名仓库变量复核已提交的内容。[清单解析](tool/publisher_feed.py) · [剧单更新](tool/refresh_catalogs.py)

### 向内容方取得片源

向权利人或获授权的内容供应商索取全季交付清单。清单应包含 GitHub 托管 runner 可直接读取的稳定 HTTPS MP4 地址、每个文件的 SHA-256、正片时长和分集顺序。每集至少提供一档 Full HD，优先交付 H.264。供 Web 直接使用的文件须支持 HTTP `206`、`Access-Control-Allow-Origin: *`，并通过 `Access-Control-Expose-Headers` 公开 `Content-Range`。确认授权覆盖六端播放及离线保存。

`hongguoTV` 依赖运行时第三方服务，ShortDrama Player 的内置后端使用官网开放集。穿山甲内容 SDK 的公开接入文档覆盖 Android 和 iOS，并要求应用资质审核。需要跨平台文件交付时，向内容方确认授权和交付方式。[hongguoTV](https://github.com/N3urda/hongguoTV) · [ShortDrama Player](https://github.com/zuomeizuoyang/shortdrama-player) · [内容 SDK 接入说明](https://www.csjplatform.com/supportcenter/28549)

以下命令导出当前剧单的作品和分集 ID。供片方可按 `episodeIds` 数组的顺序确定每集序号。作品增更时，在末尾连续添加新的分集记录，并保留原有 ID 和集序。取得清单后，在同一终端配置 `SABLEEN_PUBLISHER_FEED`。导入前会核对官网最新标注的总集数、能识别的分集 ID，以及公开播放器可核对的集号和时长。授权清单的 ID 继续用于应用内选集和续播。

```sh
python tool/publisher_feed.py inventory publisher-inventory.json
python tool/publisher_feed.py check
python tool/refresh_catalogs.py
python tool/ci/check_streams.py --require-episodes --report source-measurements.json
```

具有兼容解码器的 FFmpeg 可在准备片库时将 SDR ByteVC2 等编码转换为 H.264。转换工具核对帧数、尺寸和轨道时间，并可通过 `--benchmark` 输出所用素材的耗时、SSIM 与文件摘要。[转码工具](tool/transcode_bytevc2.py)

## 稳定版发布

拉取请求运行验证。`main` 的推送或手动运行在质量检查、六端构建与测试、片源验收及四个发行包的摘要核对全部成功后，才进入 `publish`。工作流生成构建来源证明，在草稿 Release 中核对 GitHub 返回的附件摘要，并在公开前再次检查 `main` 的提交。[发布工作流](.github/workflows/stable.yml) · [草稿与附件校验](tool/ci/release.py)

片源验收先检查剧单的正片覆盖率，再按每批最多 200 集并行验证。所有批次核对同一份授权清单的 SHA-256。失败发生在预检时查看 `source-plan`，分集验收结果见 `source-measurements-*`。平台编译、安装和剧单界面检查仍会执行。真实播放测试、发行签名和附件上传须通过片源验收。

| 平台 | 发行物 | 验证方式 |
| --- | --- | --- |
| Android | 通用 APK | 验证签名、证书指纹及模拟器播放 |
| Windows x64 | 安装程序 | 安装后检查资源并启动窗口 |
| Ubuntu 24.04 x64 | DEB | 安装后检查资源并启动窗口 |
| Web | ZIP | 在 Chrome 中测试解压后的发行包 |
| macOS、iOS | CI 构建 | macOS 应用与 iOS 模拟器播放测试，iOS 真机目标执行无签名构建 |

Android 发布签名读取仓库密钥 `ANDROID_RELEASE_KEYSTORE`（Base64 密钥库，别名 `sableen`）、`ANDROID_RELEASE_PASSWORD`（密钥库及私钥的共同口令）和仓库变量 `ANDROID_RELEASE_CERT_SHA256`（小写十六进制指纹）。发行附件附带 `SHA256SUMS`。可用 `gh attestation verify <file> --repo blueokanna/Sableen` 核验构建来源。

## 免责声明

Sableen 由个人独立开发及维护，用于学习研究和技术交流。项目与红果短剧及其运营主体无隶属、合作、代言或官方授权关系。第三方名称和商标仅用于识别相关服务，其权利归相应权利人所有。

- **第三方内容与服务**。第三方平台负责其服务、接口和内容的运营。视频、封面、文字及其他素材的权利归权利人所有。仓库许可证仅适用于相应的项目代码，第三方内容及服务的使用须取得相应授权。[项目许可证](LICENSE)
- **使用边界**。使用者应遵守适用法律、平台服务条款及权利人的授权范围。禁止规避付费、访问控制或其他保护措施，禁止未经授权下载、复制、传播内容或用于商业经营。学习研究用途仍受上述约束。
- **可用性与账号风险**。第三方可变更、限制或停止服务。剧单、播放、下载及第三方账号服务的可用性取决于平台与授权范围。通过非官方客户端使用第三方服务可能遇到访问受限或数据差异。
- **责任范围**。本项目按现状提供。在适用法律允许的范围内，维护者不对项目使用产生的损失承担责任。本声明保留法律规定不得排除或限制的权利与责任。
- **权利反馈**。权利人可通过 Issues 提交相关作品、涉及位置和权属依据。维护者核实后将依情况更正、移除内容或停用功能。请勿在公开 Issue 中提交账号凭据或其他敏感信息。[问题反馈](https://github.com/blueokanna/Sableen/issues)
