# 发言来源与插件

发言资格来源、禁言来源、发言前插件和发言后插件可独立配置。自管群聊的所有者可在激活后更换配置，共治群聊使用 Manager 的固定配置。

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

任一来源调用失败或返回值无法解码时，发言失败。群聊自身身份免于两项来源检查，插件仍执行。

两种插件都接收群聊编号、发言身份、实际调用地址、正文、提及列表、全体提及标志和引用。发言后插件还接收消息编号、区块和时间。`GroupChat` 的写入口禁止重入。完整写入流程见[群聊核心](01-group-chat.md)。

## 内置名单来源

| 合约 | 查询依据 |
| --- | --- |
| `GroupMemberScopeSource` | 身份在 `GroupMember` 的人工成员名单中即通过资格检查 |
| `GroupJoinScopeSource` | 人工名单内直接通过，否则查绑定执行器的 `isGroupMember(groupId, senderId)` |
| `AdminBanSource` | 读取 `GroupChatBanList` 的人工禁言结果 |

绑定的 `GroupActionExecutor` 将 `isGroupMember` 查询交给部署时指定的 [GroupJoin](https://github.com/LOVE20BSC/action/blob/main/docs/specs/07-group-join.md#参与名单查询)。只要成员当前通过该链群参加至少一项行动，即使该行动属于另一个社区或由共享同一 `GroupJoin` 的另一执行器管理，也能通过资格检查。仅有永久上游关系不算参与。[行动主群](04-autonomous-chat-managers.md)用 `isJoined` 查**指定行动**的当前参与。

## 共治群聊的接口分工

四类[共治群聊管理合约](04-autonomous-chat-managers.md)都实现 [`IManagerBase`](../../src/interfaces/managers/IManagerBase.sol)。`GroupChat` 通过 `IPostScopeSource` 向 Manager 查询发言资格，[治理禁言合约](05-gov-voted-ban-source.md)通过 [`IBanVoteWeightSource`](../../src/interfaces/sources/ban/IBanVoteWeightSource.sol) 向它查询投票权重。

## 来源状态的保留

名单和治理投票保存在相应来源合约中。群聊切换来源不会迁移、合并或删除各来源已有状态。发言只读取当前配置的来源。
