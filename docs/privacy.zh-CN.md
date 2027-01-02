# 隐私政策

生效日期为 2026 年 12 月 20 日，更新于 2027 年 1 月 2 日。本政策适用于 Mac、iPhone 和 Apple Watch 上的 Quota 及其小组件。

## 摘要

Quota 没有服务器，也没有统计分析。开发者收不到你的任何数据。

## Quota for Mac

- Quota 以只读方式打开本机用量文件和数据库，自己的缓存只存在你的 Mac 上。[数据来源](data-sources.md)（英文）列出了每个工具的路径和读取字段。
- Claude Code、Claude Desktop、Pi 和 VS Code 的用量记录可能和对话保存在同一文件中。Quota 只解析计量和来源信息，用于去重的标识仅临时保存在内存中。Quota 不保留提示词、回复、代码或工具参数。查询 OpenCode 和 CC Switch 数据库时只提取计量所需的字段。你可以在设置中关闭任一来源。
- 启用 Claude Code 后，Quota 还会读取本机 Claude Code 历史和可选的 claude-mem 数据库中的时间戳，统计活跃天数。日期只保留在 Mac 内存中，不参与同步。Quota 不解析这两个来源中的提示词。
- 邮箱、API key 和本地路径在显示或缓存之前就会被脱敏或去掉。
- 只有需要按外币标价补算模型费用时，Quota 才会按需下载[欧洲央行每日参考汇率](https://www.ecb.europa.eu/stats/policy_and_exchange_rates/euro_reference_exchange_rates/html/index.en.html)。所有币种使用同一张公开汇率表。欧洲央行可以看到连接的 IP 地址和请求时间。Quota 不发送 Cookie、登录凭据、币种选择、模型名、Token 数或账号数据。本机汇率缓存只保存公开汇率、汇率日期和查询时间。iPhone 和 Apple Watch 沿用已有摘要中的美元估算。
- 内置更新器向 GitHub Releases 上的 `yuhanwang14/Quota` 发送只读 HTTPS 请求来检查新版本。这些请求不带 cookie，也不带任何用量数据。你可以在设置里关闭自动检查。
- 打开 iPhone 同步后，Quota 会在 Mac 所登录 Apple 账号的 CloudKit 私有数据库里写入一条摘要记录。各设备的字段见[同步数据清单](companion-data.md)（英文），包括脱敏的账号名、套餐名、额度百分比和重置时间，以及按天和按模型统计的 token 数和 API 等价费用估算。有相应数据时，摘要还包含服务标识、账户余额和币种、剩余点数、到期时间，以及[按模型系列汇总的 Token 数](adr/0031-model-family-usage.md)（英文）。图标随应用安装。各类数据详见[按服务查看额度](quota-services.md)（英文）。CloudKit 在上传前就在 Mac 上用你 iCloud 钥匙串里的密钥加密摘要。在「设置 → 同步到 iPhone」里可以关闭同步或删除这条记录。

## 本地千问用量

如果 Mac 上有受支持的 Splash 安装，Quota 会检查本地模型配置和文件信息，从完成日志中读取用量，在本机缓存数字和文件位置标记。启用同步后，模型名和用量随其他模型一起汇总。摘要不含提示词、回复、工具内容或文件路径。Quota 不会控制推理服务。删除这台 Mac 的 iCloud 数据时，也会清除 1.5.0 版可能留下的控制记录。

## Quota iPhone 应用和小组件

- 应用从你自己的 CloudKit 私有数据库读取摘要，并在 iPhone 上的应用共享容器里保存一份副本，供小组件显示。
- 应用不收集任何数据，不包含第三方代码，也不使用任何跟踪或广告标识符。
- 删除应用会同时删除本地副本。iCloud 里的记录会一直保留，直到你在 Mac 上删除它，或在任一设备的 iCloud 设置里移除 Quota 的数据。

## Apple Watch

iPhone 通过 WatchConnectivity 向配对的手表传送摘要，包括额度、当日用量、费用估算、前五名模型的名称和用量、其余模型的汇总、按模型系列统计的 Token 数、更新时间、Mac 时区和语言。摘要不包含账号名和历史记录。手表收到手机发来的更新或清除指令前，可能仍显示上次的读数。

## Apple 服务

iCloud 和 CloudKit 由 Apple 运营，适用 [Apple 隐私政策](https://www.apple.com/legal/privacy/)。开发者无法读取你的私有数据库。

## 儿童

Quota 是面向开发者的工具，不以儿童为对象。

## 变更与联系

本政策的变更会发布在这个文件里，并更新生效日期。有问题请到 [GitHub Issues](https://github.com/yuhanwang14/Quota/issues)。
