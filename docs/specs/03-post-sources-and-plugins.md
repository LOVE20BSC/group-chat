# 发言来源与插件

群聊可以组合资格来源、禁言来源和发言前后插件。四项地址相互独立，由群聊所有者在激活时选择，并可在激活后替换。Manager 创建的自治群聊使用其固定配置。

## 四项扩展

| 配置 | 行为 | 零地址 |
| --- | --- | --- |
| `scopeSource` | `isSenderAllowed` 返回是否有发言资格 | 不限制资格 |
| `banSource` | `isBanned` 返回是否禁言 | 不设禁言限制 |
| `beforePostPlugin` | 消息写入前检查或执行扩展动作 | 不调用 |
| `afterPostPlugin` | 消息写入并发出事件后执行扩展动作 | 不调用 |

非零地址必须有合约代码，配置写入不验证其完整接口或业务行为。来源和插件应分别实现 [`IPostScopeSource`](../../src/interfaces/sources/IPostScopeSource.sol)、[`IPostBanSource`](../../src/interfaces/sources/IPostBanSource.sol)、[`IBeforePostPlugin`](../../src/interfaces/plugins/IBeforePostPlugin.sol) 和 [`IAfterPostPlugin`](../../src/interfaces/plugins/IAfterPostPlugin.sol)。

普通发言先检查资格，再检查禁言。来源拒绝、调用失败或返回值无法解码均不能使发言通过。群聊自身身份豁免这两项来源检查，插件仍执行。

两种插件都接收发言身份、实际调用地址、正文、提及和引用等消息上下文。发言后插件还接收已生成的消息编号、区块和时间。前置插件失败回滚整次发言，后置插件的捕获失败保留消息。GroupChat 的写入口禁止重入。

## 内置名单来源

| 合约 | 允许或禁言的依据 |
| --- | --- |
| `GroupMemberScope` | 身份在固定 `GroupMember` 的人工成员名单中即可发言 |
| `GroupJoinScopeSource` | 人工成员名单命中，或固定链群行动执行器的 `isGroupMember(groupId, senderId)` 为真，即可发言 |
| `AdminBanSource` | 读取固定 `GroupChatBanList` 的人工禁言结果 |

`GroupJoinScopeSource` 使用链群当前参与查询，覆盖该执行器中同一链群的多项行动。成员退出与该链群相关的全部行动后，参与分支才不再提供资格。永久首次归属本身不提供这一资格。

自治群聊的 Manager 自身实现资格来源，具体规则见[自治群聊 Manager](04-autonomous-chat-managers.md)。治理禁言由独立的 [`GovVotedBanSource`](05-gov-voted-ban-source.md) 提供。

## 来源状态的保留

名单和治理投票保存在相应来源合约中。群聊切换来源不会迁移、合并或删除各来源已有状态。发言只读取当前配置的来源。
