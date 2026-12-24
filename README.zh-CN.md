<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/quota-lockup-dark.png">
    <img src="docs/assets/quota-lockup.png" alt="Quota" width="300">
  </picture>
</p>

<p align="center">
  只读的 macOS 菜单栏应用，把你用的所有 AI 编程工具的额度、token 用量和等价 API 费用放在一个地方看。
</p>

<p align="center">
  <img alt="macOS 26" src="https://img.shields.io/badge/macOS-26-17191C?style=flat-square">
  <img alt="Swift 6.2" src="https://img.shields.io/badge/Swift-6.2-F05138?style=flat-square">
  <a href="LICENSE"><img alt="MIT 许可证" src="https://img.shields.io/badge/licence-MIT-1768E5?style=flat-square"></a>
  <img alt="只读访问数据" src="https://img.shields.io/badge/data%20access-read--only-2F7D4C?style=flat-square">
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

Quota 汇总各账号的额度和本机用量，支持 OpenCodex、Codex、Claude Code、Antigravity 和 Splash 等来源。Quota 是个人项目，按现状提供。文档默认使用英文，这份是 README 中文版。

## 功能

- **菜单栏。**显示 Claude、GPT、Gemini 三家关注账号的剩余额度，按套餐容量加权（Claude Max 按五个 Pro 算，Antigravity Google AI Ultra 的 Gemini 额度按二十个 Pro 算，Pro 按一个算）。有四种样式：三色圆环加平均值、圆环里直接写每家的数字、同时显示 5 小时与每周额度的双层圆环加瓶颈数字、和应用图标一样的分段圆环加今天的 token 总量。有账号快用完时出现彩色圆点。
- **面板。** 点开菜单栏图标，按服务查看额度，或切换到用量，查看今日、7 天、30 天或全部历史。账号名会打码。点「用量详情」会保留当前时段和模型系列。「设置」和「检查更新」都在 `…` 菜单里。
- **详情窗口。** 可按模型、提供方、账号池和应用搜索或排序，点「模型 → 模型系列」可对比各系列。7 天和 30 天默认显示柱状图，全部历史默认显示热力图。菜单栏面板一次能看到约半年，横向滚动或拖动日历可查看更早的周。选中日期即可查看用量。部分来源缺少 API 请求数时，合计标为「已知请求」，完全缺失时显示「—」。[统计方式](docs/data-sources.md#claude-code)
- **模型合并。**同一个模型在不同账号池和提供方下的用量合并成一行，例如两个 Anthropic 账号池里的 Claude Opus 5.5。token 用 K、M、B 单位显示。
- **悬停卡片。**所有悬停提示都是跟着鼠标走的毛玻璃卡片。鼠标停在模型上会弹出各来源的次数、token 和费用。
- **语言支持。**支持 English 和简体中文。Mac 可在设置里切换，iPhone 跟随系统的按 App 语言设置。
- **自动更新。**正式公证版本会自动检查 GitHub Releases，校验 SHA-256 与 Developer ID 签名，并在面板和详情窗口关闭后于后台完成更新与重启。
- **iPhone 伴侣。**Mac 把加密的摘要发布到你自己的 iCloud，Quota iPhone 应用和小组件据此显示同样的圆环、账号和用量。见 [iPhone](#iphone)。
- **[按服务查看额度。](docs/quota-services.md)** 在 Mac 和 iPhone 上，用 Cursor 调 Claude，Token 记在 Claude，月额度看 Cursor。OpenCode Go 可以同时显示 5 小时、周和月额度。服务上报了额度、余额或点数，才会显示对应读数。账户余额和 API 费用估算分开显示。
- **查看单日用量。** 在 Mac 面板上，把鼠标移到柱子上看当天用量，点击可固定。在 iPhone 上点柱子或图表下的「每日明细」，可以逐日翻看。顶部汇总和系列排行始终统计所选的整个时段。
- **按系列查看用量。** Quota 能识别 [24 个模型系列](docs/design-system.md#model-families)。用过多个系列时，默认按 Token 排行，列出用量和占比。用「模型系列」右侧的菜单可切换「用量占比」环形图或「系列卡片」，每台设备各自记住选择。点选系列可筛选 Mac 上的模型，或查看 iPhone 上的明细。额度页仍保留 Claude、GPT 和 Gemini 三个大圆环。
- **本地千问。** 装有 [Splash](docs/data-sources.md#splash) 的 Mac 会把 Qwen4 35B 计入同一份总用量、趋势图和模型排行。直接通过 Pi Agent 使用也能统计。

## 安装

需要 Apple silicon 上的 macOS 26（仅提供 arm64 构建）。读取 Codex 的压缩日志需要 Homebrew 的 `zstd`。ocx 和 agy 装好后 Quota 会自动找到。

从[最新发布页](https://github.com/yuhanwang14/Quota/releases/latest)下载 `Quota-<version>.dmg`。打开 DMG，把 Quota 拖进 Applications 文件夹，然后打开 Quota。后续版本在设置开启自动更新后会自动下载、校验并安装。

开机启动要求应用位于 /Applications，在设置里打开。快捷键 ⌘, 打开详情窗口的设置页。

## 小组件与控制中心

在带小组件的 Mac 签名版或 iPhone 上，编辑小组件并搜索 **Quota**。选「剩余额度」看三家额度环，选「用量趋势」看 Token、请求数、命中率和七天趋势。大号额度组件的上下两块可以分别点进额度和用量。iPhone 锁屏支持圆形、矩形和行内样式。

两端控制中心都可添加「用量周期」和「隐藏小组件数据」，切换今日与近 7 天，或隐藏本机小组件上的数字。iPhone 还可以添加「查看用量」，直接打开今日报告。

首次同步后，在 iPhone 上点「设置 → 实时活动 → 开启」。长按灵动岛展开，也可以在锁屏上查看。点停止按钮即可结束。数据随手机同步更新，时钟表示数据已过期。隐藏小组件不会关闭实时活动。详见 [ADR 0025](docs/adr/0025-widget-and-live-activity.md)（英文）。

## iPhone

**目前仅通过 TestFlight 邀请安装。** 在 iOS 26 或更高版本的 iPhone 上安装 [TestFlight](https://apps.apple.com/app/testflight/id899247664)，打开邀请并安装 Quota。暂时没有公开测试链接。手机与 Mac 需登录同一个 iCloud 账号。Mac 版可以单独使用。

打开「设置」，可以查看 Mac 上次更新的时间，或轻点「立即同步」。「设备 → 连接指南」里有 Mac、iPhone 和 Apple Watch 的连接步骤。同步后，在「额度」页轻点提供方标题，即可展开或收起相应的账号。

Quota iPhone 应用和小组件读取 Mac 发布的一份摘要。摘要包括菜单栏的 Claude、GPT、Gemini 圆环和预警级别，每个账号的额度窗口与重置时间、套餐徽章和星标，以及今日、7 天、30 天、全部四个范围的用量，含按模型家族拆分的每日总量和用量最多的模型。

在 iPhone 的「用量」里选「全部」，默认显示每日热力图。轻点色块可查看当天的 Token 总量，切换到「柱状」可看每周用量和 4 周均线。30 天视图叠加了 7 日均线。图表最多显示最近 400 天的明细，累计总量包含全部历史。

每个时间范围默认展示 Token 用量前五的模型。「其余模型」一行汇总请求数、Token 和能估算的费用，轻点即可展开或收起。未归类用量单独展示。要查看超过 30 行的明细，请把 Mac 版更新到 1.4.0 或更新版本，等它同步一次。

带有 iCloud 描述文件的正式版本默认同步到 iPhone。每台 Mac 只在你自己 iCloud 账号的 CloudKit 私有数据库里写一条小记录，iPhone 从那里读取。Quota 没有自己的服务器。CloudKit 在上传前就在 Mac 上用你 iCloud 钥匙串里的密钥加密摘要。

账号使用面板里显示的脱敏邮箱名称，例如 o***e。面板用账号 ID 片段或本地账号文件夹名区分账号时，iPhone 改为显示套餐或提供方加一段由哈希生成的短代码。邮箱、API key、本地路径和对话内容不会离开 Mac，设置里关闭的数据源也不会进入摘要。

在 Mac 的「设置 → 同步到 iPhone」里关闭「自动同步」即可停止上传。如需移除这台 Mac 的云端记录，点「删除此 Mac 的云端快照…」并确认「停用同步并删除」。即使删除失败，自动同步也会保持关闭。本地临时签名版本无法使用 CloudKit。各设备能读取的字段见[同步数据清单](docs/companion-data.md)（英文）。

## Apple Watch

手表版随 iPhone 的 TestFlight 版本提供。配对的手表需要 watchOS 26 或更高版本。如果没有自动安装，在 iPhone 的 Watch App「可用 App」中安装 Quota。打开一次手机上的 Quota 即可发送首份摘要。上下滑动或转动数码表冠，即可切换三个页面。

- **额度**显示 Claude、GPT 和 Gemini 的剩余额度。轻点带箭头的行，对比 5 小时和每周额度。
- **用量**显示今日 Token、请求数、缓存命中率和费用估算。轻点 Token 总量查看输入和输出。
- **模型**先显示今日用量前三名。轻点列表查看前五名、有记录的请求数和其余模型的 Token 总量。轻点「按系列」可查看今天用过的全部模型系列。

手机只传送摘要，不包含账号名或历史明细。手表收到更新可能稍有延迟。详见[手表同步](docs/adr/0024-apple-watch-summary.md)（英文）。

## 数据来源

| 来源 | 额度 | 用量 |
| --- | --- | --- |
| OpenCodex | `ocx account list --quota --json` | `ocx usage --range … --json` |
| Antigravity | `agy usage --json` | 新旧安装目录中的对话历史和每一步的 Token 记录 |
| Codex | 经 OpenCodex 显示 | 线程库和 rollout 日志，只计 OpenCodex 历史开始之前的部分 |
| Claude Code | 经 OpenCodex 显示 | 历史统计缓存和较新的项目、子代理用量 |
| Claude Desktop | — | 标注为桌面端的助手响应 |
| Cursor | 经 OpenCodex 显示 | Composer 对话创建日期和活动次数 |
| [Splash](docs/data-sources.md#splash) | — | 千问请求完成记录，含 Pi 的直连请求 |
| OpenCode | — | 本机消息库中的助手用量 |
| Pi | — | 会话用量记录 |
| VS Code | — | 含分模型 Token 统计的聊天记录 |
| CC Switch | — | 代理记录的成功请求 |

独立启动器在 `~/.agy-accounts` 下保持登录的其他 agy 账号会作为单独的 Antigravity 账号列出，历史记录并入 Antigravity。

登录的账号以脱敏后的邮箱用户名命名，套餐用徽章显示。agy 账号的套餐和脱敏邮箱由同一个启动器记录在 `~/.agy-accounts/state/plans` 下，Gemini 额度按套餐加权（Ultra 按 20 个 Pro 算，Pro 按 1 个算）。

每个来源读哪些字段、怎么去重、怎么避免和其他来源重复计算，见 [docs/data-sources.md](docs/data-sources.md)（英文）。

未安装的来源自动隐藏。新接入的客户端有用量才会出现，可在「设置 → 数据来源」中关闭。Splash 开关只控制统计，模型的加载和释放由 Splash 管理。

## 费用估算

金额是等价的 API 费用，用来比较用量规模，订阅另外计费。价格来自各家官方定价页，按用量发生当天的价格、缓存读写和长上下文分档计算。价格表包含 Claude Opus 5.6 和 Sonnet 5.6。通过 Splash 在本机运行千问的 API 费用为 $0。DeepSeek 显示 ocx 上报的真实扣费。没有公开价格的模型计入未定价 token。见 [docs/cost-estimates.md](docs/cost-estimates.md)（英文）。

## 边界

- **只读。**不写任何数据源。子进程只能运行固定白名单里的命令，SQLite 一律只读打开。
- **隐私与网络。**不读取凭据文件。只有两个模块联网。内置更新器只向 GitHub Releases（`yuhanwang14/Quota`）发起只读 HTTPS GET 请求，不带 cookie、不用缓存、不发送任何用户数据，关闭自动检查后，除非手动点检查更新，不会发起任何网络请求。iPhone 同步把白名单内的加密摘要写入你自己的 iCloud 私有数据库，关闭后立即停止。
- **脱敏。**完整邮箱、API 密钥及其掩码片段、本地路径不会进入界面、缓存、快照输出和 iPhone 摘要。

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

除界面术语表为中英对照外，以上文档都是英文。问题和功能建议提交到 [Issues](https://github.com/yuhanwang14/Quota/issues)。安全问题请按 [SECURITY.md](SECURITY.md) 私下反馈。

## 从源码构建

想修改 Quota 的开发者可以从源码构建。除了[安装](#安装)里的要求，还需要 Swift 6.2 工具链。本地自签名构建仍可检查更新，但不会自动安装覆盖，也不会同步到 iPhone。

```sh
git clone https://github.com/yuhanwang14/Quota.git
cd Quota
./scripts/build-app.sh --release
open build/Quota.app
```

构建产物保存在 `build/Quota.app`。试用前先退出正在运行的 Quota。首次安装到「应用程序」可加 `--install`，替换已安装的版本需明确加上 `--install --replace`。安装程序会先验证新应用，再进行替换。需要自动安装更新和 iCloud 同步时，请保留正式版。

## 许可证

项目代码采用 [MIT 许可证](LICENSE)。独立项目，与 OpenAI、Anthropic、Google、Cursor、xAI、DeepSeek 和 opencodex 项目没有关联，也未获得它们的认可。产品名称和标志归各自权利人所有。
