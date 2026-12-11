# 发言

## 校验顺序

发言入口接收 `groupId`、`senderId`、`content`、`mentionedSenderIds`、`mentionAll`、`quotedMessageId`。先获取重入锁，再按以下顺序检查：

1. senderId 的 NFT 存在，且调用者为当前 owner（鉴权 modifier；缺失回 `ERC721NonexistentToken(senderId)`，非 owner 回 `NotMemberOwner(senderId)`）。
2. groupId 的 NFT 存在（`GroupNotExist(groupId)`）。
3. Chat 已激活且 `postingAllowed = true`（`ChatNotActivated(groupId)` / `PostingNotAllowed(groupId)`）。
4. content 非空（`ContentEmpty()`），字节数不超过 `MAX_CONTENT_LENGTH`（`ContentTooLong(length, maxLength)`）。
5. 提及数不超过 `MAX_MENTIONED_SENDER_IDS`（`TooManyMentionedSenderIds(length, maxLength)`），每个 NFT 存在（缺失回 `ERC721NonexistentToken(mentionedSenderId)`）且不重复（`DuplicateMemberId(memberId)`）。
6. mentionAll 为 true 时，sender 必须为链群本身或有效 admin（`MentionAllUnauthorized(groupId, senderId)`）。
7. quotedMessageId 为 0 表示无引用；非零必须指向本 Chat 已存在消息（`QuotedMessageNotFound(groupId, quotedMessageId)`）。
8. 轮次已开始（`currentPhase() == 0` 时回 `RoundNotStarted(1, 0)`）。
9. 执行 [规则槽位](02-rules.md#顺序与例外) 的 scope、ban 和插件逻辑：scope 拒绝回 `ScopeRejected(groupId, senderId, source)`，ban 拒绝回 `BanRejected(groupId, senderId, source)`，外部源调用失败回 `ScopeSourceFailed(groupId, source)` / `BanSourceFailed(groupId, source)`。

通过重入检查后，写入口先进行身份鉴权，再检查群聊状态。

## 消息与插件

分配新 messageId，追加消息并更新 sender、mention、mention-all、round 索引，随后发出 `MessagePosted` 与逐条 `SenderMentioned`。提及事件紧跟消息事件，按入参顺序发出。`mentionedSenderCount` 恒等于该消息的提及条数，`hasQuote` 恒等于 `quotedMessageId != 0`，全体提及由 `mentionAll` 标志表示。索引器可由事件直接重建正文、引用和提及列表。正文日志体量随 `content` 线性增长，LOG 数据约 8 gas/byte，4096 字节正文对应约 33k gas 的额外数据费用。

| 失败位置 | 结果 |
| --- | --- |
| beforePostPlugin | 整笔发言回滚 |
| afterPostPlugin | 捕获到的插件错误保留消息与通知事件，并发出 `AfterPostPluginFailed` |

after 插件在消息及通知事件之后调用。`AfterPostPluginFailed` 记录 `groupId`、`messageId`、`round`、`pluginAddress` 以及错误数据的哈希、字节长度与 selector（`errorHash`、`errorLength`、`errorSelector`）。错误数据不足四字节时 selector 为零。捕获及记录错误所需的 Gas 仍受 EVM 约束。`beforePostPlugin` 的 revert 数据原样冒泡，可能不携带自定义 selector。事件声明见 [`IGroupChat.sol`](../../src/interfaces/IGroupChat.sol)。

## 预检查

任何调用方都可调用 `canPost(groupId, senderId)` 查询指定身份的准入条件。实际发言须通过写入口的 NFT 持有人鉴权。

`canPost` 返回 `(bool allowed, PostRejectionReason reason)`。预检查与 `PostRejectionReason` 声明见 [`IGroupChat.sol`](../../src/interfaces/IGroupChat.sol)。

成功返回 `(true, PostRejectionReason.None)`，未通过准入条件时返回 `(false, reason)`。依次检查链群是否存在、是否激活、是否允许发言、sender 是否存在及 scope/ban 规则。轮次状态由 `currentRound()` 单独检查，Phase 为零时 `post` 回滚 `RoundNotStarted(1, 0)`。正文、提及（含 `mentionAll`）、引用、实际调用者的 NFT 所有权和 before 插件均在 `post` 时校验。缺失 senderId 时，预检查在相应判定处返回 `SenderNotExist`，发言入口则按 [校验顺序](#校验顺序) 的身份错误处理。

正文上限 `MAX_CONTENT_LENGTH = 4096` 字节、提及上限 `MAX_MENTIONED_SENDER_IDS = 32` 均为编译期协议常量，用于约束单条消息与提及日志的体量。设计取舍见 [ADR-006](https://github.com/LOVE20BSC/matt-gov/blob/main/docs/adr/006-group-chat-limits-as-protocol-constants.md)。

验收见 [群聊验收](08-testing.md)。
