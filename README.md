# bilibili-up-insight · UP主解析

> 一款面向 B 站内容研究与个人创作分析的 Android Flutter 工具：解析 UP 主创作画像，提取字幕与弹幕，下载音频，并支持本机离线语音转字幕。

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![Flutter](https://img.shields.io/badge/Flutter-Android-blue.svg)](https://flutter.dev/)
[![Platform](https://img.shields.io/badge/platform-Android-3ddc84.svg)](#)

## 项目简介

**UP主解析（bilibili-up-insight）** 把 B 站 UP 主数据分析、字幕提取、弹幕分析、音频下载和本地语音识别整合到一个极简风格的 Flutter App 中。

项目最初用于个人研究 UP 主的内容结构、选题规律和字幕风格，后续逐步补齐了：

- UP 主创作画像与近期投稿分析
- B 站官方字幕 / AI 字幕提取、文稿整理与 AI 总结
- 弹幕抓取、时间分布与词云分析
- 音频下载与本地离线字幕识别
- Android 13+ 系统语音识别实验轨
- AI 借鉴数据包生成与导出
- 从收藏夹收藏音频到本地音乐库并播放 / 导出

项目采用 Flutter 开发，目前优先支持 Android；iOS 端尚未构建，后续可在补齐原生能力后复用大部分业务代码。

> 本项目与哔哩哔哩官方无关，仅供个人学习、内容研究与技术交流使用。

## 功能特性

### UP 主解析与创作画像

- 分析工作台：紧凑资料头部 + 深色近 30 天数据快照（更新、平均播放、爆款、互动率）+「投稿 / 画像 / 分析」分段 Tab
- 分析页操作轻量化：「开始分析字幕」改为右对齐小号按钮，AI 借鉴数据包改为单行卡片 +「生成数据包」按钮
- 投稿工作台：两列卡片信息流，支持按标题或 BV 号搜索、按最新 / 播放 / 评论 / 时长排序、分页展开；卡片叠加相对均值倍数（≥2× 标记爆款），底部只保留「字幕」与「更多」（弹幕分析、加入音乐、复制操作收进更多）
- 创作画像工作台：KPI 四宫格（更新 / 平均播放 / 爆款 / 互动率）与更新节奏、时长结构、发布时间、标题高频词分布面板
- 近 30 天无投稿时自动扩展到 60 天 / 半年 / 一年 / 最近 30 条
- 合集与系列独立页、收藏夹聚合分析；账号登录状态移至顶栏，正文不再展示账号信息条
- 封面与标题一键复制：单集保留「字幕」快捷入口，弹幕、复制与加入音乐收在「更多」菜单；合集详情支持「复制给 AI」按集配对标题与封面、仅封面链接、仅标题、最近 10/20 集，以及长按/多选指定集数复制；「分析字幕」直接带着整组合集回到分析 Tab 并开始分析
- 新晋 / 涨粉榜、分区筛选与近期动态

### 字幕提取与风格分析

- 支持 B 站官方 CC 字幕与 AI 字幕
- 多语言字幕轨切换
- 时间轴、文稿模式、纯文本、AI 总结、风格分析（含词云）五种视图
- 文稿模式自动去语气词、补标点并按停顿分段，可复制或导出文稿 TXT
- AI 总结生成一句话总结、核心要点、章节时间线与关键词，按视频与字幕轨缓存在本机（目前仅支持 B 站字幕轨，需登录且中继配置 `ZHIPU_API_KEY`）
- 切到「AI 总结」页自动生成并展示进度，已有缓存不重复请求；失败时展示错误面板可重试，可复制或重新生成
- 自动检测字幕不全：覆盖率过低时给出明确提醒
- 支持复制全文、导出 SRT / TXT
- 字幕结果本地缓存，刷新可跳过缓存重新拉取
- 风格分析：字幕条数、平均字数、字数 P90、语速、字幕密度、条间停顿与字幕词云

### 音频下载

- 设备直连 B 站音频 CDN，下载最高码率 m4a
- 中继仅负责签发音频地址，音频字节不经过中继
- 支持主 CDN 与备用节点自动切换
- 下载过程异步进行，信息卡实时显示进度
- Android 10+ 通过 MediaStore 保存到系统下载目录

### 本地转字幕

- 下载音频后，在设备本机完成解码与识别，音频不上传服务器
- Android 原生 `MediaExtractor + MediaCodec` 解码为 16 kHz 单声道 PCM
- Silero VAD 自动切分人声段，跳过静音
- SenseVoice Small int8 离线识别，按标点与长度自动切分字幕条
- 首次使用时下载约 228 MB 模型，支持断点续传与 SHA-256 校验
- 生成独立的「本地语音识别」字幕轨，不覆盖 B 站原字幕
- 支持时间轴 / 纯文本 / 风格分析 / 词云与 SRT / TXT 导出
- 转写在后台任务中运行，可关闭弹层继续浏览，不阻塞页面交互
- 音频按 `bvid + cid` 缓存到应用私有目录，重复转写不重复拉取 CDN
- Android 13+ 额外提供「系统语音识别（实验）」轨，单独保存为「系统字幕」轨，便于与 SenseVoice 对比
- 「设置 → ASR 设置」展示当前 Android 版本、系统语音服务可用性与可选引擎，并可选择默认 ASR 引擎

### 弹幕分析

- 按视频时长分段拉取 B 站弹幕，最多 24 段 / 2.4 万条
- 单段失败自动重试，中间分段失败时保留已取数据并标记为部分取样
- 弹幕概览、密度峰值、时间分布
- 弹幕词云与高频词 Top 10

### AI 借鉴数据包

- 将账号画像、合集、代表作、字幕风格整理为六段式 Markdown
- 支持复制原文、导出 `.md`、排版预览并保存到 App 内「数据包」页
- 数据包达到 4 份以上支持搜索

### 音乐库与播放器

- 从收藏夹视频卡片「加入音乐」收藏音频，进入底部 Tab「音乐库」
- 只收录用户主动「加入音乐」或点「喜欢」的曲目；字幕分析、弹幕分析与本地 ASR 缓存不会自动进入音乐库
- 手动加入明显非音乐内容前会二次确认，仍可手动移入 / 移出
- 分组浏览「全部歌曲 / 喜欢的音频 / 最近播放」，支持按标题、UP 主或 BV 号搜索
- 播放全部、随机播放、列表循环、单曲循环，底部迷你播放条常驻显示并可回到播放页
- 同步歌词：播放页居中展示当前句与相邻歌词，普通播放时当前句仅加粗高亮并随进度切换；展示前自动去掉字幕里的中英文标点、符号和「掌声 / 音乐」等舞台提示；点击封面或歌词进入大屏歌词页，自动滚动居中，点任意一句可直接跳转播放；手动滑动歌词时中间句显示浅灰圆角预览条（左侧时间、右侧播放按钮），松手只吸附预览、不自动跳转，点击右侧播放按钮确认后才定位并恢复自动跟随；优先读取本地字幕缓存，没有缓存时自动尝试拉取视频字幕，暂不可用时可在播放页一键跳到字幕页生成
- 支持保存本地（导出 m4a 到下载目录）、删除本地缓存、批量移出音乐库 / 删除缓存，喜欢与最近播放记录保留
- 播放页提供「查看字幕文稿」入口，可跳到字幕页；未缓存的音频按需下载

### 其他

- 直接打开 B 站官方授权登录页，登录后自动校验并保存本机凭证
- 收藏夹聚合分析
- 本地图片磁盘缓存
- 白底 + B 站粉极简视觉风格
- 字幕 / 投稿缓存清理、默认分析条数、ASR 设置等设置项；「关于」页版本号直接读取安装包（与 `pubspec.yaml` 单一来源）

## 技术栈

- Flutter / Dart
- Riverpod
- go_router
- Dio
- sherpa_onnx
- Android Kotlin 原生通道
- Android `MediaExtractor` / `MediaCodec`
- Android `SpeechRecognizer`
- SharedPreferences 本地存储
- package_info_plus（运行期读取安装包版本号）

## 项目结构

```text
lib/
├── app/                 # App 入口、路由与主题
├── core/                # 网络、缓存、认证、存储、通用组件
└── features/
    ├── benchmark/       # UP 主解析与创作画像
    ├── subtitle/        # 字幕提取、音频下载、本地 ASR
    ├── danmaku/         # 弹幕抓取与分析
    ├── ai_package/      # AI 借鉴数据包
    ├── favorites/       # 收藏夹
    ├── featured/        # 推荐与榜单
    ├── music/           # 音乐库、自动分类与播放器
    └── settings/        # 设置

android/                 # Android 工程与原生通道
assets/                  # 品牌素材、榜单数据、VAD 与词表
test/                    # 单元测试与 Widget 测试
tool/                    # 辅助脚本
relay/aliyun/            # 阿里云函数计算（FC）中继服务
```

## 快速开始

### 环境要求

- Flutter SDK
- Android Studio / Android SDK
- JDK 17
- Android 设备或模拟器（Android 7.0+）

### 1. 准备中继配置

B 站接口所需的 WBI 签名、Cookie 与风控由自建中继处理。仓库不内置公共中继地址，请先部署自己的中继（见下方「部署自己的中继」），然后复制示例配置：

```bash
cp config.example.json config.local.json
```

编辑 `config.local.json`：

```json
{
  "RELAY_BASE_URL": "https://your-relay.example.com",
  "RELAY_APP_KEY": "your-optional-app-key"
}
```

`config.local.json` 已加入 `.gitignore`，不会被提交到仓库。

### 2. 运行

```bash
flutter pub get
flutter test
flutter run --dart-define-from-file=config.local.json
```

也可以直接使用命令行参数：

```bash
flutter run \
  --dart-define=RELAY_BASE_URL=https://your-relay.example.com \
  --dart-define=RELAY_APP_KEY=your-optional-app-key
```

### 3. 构建 APK

`sherpa_onnx` 原生库包含 4 个 ABI；普通 universal APK 会把所有 ABI 一起打进去，约 130+ MB。推荐用 `--split-per-abi` 按 ABI 拆分，现代安卓手机使用生成的 `app-arm64-v8a-release.apk` 即可：

```bash
flutter build apk --release --split-per-abi --dart-define-from-file=config.local.json
```

当前版本实测产物：

| APK | 大小 | 用途 |
|---|---:|---|
| `app-arm64-v8a-release.apk` | 约 49 MB | 现代安卓手机（推荐） |
| `app-armeabi-v7a-release.apk` | 约 38 MB | 旧 32 位设备 |
| `app-x86_64-release.apk` | 约 54 MB | x86_64 模拟器 / 特殊设备 |

> 注意：`--target-platform android-arm64` 并不会过滤 `sherpa_onnx` 插件 AAR 里的其他 ABI 原生库，需要减小体积请使用 `--split-per-abi`。

首次使用 SenseVoice 本地转写时，App 会按需下载约 228 MB 的 int8 模型到应用私有目录（带断点续传与 SHA-256 校验），该模型不打进 APK。

## 连续集成

仓库内置 GitHub Actions（`.github/workflows/ci.yml`）：

- Flutter 任务：`flutter pub get` → `flutter analyze` → `flutter test`
- 中继任务：`node --check server.js` → `node --test server.test.js`

本地等价命令：

```bash
flutter analyze
flutter test
node --check relay/aliyun/server.js
node --test relay/aliyun/server.test.js
```

## 部署自己的中继

`relay/aliyun/` 提供可直接部署到阿里云函数计算（FC 3.0 Web 函数，Node.js 18+）的中继服务：

1. 在阿里云 FC 创建 Web 函数，上传 `relay/aliyun/server.js` 与 `package.json`
2. 启动命令设为 `node server.js`，监听端口 9000
3. 配置公网访问 URL
4. 建议配置以下环境变量：
   - `RELAY_APP_KEY`：设置后，无浏览器 Origin 的原生 App 请求必须携带 `x-relay-key` 请求头
   - `RATE_LIMIT_PER_MIN`：单 IP 每分钟请求上限，默认 180
   - `RATE_LIMIT_PER_DAY`：单 IP 每日请求上限，默认 5000
   - `RELAY_CLIENT_IP_MODE`：限流与 AI 额度使用的客户端 IP 取值方式，`last`（默认，取 `X-Forwarded-For` 最右一跳）/ `first` / `socket`（忽略该头只用 TCP 源地址）
   - `DEBUG_TOKEN`：如需访问 `/debug/*` 调试接口则配置；默认情况下调试接口全部关闭
   - `ZHIPU_API_KEY`：仅在需要 `/ai/summary` 功能时配置

中继只做只读转发与 B 站接口签名，不保存用户 Cookie；用户 Cookie 仅随单次请求透传，不落盘、不打日志。`/bili/api/*` 与 `/bili/passport/*` 只放行 `server.js` 中白名单登记的精确接口路径（App 与网页工具实际用到的接口），其余路径返回 `403`，新增接口需同步登记白名单并补测试。详细说明见 `relay/aliyun/README.md`。

## 隐私与免责声明

- 登录 Cookie 仅保存在设备本机 SharedPreferences 中
- 本地转字幕的音频仅在设备本地解码和识别，不上传服务器
- 系统语音识别由手机系统提供的识别服务完成，具体离线或在线行为取决于设备与系统语言包
- 本项目与哔哩哔哩官方无关，不提供任何破解、绕过权限或批量滥用能力
- 请遵守 B 站用户协议与相关法律法规，合理使用中继与接口，仅用于个人学习与研究

## Roadmap

- [ ] 完善 iOS 端适配
- [ ] 增加更多本地 ASR 模型与语言支持
- [ ] 支持字幕翻译、双语字幕导出
- [ ] 优化弹幕筛选、关键词追踪与对比分析
- [x] 提供自托管中继部署文档（见 `relay/aliyun/README.md`）
- [ ] 提供中继一键部署方案
- [x] 增加更多 UI 自动化测试（设置页与字幕子组件 Widget 测试，CI 自动执行）

## 贡献

欢迎 Issue 和 Pull Request。

1. Fork 本仓库
2. 创建分支：`git checkout -b feature/your-feature`
3. 提交修改：`git commit -m "feat: ..."`
4. 推送并发起 Pull Request

## License

本项目基于 [MIT License](LICENSE) 开源。