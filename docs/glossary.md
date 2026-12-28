# UI Glossary

This is the sole bilingual reference in the repository. It defines the Simplified Chinese and English UI terminology across all Quota targets. Follow Apple English UI conventions: Title Case for titles, buttons, tabs and menu items, and Sentence case for full sentences and status messages. Tokens always use K, M and B, and currency always uses USD.

## Menu Bar — 菜单栏

| 中文 | English | Context |
| --- | --- | --- |
| Quota AI 额度 | AI Quota | Status bar accessibility label |
| 立即刷新 | Refresh Now | Status bar menu |
| 深度探测上游 | Deep Probe Upstream | Status bar menu and panel `…` menu |
| 深度探测上游（冷却 %llds） | Deep Probe Upstream (Cooldown %llds) | Menu item during cooldown |
| 设置… | Settings… | Status bar and panel menus, ⌘, |
| 打开详情窗口 | Open Details Window | Window menu |
| 检查更新… | Check for Updates… | Panel `…` menu |
| 退出 | Quit Quota | Status bar menu and panel `…` menu |
| 退出 Quota | Quit Quota | App menu |
| AI 额度剩余 | AI Quota Remaining | Menu bar hover card title (remaining mode) |
| AI 额度已用 | AI Quota Used | Menu bar hover card title (used mode) |
| 三家平均 / 两家平均 | 3-Provider Average / 2-Provider Average | Menu bar hover card, based on available readings |
| 代理池离线 | Proxy Pool Offline | Menu bar hover card and accessibility summary |
| Antigravity 离线 | Antigravity Offline | Menu bar hover card and accessibility summary |

## Panel — 面板

| 中文 | English | Context |
| --- | --- | --- |
| 额度 | Quota | Panel tab |
| 用量 | Usage | Panel tab |
| 详情 | Details | Panel footer button |
| 用量详情 | Usage Details | Open the selected range and family |
| 已知请求 | Known requests | Partial request count |
| 按系列 | By family | Watch Models link |
| 更新于 / 更新于 %@ | Updated / Updated %@ | Freshness prefix with relative age |
| 刚刚更新 | Updated just now | Freshness banner under 60 seconds |
| 正在更新… | Updating… | Panel header status |
| 未更新 / 尚未更新 | Not Updated | Panel header status |
| 刚刚 | Just now | Relative time under 60 seconds |
| %lld 分钟前 | %lldm ago | Compact relative age |
| %lld 小时前 | %lldh ago | Compact relative age |
| %@ 天前 | %@d ago | Compact relative age |
| %@ 天后 | in %@d | Compact reset countdown |
| 即将重置 | Resets soon | Reset countdown under 60 seconds |
| 等待刷新 | Awaiting refresh | Missing reset time |
| 5 小时 | 5 Hours / 5-Hour / 5h | Window title / modifier / compact label |
| 每周 / 周 | Weekly / Week | Window title / compact label |
| 每月 / 月 | Monthly / Month | Window title / compact label |
| 每日 / 日 | Daily / Day | Window title / compact label |
| 原生 | Native | Slot tag for native Codex account |
| 池 | Pool | Slot tag for Codex account pool |
| 槽1 / 槽2 | Slot 1 / Slot 2 | Slot tags for Anthropic pools |
| Claude 与 GPT | Claude & GPT | Antigravity model pool label |
| 套餐 | Plan | Plan tier badge and hover card |
| 星标 | Starred | Watched menu bar accounts |
| 备用 | Backup | Collapsed backup accounts toggle |
| 展开 %lld | Show %lld | Expand backup or other account group |
| 收起 | Collapse | Collapse expanded group or list |
| 需重登 | Signed Out | Account status capsule tag |
| 已暂停 | Paused | Account status capsule tag |
| 异常 | Issue | Account status capsule tag |
| 已锁定 | Locked | Disabled quota window state |
| 无限额度 / 无限 | Unlimited | Unlimited quota window state |
| 余额 | Balance | Prepaid balance quota window |
| 加入菜单栏关注 | Add to Menu Bar | Account context menu |
| 移出菜单栏关注 | Remove from Menu Bar | Account context menu |
| 重试 | Retry | Inline banner and empty state action |
| 打开设置 | Open Settings | Empty state action |
| 网络不可用 | Network Unavailable | Source and sync error summary |
| 命令异常 | Command Failed | Subprocess error summary |
| 今日 | Today | Usage range picker |
| 近 7 天 / 7 天 | Last 7 Days / 7 Days | Usage range prose / segmented control |
| 近 30 天 / 30 天 | Last 30 Days / 30 Days | Usage range prose / segmented control |
| 全部 | All Time / All | Usage range prose / segmented control |
| 日历 | Calendar | All-time chart mode |
| 柱状 | Bar | All-time chart mode |
| 7 日均值 | 7-Day Avg | 30-day trend legend |
| 4 周均值 | 4-Week Avg | All-time weekly bar legend |
| 主要模型 | Top Models | Panel usage section |
| 其余 %lld 个模型 | %lld More Models | Expandable remaining models row |
| 免费 | Free | Free model cost label |
| 未定价 | Unpriced | Missing price label |
| 无公开标价 | No Public Price | Model hover card cost note |
| 价目表补算 | Price List Estimate | Cost supplement breakdown |
| 其他 | Other | Model family and provider group |
| 模型系列 | Families | Mac report breakdown menu |
| 模型系列视图 | Model family view | Usage view picker |
| 系列排行 | Family ranking | Family list sorted by tokens |
| 用量占比 | Token share | Family donut chart and legend |
| 系列卡片 | Family cards | Family grid in catalogue order |
| 未归类 | Unclassified | Unmapped model or provider fallback |

## Detail Window — 详情窗口

| 中文 | English | Context |
| --- | --- | --- |
| 总览 | Overview | Sidebar navigation and page title |
| OpenCodex | OpenCodex | Sidebar navigation and page title |
| Codex | Codex | Sidebar navigation, page title and Settings Data Sources |
| Claude Code | Claude Code | Sidebar navigation and page title |
| Antigravity | Antigravity | Sidebar navigation and page title |
| Cursor | Cursor | Sidebar navigation and page title |
| Claude Desktop | Claude Desktop | Desktop sessions with usage |
| Splash | Splash | Local Qwen accounting |
| OpenCode | OpenCode | Local message database |
| Pi | Pi | Local session usage |
| VS Code | VS Code | Chat usage |
| CC Switch | CC Switch | Local proxy requests |
| 数据源诊断 | Source Diagnostics | Sidebar navigation and page title |
| 设置 | Settings | Sidebar navigation and page title |
| 数据来源 | Data Sources | Sidebar section header |
| 系统 | System | Sidebar section header |
| 请求数 / 请求 | Requests | Metric card and table column |
| Token 总数 | Total Tokens | Metric card |
| API 估算 | API Estimate | Metric card and hover card |
| API 标价 | API list price | Usage table cost and exclusions |
| 输入 / 输出 | Input / output | Sort by input or output tokens |
| 输出 tok/s | Output tok/s | Measured output speed |
| 实付 | Actual Spend | DeepSeek metric card and hover card |
| 缓存命中 | Cache Hit Rate / Cache Hit | Metric card / compact label |
| 命中率 | Hit Rate | Breakdown table column |
| 已计量 | Metered | Stats strip and table column |
| 覆盖率 | Coverage | Stats strip and ocx coverage section |
| 缓存写入 | Cache Write | Stats strip and tooltip |
| 输出 tok/s | Output tok/s | Stats strip and table column |
| 活跃天数 | Active Days | Stats strip |
| 提供方上报 | Provider Reported | Coverage legend and tooltip |
| 估算 | Estimated | Coverage legend and tooltip |
| 未上报 | Unreported | Coverage legend and tooltip |
| 不支持 | Unsupported | Coverage legend and tooltip |
| 未分类 | Unclassified | Coverage legend and tooltip |
| 每日活动 | Daily Activity | Activity chart and heatmap header |
| 少 / 多 | Less / More | Heatmap color scale legend |
| 模型 | Models | Breakdown picker tab |
| 提供方 | Providers | Breakdown picker tab |
| 账号池 | Account Pool / Pool | Breakdown picker tab |
| 应用 | Apps | Breakdown picker tab |
| 名称 | Name | Breakdown table column |
| 占比 | Share | Breakdown table column |
| Token 数 | Tokens | Breakdown table column |
| 搜索名称… | Search name… | Breakdown search field prompt |
| 显示全部 %lld 项 | Show All %lld Items | Breakdown expand button |
| 命令行工具 | Command-Line Tools | Diagnostics section |
| 本地数据文件 | Local Data Files | Diagnostics section |
| 重新检查 | Recheck | Diagnostics toolbar action |
| 拷贝诊断摘要 | Copy Diagnostics | Diagnostics toolbar action |
| 已拷贝 | Copied | Diagnostics copied confirmation |
| 正常 | OK | Diagnostics source status |
| 刷新中 | Refreshing | Diagnostics source status |
| 未加载 | Not Loaded | Diagnostics source status |
| 缺失 | Missing | Diagnostics local file status |
| 存在 | Present | Diagnostics local file status |

## Settings — 设置

| 中文 | English | Context |
| --- | --- | --- |
| 数据来源 | Data Sources | Settings section |
| 已连接 | Connected | Data source status |
| 未安装 | Not Installed | Data source and diagnostics status |
| 已关闭 | Off | Data source, sync and diagnostics status |
| 显示与菜单栏 | Appearance & Menu Bar | Settings section |
| 显示方向 | Display | Segmented picker label |
| 剩余 | Remaining | Display mode option |
| 已用 | Used | Display mode option |
| 菜单栏样式 | Menu Bar Style | Style picker label |
| 三色圆环 | Three-Color Rings | Menu bar style option |
| 圆环内数字 | Numbers in Rings | Menu bar style option |
| 双层圆环 | Dual Rings | Menu bar style option |
| 图标与今日 token | Logo & Tokens | Menu bar style option |
| 菜单栏关注的账号 | Menu Bar Accounts | Starred accounts section |
| 容量倍数 | Capacity Multiplier | Per-account multiplier menu |
| 容量 ×%g | Capacity ×%g | Quota row hover card |
| 按套餐自动 | Auto by Plan | Capacity multiplier default option |
| 在用 | Active | Active account badge |
| 不参与 | Excluded | Account ineligible for menu bar focus |
| 默认规则 | Default Rules | Starred account rule indicator |
| 自定义星标 | Custom Stars | Starred account rule indicator |
| 恢复默认规则 | Reset to Default | Reset starred accounts button |
| 后台刷新间隔 | Refresh Interval | Polling intervals section |
| 工具路径 | Tool Paths | Custom CLI paths section |
| 清除 | Clear | Clear custom path button |
| 重新探测 | Redetect | Redetect CLI path button |
| 未检测到 | Not Detected | Missing tool placeholder |
| 语言 | Language | Language picker row |
| 跟随系统 | System | System language option |
| English | English | Always shown in English |
| 简体中文 | 简体中文 | Always shown in Simplified Chinese |
| 开机启动 | Open at Login | Launch at login toggle |
| 同步到 iPhone | Sync to iPhone | CloudKit sync section |
| 自动同步 | Automatic Sync | CloudKit sync toggle |
| 删除此 Mac 的云端快照… | Delete This Mac’s iCloud Snapshot… | Current Mac only |
| 停用同步并删除 | Turn Off Sync and Delete | Confirm cloud snapshot removal |
| 已同步 · %@ | Synced · %@ | Sync status with relative age |
| 等待同步 | Waiting to Sync | Sync status before first publish |
| 未登录 iCloud | Not Signed In to iCloud | Sync and iPhone status |
| 本地构建，无法同步 | Local build, sync unavailable | Ineligible build sync status |
| 更新 | Updates | Updater section |
| 当前版本 | Current Version | Version row |
| 自动检查更新 | Automatically Check for Updates | Updater toggle |
| 自动安装更新 | Automatically Install Updates | Updater toggle |
| 检查更新 | Check for Updates | Manual update check button |
| 本地构建 | Local Build | Ineligible build update status |
| 已是最新 | Up to Date | Updater status |
| 立即安装 | Install Now | Updater action button |
| 正在下载 | Downloading | Updater progress status |
| 正在安装 | Installing | Updater progress status |

## iPhone — iPhone

| 中文 | English | Context |
| --- | --- | --- |
| 额度 | Quota | Tab bar item and screen title |
| 用量 | Usage | Tab bar item and screen title |
| 设置 | Settings | Tab bar item and screen title |
| 剩余额度 | Remaining Quota | Quota header section |
| 每日活动 | Daily Activity | Usage chart title (calendar mode) |
| 每周趋势 | Weekly Trend | Usage chart title (bar mode) |
| 设备 | Devices | Settings section with watch status and setup |
| 连接指南 | Connection Guide | Mac, iPhone and Apple Watch setup |
| 通用 | General | Live Activities and Language |
| 等待同步 | Waiting for Sync | Live Activities before the first reading |
| 立即同步 | Sync Now | Sync card and empty state button |
| 正在同步 | Syncing | Sync card and empty state progress |
| 已同步 | Synced | Sync status title |
| 尚未同步 | Not Synced | Sync status title |
| 等待 Mac 同步 | Waiting for Mac | Sync status title |
| 请更新 Quota | Update Quota | Newer schema banner and empty state |
| 数据无法读取 | Unable to Read Data | Unreadable payload banner and empty state |
| iCloud 受限 | iCloud Restricted | Restricted iCloud status |
| iCloud 暂不可用 | iCloud Unavailable | Temporary CloudKit error status |
| 语言 | Language | Settings row opening iOS app language settings |
| 还没有同步数据 | No Synced Data | Empty state title |
| 无法连接 iCloud | Unable to Connect to iCloud | CloudKit error status |

## Widgets & Controls — 小组件与控件

| 中文 | English | Context |
| --- | --- | --- |
| 剩余额度 | Remaining Quota | Widget gallery display name |
| 用量趋势 | Usage Trend | Widget gallery display name |
| 用量周期 | Usage Period | Control Center toggle |
| 隐藏小组件数据 | Hide Widget Data | Control Center toggle |
| 查看用量 | View Usage | Control Center button and App Intent |
| 今日用量 | Today's Usage | View Usage Control Center label |
| 今日 Token / 近 7 天 Token | Today's Tokens / 7-Day Tokens | Usage widget title, shortened to Today / 7 Days when space is tight |
| 已隐藏 | Hidden | Hidden widget metrics state |
| 可见 | Visible | Visible widget metrics state |
| Quota 未同步 | Quota Not Synced | Lock Screen widget empty state |
| 未同步 | Not Synced | Home Screen widget empty state |
| 暂无额度窗口 | No Quota Windows | Medium widget empty window list |

## Live Activities — 实时活动

| 中文 | English | Context |
| --- | --- | --- |
| 实时活动 | Live Activity / Live Activities | Feature name / iPhone Settings row |
| 开启 | Start | Start Live Activity button |
| 结束 | End | End Live Activity button |
| 系统设置 | System Settings | Open iOS Settings when disabled |
| 等待更新 | Awaiting Update | Stale Live Activity badge |
| 示例 | Sample | Legacy Live Activity badge during upgrade |
| 结束实时活动 | End Live Activity | Stop button accessibility label and intent |

## Apple Watch — Apple Watch

| 中文 | English | Context |
| --- | --- | --- |
| 额度 | Quota | Watch navigation title |
| 示例 | Sample | Debug watch simulator preview |
| 等待 iPhone 同步 | Waiting for iPhone | Watch empty state title |
| 在 iPhone 打开 Quota | Open Quota on iPhone | Watch empty state subtitle |
| 今日 Token | Today's Tokens | Watch token row when current |
| 上次 Token | Last Day's Tokens | Watch token row from earlier day |
| 请求 | Requests | Watch secondary metrics row |
| 缓存命中 | Cache Hit | Watch secondary metrics row |
