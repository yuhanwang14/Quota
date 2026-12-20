# 隐私政策

生效日期为 2026 年 12 月 20 日。本政策适用于 Mac、iPhone 和 Apple Watch 上的 Quota 及其小组件。

## 摘要

Quota 没有服务器，也没有统计分析。开发者收不到你的任何数据。

## Quota for Mac

- Quota 从你 Mac 上安装的工具读取用量和额度信息，例如 opencodex、Antigravity、Codex、Claude Code 和 Grok Build。它以只读方式打开这些工具的文件和数据库，自己的缓存也只存在你的 Mac 上。
- 邮箱、API key 和本地路径在显示或缓存之前就会被脱敏或去掉。
- 内置更新器向 GitHub Releases 上的 `yuhanwang14/Quota` 发送只读 HTTPS 请求来检查新版本。这些请求不带 cookie，也不带任何用量数据。你可以在设置里关闭自动检查。
- 打开 iPhone 同步后，Quota 会在 Mac 所登录 Apple 账号的 CloudKit 私有数据库里写入一条摘要记录。摘要的基本字段见 [ADR 0022](adr/0022-iphone-companion-cloudkit.md)（英文），包括脱敏的账号名、套餐名、额度百分比和重置时间，以及按天和按模型统计的 token 数和 API 等价费用估算。CloudKit 在上传前就在 Mac 上用你 iCloud 钥匙串里的密钥加密摘要。在「设置 → 同步到 iPhone」里可以关闭同步或删除这条记录。

## 可选的本地千问服务

如果 Mac 上装有受支持的千问服务，Quota 会读取服务状态，从 Splash 原生日志统计已完成的请求，并在本机缓存用量数字和文件信息。摘要中不含提示词、回复、工具内容或模型路径。开启同步后，摘要还包含本地服务状态、用量、控制权限、状态版本和最近一次操作结果。配对的手表通过手机接收当天的本地用量和开关状态。

操作 iPhone 或 Apple Watch 上的开关时，iPhone 会把请求写入你 iCloud 私有数据库的独立区域。加密内容包括随机编号、状态版本、时间和开关目标。时间和数据格式版本也会保存在加密字段外。请求一分钟后失效，最后一条记录可能保留到被替换或删除。在 Mac 的「设置 → 同步到 iPhone」里，你可以单独关闭远程控制、保留用量同步，也可以删除这台 Mac 的两条记录。详见 [ADR 0029](adr/0029-local-splash.md)（英文）。

## Quota iPhone 应用和小组件

- 应用从你自己的 CloudKit 私有数据库读取摘要，并在 iPhone 上的应用共享容器里保存一份副本，供小组件显示。
- 应用不收集任何数据，不包含第三方代码，也不使用任何跟踪或广告标识符。
- 删除应用会同时删除本地副本。iCloud 里的记录会一直保留，直到你在 Mac 上删除它，或在任一设备的 iCloud 设置里移除 Quota 的数据。

## Apple Watch

iPhone 通过 WatchConnectivity 向配对的手表传送摘要，包括额度、当日用量、费用估算、前五名模型的名称和用量、其余模型的汇总、更新时间、Mac 时区和语言。摘要不包含账号名和历史记录。手表收到手机发来的更新或清除指令前，可能仍显示上次的读数。

## Apple 服务

iCloud 和 CloudKit 由 Apple 运营，适用 [Apple 隐私政策](https://www.apple.com/legal/privacy/)。开发者无法读取你的私有数据库。

## 儿童

Quota 是面向开发者的工具，不以儿童为对象。

## 变更与联系

本政策的变更会发布在这个文件里，并更新生效日期。有问题请到 [GitHub Issues](https://github.com/yuhanwang14/Quota/issues)。
