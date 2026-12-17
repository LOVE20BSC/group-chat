# 自治群聊管理

四类 Manager 为社区或链群行动创建自治群聊。Manager 持有群聊 NFT，并作为发言资格来源和治理禁言投票权重来源。任何地址都可发起创建并支付身份铸造费用，付费不产生个人群聊管理权。

## 群聊对象与发言资格

| Manager | 类型码 | 对应对象 | 普通成员的发言资格 |
| --- | --- | --- | --- |
| `TokenMainManager` | `tm` | 某个 LOVE20 代币对应的社区主群 | 身份当前持有人持有该社区代币，或该身份有当前阶段的治理权 |
| `TokenGovManager` | `tg` | 某个 LOVE20 代币对应的社区治理群 | 该身份有当前阶段的治理权 |
| `GroupActionMainManager` | `am` | 指定社区的一项链群行动主群 | 最近指定轮数内曾向该行动投票，或当前加入轮有参与记录 |
| `GroupActionGovManager` | `ag` | 指定社区的一项链群行动治理群 | 最近指定轮数内曾向该行动投票 |

社区包括首币及子币各自对应的社区。创建时，代币地址须有合约代码，并通过固定 Launch 的 `isLOVE20Token` 识别，无需额外的社群申请或审批。

每个社区 Manager 对同一代币只创建一次群聊。每个行动 Manager 对同一 `(tokenAddress, actionId)` 只创建一次群聊。主群与治理群由不同 Manager 独立创建，行动群聊覆盖整项行动。

### 社区资格

持币条件为身份 NFT 当前持有人地址的社区代币余额大于零。治理权条件为 `Stake.govPower(tokenAddress, currentPhase(), memberId)` 大于零。资格实时读取，身份转移后按新持有人及该身份对应的状态判断。

### 行动资格

两个行动群聊都先检查近期投票。`Vote.currentRound()` 返回 Core 的当前治理轮，编号与当前阶段相同。包括当前治理轮在内，最多回查部署时指定的 `RECENT_ROUNDS` 轮，最早查到第 1 轮。只要该身份在其中一轮实际投给该行动的票数大于零，就具备发言资格。

若没有近期投票，行动治理群的资格检查就此结束。行动主群还会调用该提案执行器的 `isJoined(tokenAddress, actionId, memberId)`。在[链群行动](https://github.com/LOVE20BSC/action/blob/main/docs/specs/05-group-action-executor.md)中，当前加入轮的自有参与量或受资助参与量大于零即可。加入轮尚未开始或参与量已归零时，不满足这项条件。

## 创建与固定配置

创建行动群聊时，除社区识别和对象尚未创建外，还须满足以下条件。

1. 行动编号非零，且不超过该社区已创建提案的总数。
2. 提案采用 `ExecutorMode.Callback`，且其执行器地址有合约代码。

两个行动 Manager 都在激活时通过 `Submit.proposalExecutor(tokenAddress, actionId)` 读取并记录提案的执行器。可通过 `executorByGroupId(groupId)` 查询绑定结果。同一个 Manager 创建的不同群聊可以绑定不同的执行器。

激活时不检查执行器的业务类型、初始化状态或 `isJoined` 接口。若执行器不支持该查询，行动主群中没有近期投票的成员会在调用 `isJoined` 时失败，`GroupChat` 以 `ScopeSourceFailed` 拒绝其发言。行动治理群只查投票，不调用 `isJoined`。

Manager 生成未被占用的身份名称，按 MemberNFT 报价从发起者收取首币铸造费，然后铸造并持有 NFT，记录对象映射并激活群聊。费用为零时无需转账，任一步失败整笔创建回滚。

激活时将资格来源设为 Manager 自身，禁言来源及前后插件使用构造时固定的配置。Manager 没有转出群聊 NFT、修改群聊配置、以群聊身份发言或添加管理员的入口。其 NFT 接收回调仅接受指定 MemberNFT 的新铸造。

## 治理禁言权重

四类 Manager 都实现 [`IBanVoteWeightSource`](../../src/interfaces/sources/ban/IBanVoteWeightSource.sol)。

| Manager 范围 | 成员投票权重 | 总权重 |
| --- | --- | --- |
| 社区主群、社区治理群 | 身份在该社区的当前阶段治理权 | 该社区当前阶段总治理权 |
| 行动主群、行动治理群 | 身份在当前治理轮实际投给该行动的票数 | 该社区当前阶段总治理权 |

近期投票窗口只影响行动群聊发言资格，禁言权重只读取当前轮。未由该 Manager 创建的群聊，资格为否，投票权重和总权重为零。禁言结果的计算与更新见[治理禁言](05-gov-voted-ban-source.md)。

## 依赖与部署条件

公共基座 `ManagerBase` 从 GroupChat 取得 MemberNFT。四类 Manager 均经 MemberNFT 的根代币地址、根代币的 `MINTER()` 及 Mint 的 `VOTE_ADDRESS()` 派生 Vote。

四类 Manager 均从 Vote 读取 Stake，经 Stake 读取 Launch 和 Phase。两个行动 Manager 还从 Vote 读取 Submit。这些依赖在构造时固定，分别由 `ManagerBase`、`TokenManagerBase`、`TokenScopeManagerBase` 和 `GroupActionChatManagerBase` 复用。

标准部署须确认各路径指向同一套 Core，依赖及规则合约接口兼容，`RECENT_ROUNDS > 0`，MemberNFT 名称上限能容纳类型码、分隔符及至少四位后缀。这些属于[部署脚本](../../script/deploy/README.md)的校验条件，合约构造函数未统一检查全部条件。

## 名称与反查

Manager 铸造的名称统一为 `类型码_后缀`：`TYPE_CODE()`、一个下划线和填满 MemberNFT 剩余名称长度的小写十六进制后缀。名称长度等于 `MAX_NAME_LENGTH`。后缀只用于名称去重，不编码代币符号、代币地址或行动编号；最多尝试 8 个候选，全部占用时创建失败。

名称只是展示文本，不承载身份信息。群聊对应的对象只由 Manager 的状态映射给出：社区 Manager 使用 `tokenAddressByGroupId` 与 `groupIdByTokenAddress`，行动 Manager 使用 `actionByGroupId` 与 `groupIdByActionId`。手工铸造的 MemberNFT 即使带有相同类型码前缀，也不会出现在这些映射中。

社区及行动列表按创建顺序分页。映射查询中，未创建对象返回零值，按指定编号批量查询与输入逐项对齐。分页边界遵循 [GroupChat 的查询约定](01-group-chat.md)。创建成功后，Manager 发出对应的创建事件，同类事件按发出事件的 Manager 地址及类型码区分。精确接口见 [`IManagerBase`](../../src/interfaces/managers/IManagerBase.sol)、[`ITokenScopeManagerBase`](../../src/interfaces/managers/ITokenScopeManagerBase.sol) 和 [`IGroupActionChatManager`](../../src/interfaces/managers/IGroupActionChatManager.sol)。
