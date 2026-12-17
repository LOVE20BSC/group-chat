# Group Chat 开发规格

本目录规定群聊身份、管理权限、消息、发言规则和去中心化自治群聊的外部行为。社区成员可从[公开群聊说明](https://github.com/LOVE20BSC/docs/blob/main/extensions/group-chat/index.md)开始阅读。构建、测试和部署入口见[仓库首页](../../README.md)。

## 阅读顺序

| 文档 | 说明 |
| --- | --- |
| [00 群聊模型](00-chat-model.md) | 身份、两种管理方式及合约关系图 |
| [01 群聊核心](01-group-chat.md) | 激活、配置、发言、历史记录与查询 |
| [02 权限与名单](02-group-permissions.md) | 所有者、管理员、人工成员和人工禁言 |
| [03 发言来源与插件](03-post-sources-and-plugins.md) | 发言时序图、扩展接口和内置来源 |
| [04 自治群聊管理](04-autonomous-chat-managers.md) | 四类自治群聊的创建、资格、权重与依赖 |
| [05 治理禁言](05-gov-voted-ban-source.md) | 支持与反对投票、禁言门槛、撤票和刷新 |

## 按合约查找

| 合约 | 对应规格 |
| --- | --- |
| `GroupChat` | [01 群聊核心](01-group-chat.md) |
| `GroupAdmin`、`GroupMember`、`GroupChatBanList` | [02 权限与名单](02-group-permissions.md) |
| `GroupMemberScopeSource`、`GroupJoinScopeSource`、`AdminBanSource` | [03 发言来源与插件](03-post-sources-and-plugins.md) |
| `TokenMainManager`、`TokenGovManager`、`GroupActionMainManager`、`GroupActionGovManager` | [04 自治群聊管理](04-autonomous-chat-managers.md) |
| `ManagerBase`、`TokenManagerBase`、`TokenScopeManagerBase`、`GroupActionChatManagerBase` | [04 自治群聊管理](04-autonomous-chat-managers.md) |
| `GovVotedBanSource` | [05 治理禁言](05-gov-voted-ban-source.md) |

函数、数据结构、事件和错误的精确声明见[合约接口](../../src/interfaces/README.md)。具体场景见[测试用例](../../test/)，部署前后的检查见[部署说明](../../script/deploy/README.md)。
