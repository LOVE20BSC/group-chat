# 发言来源与插件

来源合约（Source）分别判断成员是否具备发言资格、是否已被禁言。插件（Plugin）在消息写入前后执行扩展操作。四项地址可以独立设置。自管群聊的所有者可在激活后替换这些地址，自治群聊使用 Manager 的固定配置。

## 一次发言会调用哪些接口

下图展示四项扩展都已配置时，普通成员成功发言的调用顺序。

```mermaid
sequenceDiagram
    participant Chat as GroupChat
    participant Scope as 资格来源
    participant Ban as 禁言来源
    participant Before as 发言前插件
    participant After as 发言后插件
    Chat->>Scope: isSenderAllowed
    Scope-->>Chat: 有资格
    Chat->>Ban: isBanned
    Ban-->>Chat: 未禁言
    Chat->>Before: beforePost
    Before-->>Chat: 执行成功
    Chat->>Chat: 写入消息和索引，发出事件
    Chat->>After: afterPost
```

非零地址必须有合约代码，配置时不检查合约是否完整实现了对应接口。

| 配置 | 合约须实现的接口 | 调用与结果 | 零地址 |
| --- | --- | --- | --- |
| `scopeSource` | [`IPostScopeSource`](../../src/interfaces/sources/IPostScopeSource.sol) | `isSenderAllowed` 返回真才有发言资格 | 不限制资格 |
| `banSource` | [`IPostBanSource`](../../src/interfaces/sources/IPostBanSource.sol) | `isBanned` 返回真则禁止发言 | 不检查禁言 |
| `beforePostPlugin` | [`IBeforePostPlugin`](../../src/interfaces/plugins/IBeforePostPlugin.sol) | `beforePost` 执行失败，整次发言回滚 | 跳过 |
| `afterPostPlugin` | [`IAfterPostPlugin`](../../src/interfaces/plugins/IAfterPostPlugin.sol) | `afterPost` 执行失败，`GroupChat` 捕获错误后保留消息并发出 `AfterPostPluginFailed` 事件 | 跳过 |

普通发言先检查资格，再检查禁言。来源拒绝、调用失败或返回值无法解码均不能使发言通过。群聊自身身份豁免这两项来源检查，插件仍执行。

两种插件都接收群聊编号、发言身份、实际调用地址、正文、提及列表、全体提及标志和引用。发言后插件还接收消息编号、区块和时间。`GroupChat` 的写入口禁止重入。完整写入流程见[群聊核心](01-group-chat.md)。

## 内置名单来源

| 合约 | 查询依据 |
| --- | --- |
| `GroupMemberScopeSource` | 身份在 `GroupMember` 的人工成员名单中即通过资格检查 |
| `GroupJoinScopeSource` | 先查人工成员名单。未在名单中时，固定链群行动执行器的 `isGroupMember(groupId, senderId)` 返回真也通过资格检查 |
| `AdminBanSource` | 读取 `GroupChatBanList` 的人工禁言结果 |

`GroupJoinScopeSource` 关注成员是否仍在**该链群**参与任一行动。只有退出该执行器下这个链群的全部行动后，成员才失去这项资格。仅有首次归属记录不足以通过检查。行动主群的 Manager 则用 `isJoined` 判断成员是否正在参与**指定行动**。

## 自治群聊的接口分工

四类[自治群聊管理合约](04-autonomous-chat-managers.md)都实现 [`IManagerBase`](../../src/interfaces/managers/IManagerBase.sol)，同一合约接受两种查询。

- `GroupChat` 通过 `IPostScopeSource` 向 Manager 查询发言资格。
- 配置[治理禁言](05-gov-voted-ban-source.md)时，`GovVotedBanSource` 实现 `IPostBanSource`，向 `GroupChat` 提供禁言结果。处理投票、撤票或刷新时，它通过 [`IBanVoteWeightSource`](../../src/interfaces/sources/ban/IBanVoteWeightSource.sol) 向持有群聊 NFT 的 Manager 查询权重。

## 来源状态的保留

名单和治理投票保存在相应来源合约中。群聊切换来源不会迁移、合并或删除各来源已有状态。发言只读取当前配置的来源。
