# 规则槽位

| 槽位 | 职责 | 零地址语义 |
| --- | --- | --- |
| `scopeSource` | 发言资格 | 默认开放 |
| `banSource` | 黑名单拒绝 | 无黑名单 |
| `beforePostPlugin` | 写入前校验 | 未挂载 |
| `afterPostPlugin` | 写入后通知或索引扩展 | 未挂载 |

## 顺序与例外

```text
核心身份和内容校验 -> owner 资格绕过判断
-> scopeSource -> banSource -> beforePostPlugin
-> 写入消息 -> 消息/提及事件 -> afterPostPlugin
```

只有 `senderId == groupId` 可跳过 scope/ban；sender 存在及调用者持有的鉴权、链群存在、群聊激活、发言开关的校验仍必须执行。

sender 为链群本身（`senderId == groupId`）或有效 admin 可 `mentionAll`；admin 不因此绕过 scope/ban。插件失败处理见 [发言](03-posting.md#消息与插件)。source 调用成功但返回数据不可解码时，ABI 解码错误（空 revert，无 selector）直接在 GroupChat 内冒泡，不保证归一为 `ScopeSourceFailed` / `BanSourceFailed`。

## 标准接口

规则槽位接口见 [`IPostScopeSource.sol`](../../src/interfaces/sources/IPostScopeSource.sol)、[`IPostBanSource.sol`](../../src/interfaces/sources/IPostBanSource.sol)、[`IBeforePostPlugin.sol`](../../src/interfaces/plugins/IBeforePostPlugin.sol) 与 [`IAfterPostPlugin.sol`](../../src/interfaces/plugins/IAfterPostPlugin.sol)。

Scope source 的谓词是 `isSenderAllowed(groupId, senderId) returns (bool)`，不是 `canPost`——后者只属于 [`IGroupChat`](03-posting.md#预检查) 的高层预检查，返回 `(bool allowed, PostRejectionReason reason)`。两族不同名，避免同 selector 的两种返回形态被按错 ABI 静态调用。
