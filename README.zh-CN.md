<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/quota-lockup-dark.png">
    <img src="docs/assets/quota-lockup.png" alt="Quota" width="300">
  </picture>
</p>

<p align="center">
  在 Mac、iPhone 和 Apple Watch 上查看 AI 编程工具和本地模型的剩余额度、Token 用量与 API 费用估算。
</p>

<p align="center">
  <a href="https://github.com/yuhanwang14/Quota/releases/latest"><b>下载 Mac 版 (.dmg)</b></a> ·
  <a href="#iphone"><b>iPhone</b></a> ·
  <a href="#apple-watch"><b>Apple Watch</b></a> ·
  <a href="LICENSE">MITNC-1.1</a> ·
  <a href="docs/README.md"><b>文档</b></a> ·
  <a href="README.md"><b>English</b></a>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/zh/mac-overview-dark.png">
    <img src="docs/assets/zh/mac-overview-light.png" width="100%" alt="Mac 总览里的 30 天活动趋势和可排序的模型明细表，可比较 Token、费用、请求数、输出速度与命中率">
  </picture>
</p>

<p align="center"><sub>macOS 用量总览 · 所有截图均使用示例数据。</sub></p>

**[1.13.0 更新](CHANGELOG.md)** · 新增 Gemini Helium、Kimi K3.2 Flash 和蚂蚁百灵等模型。API 费用统一以美元估算，百灵的人民币标价会按参考汇率自动换算。

## 安装

1. 在搭载 Apple 芯片、运行 **macOS 26 或更高版本** 的 Mac 上[下载最新 DMG](https://github.com/yuhanwang14/Quota/releases/latest)，打开后把 Quota 拖到「应用程序」，再启动它。
2. 点击菜单栏里的 Quota，选「用量 → 用量详情」查看完整报告。按 **⌘,** 可设置数据来源、语言和菜单栏样式。
3. 如需读取 Codex 的压缩历史，用 Homebrew 安装 `zstd`。Quota 会自动识别已安装的 `ocx`、`agy` 等工具。Mac 版可以独立使用。

正式版已签名并通过 Apple 公证。开启自动更新后，Quota 会从 GitHub Releases 检查和验证新版，等面板和详情窗口关闭后再安装。

## 怎么看用量

- **按服务看额度。** 给常用账号加星，Claude、GPT 和 Gemini 三个圆环按套餐容量加权显示剩余额度。菜单栏有四种样式，双环可以同时查看 5 小时和每周额度。比如用 Cursor 调用 Claude，Token 归入 Claude，套餐额度留在 [Cursor](docs/quota-services.md)。
- **找出用量最高的模型。** 可选今日、7 天、30 天或全部。悬停查看柱状图，点击固定某一天，横向拖动日历回看更早的记录。切换[排行、占比或卡片](docs/design-system.md#model-families)，点选模型系列就能筛选明细。
- **对比来源。** 在「用量详情」里按 Token 数、API 标价、请求数、输入与输出、输出速度或命中率排序。展开同一模型，查看不同来源的贡献。「—」表示没有数据，「已知请求数」表示只有部分来源提供了次数。
- **计入本地模型。** 通过 Splash 运行的千问直接计入图表和总量，Pi 的直连请求也算。「设置 → 数据来源」中的 Splash 开关只控制统计。

## iPhone

在 iOS 26 或更高版本上[安装 TestFlight](https://apps.apple.com/app/testflight/id899247664)，打开邀请并安装 Quota。目前仅限受邀测试。手机和 Mac 登录同一个 iCloud 账号后，在手机上轻点「设置 → 立即同步」。「设备 → 连接指南」里有详细步骤。

<p align="center">
  <img src="docs/assets/zh/phone-accounts.png" width="31%" alt="剩余额度与脱敏账号">
  <img src="docs/assets/zh/phone-usage.png" width="31%" alt="近 7 天用量和模型系列排行">
  <img src="docs/assets/zh/phone-share.png" width="31%" alt="今日各系列 Token 占比">
</p>

轻点服务名称，查看各账号的套餐和重置时间。「用量」先显示 Token 最多的五个模型，其余可以展开。轻点某天查看明细，选「全部」切换至日历。图表最多展示最近 400 天，累计总量包含全部历史。

## Apple Watch

iPhone 的 TestFlight 版本包含手表 App，支持配对的 watchOS 26 或更高版本。如果没有自动安装，请在 iPhone 的「Watch → 可用 App」里安装 Quota。打开一次手机上的 Quota 即可发送首份摘要。

<p align="center">
  <img src="docs/assets/zh/watch-quota.png" width="25%" alt="各家剩余额度">
  <img src="docs/assets/zh/watch-usage.png" width="25%" alt="今日用量">
  <img src="docs/assets/zh/watch-models.png" width="25%" alt="用量最高的模型">
</p>

转动数码表冠，在「额度」「用量」和「模型」之间切换。轻点额度行对比不同周期，轻点 Token 总量查看输入和输出，或按系列查看今日排行。[手表摘要](docs/adr/0024-apple-watch-summary.md)不含账号名，更新可能略晚于手机。

## 小组件与控制中心

在带小组件的 Mac 签名版或 iPhone 上，编辑小组件并搜索 **Quota**。选「剩余额度」看三家额度环，选「用量趋势」看 Token、请求数、命中率和七天趋势。大号额度组件的上下两块可以分别点进额度和用量。iPhone 锁屏支持圆形、矩形和行内样式。

两端控制中心都可添加「用量周期」和「隐藏小组件数据」，切换今日与近 7 天，或隐藏本机小组件上的数字。iPhone 还可以添加「查看用量」，直接打开今日报告。

首次同步后，在 iPhone 上点「设置 → 实时活动 → 开启」。长按灵动岛展开，也可以在锁屏上查看。点停止按钮即可结束。数据随手机同步更新，时钟表示数据已过期。隐藏小组件不会关闭实时活动。详见 [ADR 0025](docs/adr/0025-widget-and-live-activity.md)（英文）。

## 数据来源

| 来源 | 额度 | 用量 |
| --- | --- | --- |
| OpenCodex | `ocx account list --quota --json` | `ocx usage --range … --json` |
| Antigravity | `agy usage --json` | 新旧安装目录中的对话历史和每一步的 Token 记录 |
| Codex | 经 OpenCodex 显示 | 线程库和 rollout 日志，只计 OpenCodex 历史开始之前的部分 |
| Claude Code | 经 OpenCodex 显示 | 历史统计缓存、项目和子代理用量，以及本机历史和 claude-mem 中的活动日期 |
| Claude Desktop | — | 标注为桌面端的助手响应 |
| Cursor | 经 OpenCodex 显示 | Composer 对话创建日期和活动次数 |
| [Splash](docs/data-sources.md#splash) | — | 千问请求完成记录，含 Pi 的直连请求 |
| OpenCode | — | 本机消息库中的助手用量 |
| Pi | — | 会话用量记录 |
| VS Code | — | 含分模型 Token 统计的聊天记录 |
| CC Switch | — | 代理记录的成功请求 |

只展示可用来源，可在「设置 → 数据来源」中逐一关闭。由 `~/.agy-accounts` 管理的多个 Antigravity 账号分别显示套餐，用量历史统一汇总。详见[读取范围与去重规则](docs/data-sources.md)。

## 费用估算

`~` 表示按 API 标价估算的美元金额，订阅费用另计。外币标价按欧洲央行最新可用参考汇率换算，汇率日期可在「用量详情 → 数据源诊断」中查看。Splash 本地千问的 API 费用为 **$0.00**。如果 OpenCodex 提供了 DeepSeek 的实际扣费，就显示该金额。未知价格的模型仍计入 Token 总量。详见[价格与排除规则](docs/cost-estimates.md)。

## 隐私与同步

Quota 通过固定命令和只读数据库读取本地用量记录。完整邮箱、API 密钥、本地路径和对话内容不会进入[跨设备摘要](docs/companion-data.md)。更新器会访问 GitHub Releases。仅在需要换算时，Mac 会按需下载欧洲央行的公开汇率表，不发送任何用量数据。详见[隐私政策](docs/privacy.zh-CN.md)。

支持 iCloud 的正式版默认把加密摘要写入你自己的 CloudKit 私有数据库。Quota 没有自建同步服务器。在 Mac 的「设置 → 同步到 iPhone」里关闭「自动同步」即可停止上传。选择「删除此 Mac 的云端快照…」可以移除这台 Mac 的记录。即使删除失败，同步也会保持关闭。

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

想修改 Quota 的开发者可以从源码构建。开发环境需要 macOS 26、Xcode 26 和 Swift 6.2 或更高版本。本地自签名构建仍可检查更新，但不会自动安装覆盖，也不会同步到 iPhone。

```sh
git clone https://github.com/yuhanwang14/Quota.git
cd Quota
./scripts/build-app.sh --release
open build/Quota.app
```

构建产物保存在 `build/Quota.app`。试用前先退出正在运行的 Quota。首次安装到「应用程序」可加 `--install`，替换已安装的版本需明确加上 `--install --replace`。安装程序会先验证新应用，再进行替换。需要自动安装更新和 iCloud 同步时，请保留正式版。

## 许可证

Quota 采用 [MIT + No Capture 许可证（MITNC-1.1）](LICENSE)。这份[源码可用许可证](https://github.com/the-shop/mitnc/tree/v1.1)允许在遵守条款的前提下商用，并对条款中定义的排除方设有限制。[1.10.0](https://github.com/yuhanwang14/Quota/blob/v1.10.0/LICENSE) 及更早发布的版本沿用原 MIT 许可证。

Quota 是独立项目。产品名称和标志归各自权利人所有。第三方素材的授权与署名见[第三方声明](THIRD_PARTY_NOTICES.md)。
