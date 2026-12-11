# 生命周期与权限

## 激活与配置

GroupChat 提供 `activateChat` 和五个配置 setter。仅 groupId 当前 owner 可首次激活。NFT 必须存在，Chat 尚未激活，非零规则地址必须有代码。托管链群的规则槽位由 Manager 的固定配置决定，部署前须核对各非零 source 与插件所实现的接口，`scopeSource` 由 Manager 自身实现。激活永久记录首次 owner、区块和时间，默认允许发言并加入可发现链群列表。需要暂停时由 owner 在激活后关闭发言。激活入口先校验已激活状态，再校验规则地址代码，因此重复激活回滚 `ChatAlreadyActivated`。激活事件 `GroupChatActivated` 携带初始五项配置，四个地址槽位的零地址语义见 [规则槽位](02-rules.md)。

激活后，仅链群 owner 可更新发言开关和四个槽位。配置写入口先完成鉴权（含链群存在性），再校验已激活。入口的 `operatorId` 必须等于 `groupId`，否则回滚 `NotGroupOperator(groupId, operatorId)`，该参数同时用于事件。相同配置重复设置在校验通过后无操作返回。地址槽位先检查非零地址有代码，再判断相同值，因此已无代码的地址仍触发 `SourceNotContract` 或 `PluginNotContract`。每次变更发对应 `*Changed` 事件，地址槽位的事件包含旧值。托管链群的五项配置在激活后固定，Manager 没有配置转发入口。见 [Manager](06-manager.md)。

## 身份代理

代表 MemberNFT 身份执行发言、管理和黑名单投票时，必须由对应 NFT 当前持有人调用。任何地址均可刷新已有治理黑名单投票。身份代理由持有 MemberNFT 的上层托管合约实现，代理规则作用于整个身份。相关架构取舍见 [ADR-005](https://github.com/LOVE20BSC/matt-gov/blob/main/docs/adr/005-remove-group-chat-delegation.md)。

## 权限范围

| 操作 | 允许身份 |
| --- | --- |
| 激活 Chat | 链群 owner |
| 发言开关、四个槽位 | 链群 owner（`operatorId` 必须等于 `groupId`） |
| 授予/撤销管理员 | 链群 owner（`operatorId` 必须等于 `groupId`） |
| 成员名单、人工黑名单 | 链群 owner 或有效 admin |
| 治理黑名单投票、撤票 | voterId 的当前持有人，投票须满足权重条件 |
| 刷新已有治理黑名单投票 | 任意地址 |
| 发言 | 始终校验调用者持有显式 senderId |
| scope/ban 豁免 | 发言身份为链群本身（`senderId == groupId`） |
| `mentionAll` | 发言身份为链群本身或有效 admin |
| Core 质押、投票、铸造、发射、Action 验证 | 群聊权限不产生任何授权 |

管理员资格按链群 NFT 与 admin NFT 的 owner 快照判定，转移后失效，转回后恢复。管理操作显式提供 `operatorId`/`adminId`。

验收见 [群聊验收](08-testing.md)。
