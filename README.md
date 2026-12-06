<p align="center"><img src="assets/brand/sableen.png" alt="Sableen" width="76"></p>
<h1 align="center">Sableen 红果剧场</h1>
<p align="center"><a href="README_EN.md">English</a> · <a href="https://github.com/blueokanna/Sableen/actions/workflows/stable.yml">GitHub Actions</a> · <a href="https://github.com/blueokanna/Sableen/releases">GitHub Releases</a></p>

Sableen 使用 Flutter 构建短剧与漫剧播放器，使用 Rust 解析剧单、校验媒体记录并管理观看历史。应用支持按作品或题材检索、按集续播和离线下载，历史与偏好保存在设备上。

**当前片库**来自仓库内的两份剧单。20 部短剧列有 1,596 集，20 部漫剧列有 6,804 集。40 条媒体记录均为首集片段，按记录时长与发布方标注时长核对，符合正片条件的记录为 **0 条**。当前快照无法通过稳定版片源验收。[短剧剧单](assets/catalogs/hongguo.json) · [漫剧剧单](assets/catalogs/comic.json)

<p align="center"><img src="docs/theater.webp" alt="手机与桌面宽度下的剧场界面" width="900"></p>

## 播放与离线存储

剧场按发布顺序展示分集。缺少正片的分集显示「暂无正片」。有正片时可切换倍速与已收录的清晰度，自动连播在缺集处停止。历史按作品和分集 ID 保存，最多保留 512 条。

原生下载队列使用系统代理，最多并发下载两集，每集最多发出两条 Range 请求。任务可暂停、续传，并可在片源失败后尝试登记的镜像。文件通过字节数与 SHA-256 校验后才标记为已保存。Web 端使用当前站点的 Cache Storage，清除站点数据会移除离线副本。

## 构建与验证

应用版本为 `1.0.2+3`，Rust 核心为 `1.0.2`。CI 固定 Flutter `3.47.9`（Dart `3.13.7`）、Rust `1.99.1` 和 flutter_rust_bridge `2.13.0`。在仓库根目录执行以下质量检查。发布工具测试需要 Python 3.12 或更高版本。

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

Windows、Linux、macOS、iOS、Android 和 Web 的编译命令、系统依赖与播放测试见工作流。Web 发行包包含 Rust Wasm、Flutter 前端和同源媒体。部署时使用支持 HTTP 字节范围请求的 HTTPS 静态服务器，以 `application/wasm` 提供 Wasm，并配置 `Cross-Origin-Opener-Policy: same-origin` 与 `Cross-Origin-Embedder-Policy: credentialless`。[构建工作流](.github/workflows/stable.yml) · [Web 资源打包](tool/stage_web_media.py)

## 片源验收

准备 `curl`、FFmpeg 与 ffprobe 后，运行以下命令。检查器逐部核对发布页的分集数量、ID 和顺序，并校验媒体摘要、视频轨时长、分辨率和片尾解码结果。稳定版要求每部作品的所有分集均有完整正片，每集至少有一个达到 1920 × 1080 或 1080 × 1920 的版本，且覆盖已发布的可切换分辨率。

```sh
python tool/ci/check_streams.py --require-episodes --report source-measurements.json
```

内容方可通过 `SABLEEN_PUBLISHER_FEED` 指定公开 HTTPS 清单。顶层包含 `version`（整数 `1`）和 `episodes` 数组。每条记录包含字符串 `seriesId`、`episodeId`、从 1 开始的整数 `episodeNumber`、正片时长 `durationMs`，以及由 HTTPS `url` 和 SHA-256 `sha256` 构成的 `files` 数组。使用 `python tool/refresh_catalogs.py` 更新剧单后，核对并提交生成的资源。Actions 使用同名仓库变量复核已提交的内容。发布页未给出完整分集身份时，核验会中止。[清单解析](tool/publisher_feed.py) · [剧单更新](tool/refresh_catalogs.py)

具有兼容解码器的 FFmpeg 可在准备片库时将 SDR ByteVC2 等编码转换为 H.264。转换工具核对帧数、尺寸和轨道时间，并可通过 `--benchmark` 输出所用素材的耗时、SSIM 与文件摘要。[转码工具](tool/transcode_bytevc2.py)

## 稳定版发布

拉取请求运行验证。`main` 的推送或手动运行在质量检查、六端构建与测试、片源验收及四个发行包的摘要核对全部成功后，才进入 `publish`。工作流生成构建来源证明，在草稿 Release 中核对 GitHub 返回的附件摘要，并在公开前再次检查 `main` 的提交。[发布工作流](.github/workflows/stable.yml) · [草稿与附件校验](tool/ci/release.py)

| 平台 | 发行物 | 验证方式 |
| --- | --- | --- |
| Android | 通用 APK | 验证签名、证书指纹及模拟器播放 |
| Windows x64 | 安装程序 | 安装后检查资源并启动窗口 |
| Ubuntu 24.04 x64 | DEB | 安装后检查资源并启动窗口 |
| Web | ZIP | 在 Chrome 中测试解压后的发行包 |
| macOS、iOS | CI 构建 | macOS 应用与 iOS 模拟器播放测试，iOS 真机目标执行无签名构建 |

Android 发布签名读取仓库密钥 `ANDROID_RELEASE_KEYSTORE`（Base64 密钥库，别名 `sableen`）、`ANDROID_RELEASE_PASSWORD`（密钥库及私钥的共同口令）和仓库变量 `ANDROID_RELEASE_CERT_SHA256`（小写十六进制指纹）。发行附件附带 `SHA256SUMS`。可用 `gh attestation verify <file> --repo blueokanna/Sableen` 核验构建来源。
