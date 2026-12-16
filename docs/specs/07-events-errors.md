# Group Chat 事件、错误与安全

## Manager 事件

| 事件 | 内容 |
| --- | --- |
| `TokenGroupActivated` | Token Manager 创建并激活社区群，`tokenAddress`、`groupId`、`operator` 为 indexed 字段 |
| `GroupActionChatActivated` | GroupAction Manager 创建并激活行动群，`tokenAddress`、`actionId`、`groupId` 为 indexed 字段，`operator` 在 payload |

同类 Manager 共用事件声明。索引器通过发射合约及其 `TYPE_CODE()` 区分 `tm`、`tg`、`am`、`ag`。Manager 铸造链群身份、写入映射、激活 GroupChat 后发出相应链路事件。事件声明见 [`ITokenScopeManagerBase.sol`](../../src/interfaces/managers/ITokenScopeManagerBase.sol) 与 [`IGroupActionChatManager.sol`](../../src/interfaces/managers/IGroupActionChatManager.sol)。

## 配置与消息事件

- `GroupChatActivated` 记录首次激活的五个配置字段：`postingAllowed`、`scopeSource`、`banSource`、`beforePostPlugin`、`afterPostPlugin`。
- `PostingAllowedChanged` 记录变更后的发言开关，四个地址槽位的 `*Changed` 事件记录新旧地址。
- `MessagePosted` 记录 `groupId`、`messageId`、`senderId`、调用地址、Round、正文、引用、mention-all 标志及提及总数 `mentionedSenderCount`。
- `SenderMentioned` 每条提及一条，紧跟对应 `MessagePosted` 并按入参顺序发出。
- `AfterPostPluginFailed` 记录捕获到的 after 插件失败。参见 [消息与插件](03-posting.md#消息与插件)。

完整事件声明见 [`IGroupChat.sol`](../../src/interfaces/IGroupChat.sol)。

## 成员与黑名单事件

- `AdminChanged`、`MemberStatusChanged` 分别记录管理员与成员名单的实际新增或移除及操作人；重复写入不改变名单时不发事件。
- `AdminSenderBanChanged` 记录人工黑名单。
- `SenderBanVoteCast` 记录新增、改票与正权重变化后的支持方向和已结算权重。`SenderBanVoteCleared` 记录撤票或刷新归零前的支持方向与已结算权重。两个事件都提供结算后的支持、反对权重总量。
- `GovSenderBanChanged` 仅在阈值结算使黑名单成员状态发生变化时发出，携带本次结算的总权重、支持权重和反对权重。如同时存在投票变化事件，名单变化事件随后发出。

人工名单与治理名单独立维护。治理封禁的索引按 `groupId`、目标及 `voterId` 折叠。完整事件声明见 [`IGroupAdmin.sol`](../../src/interfaces/IGroupAdmin.sol)、[`IGroupMember.sol`](../../src/interfaces/IGroupMember.sol)、[`IGroupChatBanList.sol`](../../src/interfaces/IGroupChatBanList.sol) 与 [`IGovVotedBanSource.sol`](../../src/interfaces/sources/ban/IGovVotedBanSource.sol)。

## 错误

| 模块 | 错误声明 |
| --- | --- |
| GroupChat | [`IGroupChatErrors`](../../src/interfaces/IGroupChat.sol) |
| 管理员与成员名单 | [`IGroupAdminErrors`](../../src/interfaces/IGroupAdmin.sol)、[`IGroupMemberErrors`](../../src/interfaces/IGroupMember.sol) |
| 人工黑名单 | [`IGroupChatBanListErrors`](../../src/interfaces/IGroupChatBanList.sol) |
| 治理黑名单 | [`IGovVotedBanSourceErrors`](../../src/interfaces/sources/ban/IGovVotedBanSource.sol) |
| Manager 基座 | [`IManagerBaseErrors`](../../src/interfaces/managers/IManagerBase.sol) |
| GroupAction Manager | [`IGroupActionChatManagerErrors`](../../src/interfaces/managers/IGroupActionChatManager.sol) |

`ActionNotExist` 统一表达各类行动绑定条件不满足。具体条件见 [GroupAction Manager 绑定](06-manager.md#groupaction-manager-绑定)。

各写入口的失败条件与顺序见 [生命周期与权限](01-lifecycle.md)、[发言](03-posting.md)、[黑名单](05-chat-types.md#黑名单) 和 [Manager](06-manager.md)。

## 透传来源

MemberNFT 所有权错误及未专门处理的外部调用错误按各入口透传。GroupChat 对 scope/ban 的调用失败使用 `ScopeSourceFailed` / `BanSourceFailed`，before 插件错误原样回滚，after 插件错误按发言规格捕获。GovVotedBanSource 对权重源调用的 revert 使用 `BanVoteWeightSourceUnavailable`。相关行为与可解码返回值要求见 [规则槽位](02-rules.md) 和 [发言](03-posting.md)。

## 安全

GroupChat 的激活、五个配置 setter 和 `post` 共享重入锁。消息只追加，GroupChat 写入口均校验相应的 MemberNFT 身份。Manager 持有自己铸造的链群 NFT，规则地址与依赖在构造时固定。跨协议资产与治理状态由 Core 和 Action 管理。
