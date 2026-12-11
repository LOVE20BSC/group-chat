# Group Chat 范围与身份

Group Chat 提供公开链上群聊，保存配置、消息和查询索引，维护成员、管理员及黑名单。消息公开可读，规则槽位约束发言。治理质押、Proposal、行动资产、行动验证与发射由 Core 和 Action 管理，Group Chat 通过只读接口获取发言资格与治理黑名单权重。群聊范围限于公开链上消息，不提供 P2P、私聊或阅读权限。

Group Chat 使用 Core 的 MemberNFT 身份。托管群由四个 typed Manager 分别管理社区主群（`tm`）、社区治理群（`tg`）、行动主群（`am`）和行动治理群（`ag`）。两个行动 Manager 各自绑定一个 GroupAction Executor，按 Proposal 的直接 Executor 绑定判断行动归属。具体资格和绑定见 [Chat 类型与资格](05-chat-types.md) 与 [Manager](06-manager.md)。

固定地址、接口关系和构造期静态参数由部署脚本在广播前校验；运行期业务条件由合约检查。

## 身份

每个 MemberNFT 最多激活一个 Chat。链群主体为 `groupId`，发言主体为 `senderId`，两者可以不同。成员、管理员、被提及者、黑名单目标和黑名单投票者均用 memberId。

代表身份执行发言、管理或投票时校验相应 NFT 的当前持有人。调用方显式提供 `senderId`、`operatorId` 或 `voterId`。NFT 转移不改写历史消息或身份关系，管理员有效性由链群与管理员 NFT 的授权时 owner 快照决定。见 [权限](01-lifecycle.md#权限范围)。

## 数据对象

公开查询使用 `ChatInfo`、`Message` 和 `RoundSpan`：

| 对象 | 字段 |
| --- | --- |
| ChatInfo | groupId、owner、activated、postingAllowed、scopeSource、banSource、beforePostPlugin、afterPostPlugin、firstActivatedOwner、firstActivatedBlockNumber、firstActivatedTimestamp |
| Message | groupId、senderId、senderAddress、round、messageId、content、blockNumber、timestamp、mentionedSenderIds、mentionAll、quotedMessageId |
| RoundSpan | round、startMessageId、endMessageId、messageCount |

owner 实时读取，senderAddress 记录发言时的调用地址，仅作审计。消息在每个 Chat 内从 1 连续编号，只追加不改删，Round 在发言时固定记录。

消息、配置与 Round 查询见 [查询](04-query.md)。
