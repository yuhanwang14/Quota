<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/quota-lockup-dark.png">
    <img src="docs/assets/quota-lockup.png" alt="Quota" width="300">
  </picture>
</p>

<p align="center">
  在 macOS 菜单栏查看 AI 额度、Token 用量和等价 API 费用，在 Mac、iPhone 或 Apple Watch 上管理本地千问。
</p>

<p align="center">
  <img alt="macOS 26" src="https://img.shields.io/badge/macOS-26-17191C?style=flat-square">
  <img alt="Swift 6.2" src="https://img.shields.io/badge/Swift-6.2-F05138?style=flat-square">
  <a href="LICENSE"><img alt="MIT 许可证" src="https://img.shields.io/badge/licence-MIT-1768E5?style=flat-square"></a>
  <img alt="只读访问用量日志" src="https://img.shields.io/badge/usage%20logs-read--only-2F7D4C?style=flat-square">
</p>

<p align="center">
  <a href="#安装"><b>安装</b></a> ·
  <a href="docs/README.md"><b>文档</b></a> ·
  <a href="CONTRIBUTING.md"><b>参与开发</b></a> ·
  <a href="README.md"><b>English</b></a>
</p>

<p align="center">
  <img src="docs/assets/overview.png" alt="菜单栏的三种样式，旁边是 Claude Opus 5.5 的悬停卡片，显示总 token、API 估算、请求数和各来源明细" width="100%">
</p>

<p align="center"><sub>截图里是示例数据。</sub></p>

数据来自 opencodex（ocx）代理下的全部账号、Antigravity（agy）、Codex 原生历史、Claude Code 历史和 Grok Build（Cursor）。Quota 是个人项目，按现状提供。文档默认是英文，这份是 README 的中文版。

## 功能

- **菜单栏。**显示 Claude、GPT、Gemini 三家关注账号的剩余额度，按套餐容量加权（Claude Max 按五个 Pro 算，Antigravity Google AI Ultra 的 Gemini 额度按二十个 Pro 算，Pro 按一个算）。有四种样式：三色圆环加平均值、圆环里直接写每家的数字、同时显示 5 小时与每周额度的双层圆环加瓶颈数字、和应用图标一样的分段圆环加今天的 token 总量。有账号快用完时出现彩色圆点。
- **面板。**点击图标后从菜单栏垂下，使用 Liquid Glass 毛玻璃材质。额度页按 Codex、Claude、Antigravity 等分组列出每个账号的 5 小时、周、月额度和重置时间，顶部一行是今天的请求数、token 和费用。登录账号显示脱敏邮箱名称和套餐徽章，`~/.agy-accounts` 下的其他 agy 账号也会并列显示。用量页有今日、7 天、30 天、全部四个范围，30 天的趋势图叠加 7 日均线，全部范围默认是 GitHub 风格的日历热力图，可以切换成按周柱状图并叠加 4 周均线，柱子顶上标总量，`…` 菜单支持`检查更新…`。
- **详情窗口。**总览汇总全部来源，包括指标卡（请求数、Token 总数、API 估算、缓存命中）、统计条、每日活动，以及可排序、可搜索的明细表（模型、提供方、账号池、应用）。每个来源有自己的页面，用同一个模板。还有数据源诊断和设置。
- **模型合并。**同一个模型在不同账号池和提供方下的用量合并成一行，例如两个 Anthropic 账号池里的 Claude Opus 5.5。token 用 K、M、B 单位显示。
- **悬停卡片。**所有悬停提示都是跟着鼠标走的毛玻璃卡片。鼠标停在模型上会弹出各来源的次数、token 和费用。
- **语言支持。**支持 English 和简体中文。Mac 可在设置里切换，iPhone 跟随系统的按 App 语言设置。
- **自动更新。**正式公证版本会自动检查 GitHub Releases，校验 SHA-256 与 Developer ID 签名，并在面板和详情窗口关闭后于后台完成更新与重启。
- **iPhone 伴侣。**Mac 把加密的摘要发布到你自己的 iCloud，Quota iPhone 应用和小组件据此显示同样的圆环、账号和用量。见 [iPhone](#iphone)。
- **本地千问。** 自动发现支持的安装，三端都能查看状态、切换开关和查看用量。详见[本地千问与 Splash](#本地千问与-splash)。

## 安装

需要 Apple silicon 上的 macOS 26（仅提供 arm64 构建）。读取 Codex 的压缩日志需要 Homebrew 的 `zstd`。ocx 和 agy 装好后 Quota 会自动找到。

从[最新发布页](https://github.com/yuhanwang14/Quota/releases/latest)下载 `Quota-<version>.dmg`。打开 DMG，把 Quota 拖进 Applications 文件夹，然后打开 Quota。后续版本在设置开启自动更新后会自动下载、校验并安装。

开机启动要求应用位于 /Applications，在设置里打开。快捷键 ⌘, 打开详情窗口的设置页。

## 本地千问与 Splash

Quota 会识别[数据来源](docs/data-sources.md#splash)中列出的 **Qwen4 35B** 安装。没装的 Mac 会自动隐藏卡片、筛选项和远程控制设置。检测过程不会下载模型或启动服务。

- **Mac** 打开菜单栏「额度」，用 Qwen4 35B 旁的开关控制服务。「空闲」表示 Splash 已释放模型权重，仍可以接收请求。关闭服务会同时关闭登录时启动，重新打开后会恢复。有请求正在运行时，请等它完成再关。
- **iPhone 和 Apple Watch** 在手机「额度」页或手表「本地模型」页操作。Mac 需要保持唤醒、运行 Quota 并开启 iPhone 同步，手表还需要能连接配对的手机。操作以 Mac 回传的状态为准，指令一分钟后过期。如果只想看用量，可以在 Mac「设置 → 同步到 iPhone」中关闭「允许 iPhone 和 Apple Watch 控制 Qwen」。
- **用量** 在 Mac 总览筛选「Splash」，或者打开 iPhone 的「用量」页。统计直接来自本机 Splash 日志里完成的请求，Pi Agent 直连也会计入。API 费用为 **$0**，模型服务只监听本机。

## 小组件与控制中心

在带小组件的 Mac 签名版或 iPhone 上，编辑小组件并搜索 **Quota**。选「剩余额度」看三家额度环，选「用量趋势」看 Token、请求数、命中率和七天趋势。大号额度组件的上下两块可以分别点进额度和用量。iPhone 锁屏支持圆形、矩形和行内样式。

两端控制中心都可添加「用量周期」和「隐藏小组件数据」，切换今日与近 7 天，或隐藏本机小组件上的数字。iPhone 还可以添加「查看用量」，直接打开今日报告。

首次同步后，在 iPhone 上点「设置 → 实时活动 → 开启」。长按灵动岛展开，也可以在锁屏上查看。点停止按钮即可结束。数据随手机同步更新，时钟表示数据已过期。隐藏小组件不会关闭实时活动。详见 [ADR 0025](docs/adr/0025-widget-and-live-activity.md)（英文）。

## iPhone

打开「设置」，可以查看 Mac 上次更新的时间，或轻点「立即同步」。「设备 → 连接指南」里有 Mac、iPhone 和 Apple Watch 的连接步骤。同步后，在「额度」页轻点 Codex、Claude 或 Antigravity 的图标或名称，即可展开或收起相应的账号。

Quota iPhone 应用和小组件读取 Mac 发布的一份摘要。摘要包括菜单栏的 Claude、GPT、Gemini 圆环和预警级别，每个账号的额度窗口与重置时间、套餐徽章和星标，以及今日、7 天、30 天、全部四个范围的用量，含按模型家族拆分的每日总量和用量最多的模型。

在 iPhone 的「用量」里选「全部」，默认显示每日热力图。轻点色块可查看当天的 Token 总量，切换到「柱状」可看每周用量和 4 周均线。30 天视图叠加了 7 日均线。图表最多显示最近 400 天的明细，累计总量包含全部历史。

每个时间范围默认展示 Token 用量前五的模型。「其余模型」一行汇总请求数、Token 和能估算的费用，轻点即可展开或收起。未归类用量单独展示。要查看超过 30 行的明细，请把 Mac 版更新到 1.4.0 或更新版本，等它同步一次。

带有 iCloud 描述文件的正式版本默认同步到 iPhone。每台 Mac 只在你自己 iCloud 账号的 CloudKit 私有数据库里写一条小记录，iPhone 从那里读取。Quota 没有自己的服务器。CloudKit 在上传前就在 Mac 上用你 iCloud 钥匙串里的密钥加密摘要。

账号使用面板里显示的脱敏邮箱名称，例如 o***e。面板用账号 ID 片段或本地账号文件夹名区分账号时，iPhone 改为显示套餐或提供方加一段由哈希生成的短代码。邮箱、API key、本地路径和对话内容不会离开 Mac，设置里关闭的数据源也不会进入摘要。

要停止同步，打开设置（⌘,），在「同步到 iPhone」里关闭「自动同步」。「删除云端数据」会关闭同步，并从 iCloud 删除这台 Mac 的记录。从源码构建的版本显示「本地构建，无法同步」，不会同步。摘要字段见 [ADR 0022](docs/adr/0022-iphone-companion-cloudkit.md)，本地模型的可选字段和开关指令见 [ADR 0029](docs/adr/0029-local-splash.md)（英文）。

## Apple Watch

在配对的 Apple Watch 上安装 Quota（watchOS 26 或更新版本），再打开 iPhone 上的 Quota。上下滑动或转动数码表冠，即可切换页面。

- **额度**显示 Claude、GPT 和 Gemini 的剩余额度。轻点带箭头的行，对比 5 小时和每周额度。
- **用量**显示今日 Token、请求数、缓存命中率和费用估算。轻点 Token 总量查看输入和输出。
- **模型**先显示今日用量前三名。轻点列表查看前五名、各自的请求数和其余模型的 Token 总量。
- **本地模型**仅在 Mac 检测到服务时出现，显示服务状态、今日 Token、请求数、API 费用和输出速度。

手机只传送摘要，不包含账号名或历史明细。手表收到更新可能稍有延迟。详见[手表同步](docs/adr/0024-apple-watch-summary.md)（英文）。

## 数据来源

| 来源 | 额度 | 用量 |
| --- | --- | --- |
| ocx 代理 | `ocx account list --quota --json` | `ocx usage --range … --json` |
| Antigravity | `agy usage --json` | 本地对话库里每一步的 token 记录 |
| Codex 原生 | 经 ocx 显示 | `~/.codex` 的线程库和 rollout 日志，只计 ocx 历史开始之前的部分 |
| Claude Code | 经 ocx 显示 | `~/.claude/stats-cache.json` |
| Grok Build (Cursor) | 经 ocx 显示 | Cursor 本地库的 Composer 记录数，没有 token 数据 |
| Splash | 本地服务状态 | 服务日志中的已完成请求，包含 Pi Agent 直连 |

独立启动器在 `~/.agy-accounts` 下保持登录的其他 agy 账号会作为单独的 Antigravity 账号列出，历史记录并入 Antigravity。

登录的账号以脱敏后的邮箱用户名命名，套餐用徽章显示。agy 账号的套餐和脱敏邮箱由同一个启动器记录在 `~/.agy-accounts/state/plans` 下，Gemini 额度按套餐加权（Ultra 按 20 个 Pro 算，Pro 按 1 个算）。

每个来源读哪些字段、怎么去重、怎么避免和其他来源重复计算，见 [docs/data-sources.md](docs/data-sources.md)（英文）。

未安装的数据源会自动隐藏。可以在设置里逐个停用编程工具的数据采集。本地千问开关控制服务本身。

## 费用估算

金额是等价的 API 费用，用来比较用量规模，订阅另外计费。价格来自各家官方定价页，按用量发生当天的价格、缓存读写和长上下文分档计算。DeepSeek 显示 ocx 上报的真实扣费。没有公开价格的模型计入未定价 token。见 [docs/cost-estimates.md](docs/cost-estimates.md)（英文）。

## 边界

- **本地访问。** 日志和 SQLite 数据库均只读。只有操作千问开关才会启动或停止经过验证的服务。子进程命令和参数来自固定白名单。
- **隐私与网络。**不读取凭据文件。只有两个模块联网。内置更新器只向 GitHub Releases（`yuhanwang14/Quota`）发起只读 HTTPS GET 请求，不带 cookie、不用缓存、不发送任何用户数据，关闭自动检查后，除非手动点检查更新，不会发起任何网络请求。iPhone 同步通过你自己的 iCloud 私有数据库交换加密摘要和可选的千问开关指令，关闭后立即停止。
- **脱敏。**账号邮箱、API key、掩码片段和本地路径不会进入界面、缓存、快照输出和 iPhone 摘要。

## 文档

| 主题 | 链接 |
|---|---|
| 架构、数据流、缓存和并发 | [docs/architecture.md](docs/architecture.md) |
| 每个数据源的读取方式 | [docs/data-sources.md](docs/data-sources.md) |
| 费用规则和价格表维护 | [docs/cost-estimates.md](docs/cost-estimates.md) |
| 架构决策记录 | [docs/adr/](docs/adr/README.md) |
| 界面术语表 | [docs/glossary.md](docs/glossary.md) |
| 更新日志 | [CHANGELOG.md](CHANGELOG.md) |
| 参与开发、agent 规则和安全 | [CONTRIBUTING.md](CONTRIBUTING.md) · [AGENTS.md](AGENTS.md) · [SECURITY.md](SECURITY.md) |

除界面术语表为中英对照外，以上文档都是英文。问题和功能建议提交到 [Issues](../../issues)。安全问题请按 [SECURITY.md](SECURITY.md) 私下反馈。

## 从源码构建

想修改 Quota 的开发者可以从源码构建。除了[安装](#安装)里的要求，还需要 Swift 6.2 工具链。本地自签名构建仍可检查更新，但不会自动安装覆盖，也不会同步到 iPhone。

```sh
git clone https://github.com/yuhanwang14/Quota.git
cd Quota
./scripts/build-app.sh --release --install
open /Applications/Quota.app
```

`build-app.sh` 在系统临时目录里组装和签名应用包，再复制到 `build/Quota.app` 和 /Applications。仓库放在 iCloud 同步的目录里时，同步会给目录里的应用包挂上 Finder 扩展属性，`codesign` 遇到这些属性会拒绝签名。

## 许可证

项目代码采用 [MIT 许可证](LICENSE)。独立项目，与 OpenAI、Anthropic、Google、Cursor、xAI、DeepSeek 和 opencodex 项目没有关联，也未获得它们的认可。产品名称和标志归各自权利人所有。
