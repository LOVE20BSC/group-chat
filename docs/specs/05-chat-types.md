# Chat 类型与资格

## 内置 Manager

群聊提供四个内置 Manager 和 owner 管理型链群。业务身份统一使用 `memberId`，下表的 scope 资格在查询时实时计算。实际发言须同时满足发言入口的校验和规则槽位约束。见 [发言](03-posting.md) 与 [规则槽位](02-rules.md)。

| Chat 类型 | Manager | 资格 |
| --- | --- | --- |
| 代币社区主群 | `TokenMainManager`（`tm`） | 成员 NFT 当前持有地址的社区代币余额大于零，或成员在该社区的当前治理权大于零 |
| 代币治理群 | `TokenGovManager`（`tg`） | 成员在该社区的当前治理权大于零 |
| 链群行动主群 | `GroupActionMainManager`（`am`） | 最近 `RECENT_ROUNDS` 轮给该行动投过票，或当前参与该 GroupAction |
| 链群行动治理群 | `GroupActionGovManager`（`ag`） | 最近 `RECENT_ROUNDS` 轮给该行动投过票 |
| owner 管理型链群 | 无 Manager | 由链群 owner 配置的 `scopeSource` 决定，零地址为开放，可选择成员名单或成员名单与具体 GroupAction 归属的组合 |

社区治理群与社区主群的治理权均由 `Stake.govPower(tokenAddress, currentPhase(), memberId)` 读取。社区主群还允许持币余额大于零的成员通过 scope。

## 链群行动资格

两个行动 Manager 的资格都限于其自身绑定的 GroupAction Executor 与已激活行动。每个行动可分别在 `am` 与 `ag` 中激活。具体激活条件见 [GroupAction Manager 绑定](06-manager.md#groupaction-manager-绑定)。

行动主群的当前参与分支在 `currentPhase() >= 2` 后读取绑定 Executor 的 `currentJoinRound()`，并查询该加入轮的 `joinInfo(tokenAddress, round, actionId, memberId)`。`groupId`、`ownAmount` 或 `providerAmount` 任一非零即满足。仅使用 Provider 额度的成员也符合参与资格。加入轮尚未开放时，当前参与分支返回 false。行动主群仍可凭近期投票满足 scope，行动治理群的 scope 始终只判断近期投票。对应实现见 [`GroupActionMainManager.sol`](../../src/managers/GroupActionMainManager.sol) 与 [`GroupActionGovManager.sol`](../../src/managers/GroupActionGovManager.sol)。

部署要求 `RECENT_ROUNDS > 0`。已开始治理轮时，两个行动 Manager 都从其 `VOTE_ADDRESS` 对应的 `currentRound()` 起，向前逐轮读取 `voteAmountByMemberIdByProposalId`，最多检查 `RECENT_ROUNDS` 轮并在 Round 1 停止。任一轮对该行动的实际票数为正即可满足近期投票资格。黑名单权重的取值窗口见本页 [黑名单](#黑名单)。

## owner 管理型链群

`GroupMemberScope` 只检查成员名单。`GroupJoinScopeSource` 同时绑定 `GroupMember` 与具体 `GroupActionExecutor`，成员名单命中或 `IGroupActionIndexes.isGroupMember(groupId, memberId)` 命中任一即可。最后一个 GroupAction 归属退出后，归属分支才返回 false。

GroupService Proposal 的 owner、验证者、合伙人和 Provider 等服务奖励领取角色本身不产生群聊资格。成员须按所在 Chat 的 scope 规则满足相应发言资格。

## 黑名单

人工黑名单由链群 owner 或有效管理员维护。治理黑名单由 `GovVotedBanSource` 按成员身份的权重和支持方向结算。两种名单独立存储，目标 `targetSenderId` 只要求非零。人工名单及其 operator 状态、治理封禁票及已结算名单均跨 NFT 转移保留。

四个 Manager 都实现 `IBanVoteWeightSource`：

| Manager | `voteWeight(groupId, voterId)` | `totalVoteWeight(groupId)` |
| --- | --- | --- |
| `TokenMainManager` | 所属社区当前治理权 | 当前轮社区总治理权 |
| `TokenGovManager` | 所属社区当前治理权 | 当前轮社区总治理权 |
| `GroupActionMainManager` | 成员当前轮实际投给该行动的票数 | 当前轮社区总治理权 |
| `GroupActionGovManager` | 成员当前轮实际投给该行动的票数 | 当前轮社区总治理权 |

社区 Manager 的封禁票权重由 Stake 的当前治理权提供。行动 Manager 读取 `Vote.voteAmountByMemberIdByProposalId(tokenAddress, Vote.currentRound(), voterId, actionId)`，仅计入当前治理轮投给绑定行动的实际票数。四个 Manager 的分母均为 `Stake.totalGovPower(tokenAddress, currentPhase())`，与 `RECENT_ROUNDS` 无关。发言资格与封禁票权重可能不同。实现见 [`TokenScopeManagerBase.sol`](../../src/managers/TokenScopeManagerBase.sol)、[`GroupActionChatManagerBase.sol`](../../src/managers/GroupActionChatManagerBase.sol) 与 [`TokenManagerBase.sol`](../../src/managers/TokenManagerBase.sol)。

`GovVotedBanSource` 结算时以链群 NFT 当前持有人作为权重源，通过 `IBanVoteWeightSource` 查询。总权重为零时不满足封禁条件。支持权重须严格大于反对权重乘以 `MIN_SUPPORT_TO_OPPOSE_MULTIPLIER`，且满足 `supportWeight × PRECISION >= totalVoteWeight × BAN_THRESHOLD_RATIO`。`PRECISION = 1e18`。倍率与阈值比率在构造时固定，部署要求倍率为正、比率不超过 `PRECISION`。开发网络配置的倍率为 `10`，阈值为 `3e15`（`0.3%`）。见 [anvil 开发配置](../../script/network/anvil31337_dev/group-chat.params)。

- `voteByTargetSenderId` 与 `clearVoteByTargetSenderId` 仅由 voterId 当前持有人调用。新投票或改票读取当前权重，权重为零时回滚 `ZeroVoteWeight`，方向与已结算权重均相同的投票回滚 `VoteUnchanged`。
- 任意地址可以调用 `refreshVoteByTargetSenderId` 刷新已有投票。权重降为零时清除该票，方向保持原值的其他刷新按新权重结算。撤票、刷新缺失的票时回滚 `VoteNotFound`。
- 每次结算读取权重源提供的当前社区总权重，并按 `settledWeight` 汇总已保存的支持与反对权重。同值刷新也重新判定封禁阈值。查询直接返回已结算权重与名单。轮次切换或权重变化后，通过刷新受影响的已有投票使结算反映新权重。

规则实现见 [`GovVotedBanSource.sol`](../../src/sources/ban/GovVotedBanSource.sol)。

列表与查询接口见 [`IGroupChatBanList.sol`](../../src/interfaces/IGroupChatBanList.sol) 与 [`IGovVotedBanSource.sol`](../../src/interfaces/sources/ban/IGovVotedBanSource.sol)。
