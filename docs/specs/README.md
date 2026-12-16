# Group Chat 开发规格

本目录规定群聊身份、管理权限、消息、发言规则和去中心化自治群聊的外部行为。社区成员可从[公开群聊说明](https://github.com/LOVE20BSC/docs/blob/main/extensions/group-chat/index.md)开始阅读。构建、测试和部署入口见[仓库首页](../../README.md)。

## 阅读顺序

| 文档 | 说明 |
| --- | --- |
| [00 群聊模型](00-chat-model.md) | 身份、模块边界和两种管理方式 |
| [01 群聊核心](01-group-chat.md) | 激活、配置、发言、历史记录与查询 |
| [02 权限与名单](02-group-permissions.md) | 所有者、管理员、人工成员和人工禁言 |
| [03 发言来源与插件](03-post-sources-and-plugins.md) | 可替换规则、内置名单来源及插件调用 |
| [04 自治群聊管理](04-autonomous-chat-managers.md) | 四类自治群聊的创建、资格、权重与依赖 |
| [05 治理禁言](05-gov-voted-ban-source.md) | 支持与反对投票、禁言门槛、撤票和刷新 |
| [06 群聊验收](06-testing.md) | 场景、预期结果与测试入口 |

## 按合约查找

| 合约 | 对应规格 |
| --- | --- |
| `GroupChat` | [01 群聊核心](01-group-chat.md) |
| `GroupAdmin`、`GroupMember`、`GroupChatBanList` | [02 权限与名单](02-group-permissions.md) |
| `GroupMemberScope`、`GroupJoinScopeSource`、`AdminBanSource` | [03 发言来源与插件](03-post-sources-and-plugins.md) |
| `TokenMainManager`、`TokenGovManager`、`GroupActionMainManager`、`GroupActionGovManager` | [04 自治群聊管理](04-autonomous-chat-managers.md) |
| `ManagerBase`、`TokenManagerBase`、`TokenScopeManagerBase`、`GroupActionChatManagerBase` | [04 自治群聊管理](04-autonomous-chat-managers.md) |
| `GovVotedBanSource` | [05 治理禁言](05-gov-voted-ban-source.md) |

函数、数据结构、事件和错误的精确声明统一见 [`src/interfaces/`](../../src/interfaces/README.md)。正文规定行为，不另行维护 ABI 清单。

## 本轮整理依据

本轮依据 Group Chat `c4447cda2e1c830d4288069c445b5d200cc83eb0` 的源码、接口、测试及已确认的整体流程重新撰写。整理期间工作区依赖更新为 Action `ebda0c62d172cc71ed8569f81b72cc4c9d690823`，其嵌套 Core 为 `bcce92f957d8bf0bde4bf2c5801dee25644d332f`，已按该依赖组合复核群聊所读取的资格与权重接口并运行测试。后续以本仓实际固定的依赖为准。

整体流程已经设计者确认，本轮模块规格仍待逐篇审阅。当前尚未部署到测试网或正式网。
