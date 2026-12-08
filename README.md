<p align="center"><img src="assets/brand/sableen.png" alt="Sableen" width="76"></p>
<h1 align="center">Sableen 红果剧场</h1>
<p align="center"><a href="README_EN.md">English</a> · <a href="https://github.com/blueokanna/Sableen/releases">发行版本</a> · <a href=".github/workflows/stable.yml">构建与发布工作流</a></p>

Sableen 是独立维护的跨平台短剧与漫剧客户端。Flutter 提供剧场、选集和播放界面。Rust 处理公开榜单、推荐排序、剧单校验、媒体核验和观看历史编码。应用支持游客使用，观看进度、收藏、最近搜索和界面偏好保存在本机。

<p align="center"><img src="docs/screenshots/windows-theater.webp" alt="Windows 剧场首页，显示分类筛选、搜索和双列作品卡片" width="960"></p>

## 界面预览

以下截图采集自本地编译的 Windows 与 Android 应用。

| Android 剧场 | 漫剧筛选 | 分集选择 |
| :---: | :---: | :---: |
| <img src="docs/screenshots/android-theater.webp" alt="Android 剧场、搜索与分类筛选" width="256"> | <img src="docs/screenshots/android-animation.webp" alt="Android 剧场筛选后的漫剧列表" width="256"> | <img src="docs/screenshots/android-episodes.webp" alt="Android 选集面板，显示分集范围及当前分集" width="256"> |

| 片段与官网入口 | 剧目详情 | 界面设置 |
| :---: | :---: | :---: |
| <img src="docs/screenshots/android-preview-picker.webp" alt="选集面板标识可播放片段、官网入口和暂无正片的分集" width="256"> | <img src="docs/screenshots/android-details.webp" alt="Android 剧目详情面板" width="256"> | <img src="docs/screenshots/android-settings.webp" alt="Android 布局、语言、主题和导航栏设置" width="256"> |

| Windows 竖屏播放 | 离线下载面板 |
| :---: | :---: |
| <img src="docs/screenshots/windows-playback.webp" alt="Windows 在全屏播放器中显示竖屏视频、时间轴和当前分辨率" width="480"> | <img src="docs/screenshots/windows-downloads.webp" alt="Windows 播放器中的离线下载面板" width="480"> |

## 功能与片库

| 功能 | 行为 |
| --- | --- |
| 剧场与搜索 | 浏览公开短剧和漫剧榜单。支持按作品名、题材、剧种和收藏筛选。推荐排序综合热榜位置、有效观看时长、题材和近期观看记录。榜单请求失败时使用缓存和内置剧单。 |
| 选集与续播 | 按发布顺序排列分集，显示分集范围、观看进度和官网入口。支持切换已核对的季度及发行版本。连续正片可自动接播，遇到缺集或缺季时停止。 |
| 播放控制 | 支持进度拖动、倍速、可用清晰度、画面适配、全屏及设备支持的小窗播放。弹幕支持导入当前分集的时间戳文本，并调整行数、速度和透明度。 |
| 本机记录 | 保留最多 512 条分集观看记录和最近 10 条搜索。观看进度按作品、版本和分集保存。 |
| 离线下载 | 从下载面板显式发起。原生客户端支持暂停、续传、镜像重试及八路 HTTP Range 下载。文件通过字节数和 SHA-256 校验后可从下载页打开。 |

内置剧单收录 20 部短剧、1,596 个分集条目，以及 20 部漫剧、6,804 个分集条目。40 部作品均收录前三集的红果官网入口。除下表列出的两部作品外，其余 38 部中有 37 部收录首集片段。分集条目记录发布顺序与可用入口，官网决定实际开放范围及播放条件。[短剧剧单](assets/catalogs/hongguo.json) · [漫剧剧单](assets/catalogs/comic.json) · [官网分集索引](assets/publishers/hongguo-guests.json)

原生播放器收录以下 FlickReels 公开 HLS 正片。可用性取决于发行方，预告或片段会在选集面板中标明。[发行方片源记录](assets/publishers/flickreels.json)

| 作品 | 版本 | 内置正片范围 |
| --- | --- | --- |
| 少夫人来自东北3 | FlickReels | 第 1–12 集 |
| 十八岁太奶奶驾到，重整家族荣耀第五部 | FlickReels，发行方共列 103 集 | 第 1–19 集 |

### 播放快捷键

| 操作 | 输入 |
| --- | --- |
| 上一集、下一集 | `↑`、`↓`，或 `Page Up`、`Page Down`。触屏上下滑动，向上进入下一集。 |
| 播放、暂停 | `Space` 或 `K` |
| 快退、快进 10 秒 | `←`、`→` |
| 切换全屏 | `F` 或双击画面 |
| 打开、关闭选集 | `J` |

## 安装

从发行页获取适用的平台安装包。正式发行附件包含 SHA-256 校验文件，Android APK 使用发布证书签名。[发行版本](https://github.com/blueokanna/Sableen/releases)

| 平台 | 发行物 | 本地构建或验证目标 |
| --- | --- | --- |
| Windows x64 | Inno Setup 安装程序 | 安装、资源核验和应用启动 |
| Android 7.0 及以上 | 通用 APK | ARM64、ARMv7、x86-64，支持 ADB 安装 |
| Ubuntu 24.04 x64 | DEB | 安装、资源核验和应用启动 |
| Web | ZIP | Flutter 前端、Rust Wasm 和离线应用外壳 |
| macOS、iOS | CI 构建 | macOS 应用、iOS 模拟器测试和 iOS 无签名构建 |

本地构建使用 Flutter `3.47.9`、Dart `3.13.7` 和 Rust `1.99.1`。Windows 需要 Visual Studio C++ 桌面开发工具、x64 Visual C++ 运行库及 Inno Setup 6。Android 需要 JDK 17、项目指定的 Android SDK 和 NDK，以及用于部署的 Platform Tools。[本地构建](docs/development.md#本地构建) · [依赖配置](.github/actions/setup/action.yml)

## 媒体与数据

原生在线播放关闭 libmpv 的磁盘缓存。通过原生 CENC 链路播放时，Rust 以 HTTPS Range 读取密文，向片方 Clear Key 接口申请临时密钥，在内存中按需解密，并通过本机回环地址提供媒体。切换分集或退出时撤销该会话。当前内置剧单尚未配置片方 Clear Key 接口。[CENC 接入规范](docs/development.md#原生-cenc)

Web 在线播放要求当前页面由 Sableen 的 Service Worker 控制。媒体请求保留 Range，使用匿名 CORS 和 `no-store`。显式下载的副本保存于站点 Cache Storage，再通过本地 Blob 播放。清除站点数据会移除副本。已下载的原生加密媒体仍需联网取得临时许可证。[Web 部署](docs/development.md#web-部署)

## 开发与发布

CI 检查 Rust 和 Flutter 静态分析、单元与集成测试、媒体摘要、平台构建以及安装结果。稳定版发布还要求授权片源覆盖、发行物摘要一致和构建来源证明。[构建与媒体验收](docs/development.md) · [工作流](.github/workflows/stable.yml)

## 许可与第三方内容

Sableen 是独立项目，与红果短剧及其运营主体无隶属、合作或背书关系。仓库许可证适用于项目代码。第三方内容和商标的权利归相应权利人所有，内容与服务的使用受适用法律、平台条款及授权范围约束。项目按许可证所列条件提供。[项目许可证](LICENSE) · [问题与权利反馈](https://github.com/blueokanna/Sableen/issues)
