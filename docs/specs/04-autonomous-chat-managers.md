# 自治群聊管理

任何地址都可为社区或链群行动创建自治群聊。发起者支付身份铸造费用，Manager 持有群聊 NFT，按固定规则管理群聊。

## 群聊对象与发言资格

| Manager | 类型码 | 对应对象 | 普通成员的发言资格 |
| --- | --- | --- | --- |
| `TokenMainManager` | `tm` | 社区主群 | 身份持有人持有该社区代币，或该身份有当前阶段的治理权 |
| `TokenGovManager` | `tg` | 社区治理群 | 该身份有当前阶段的治理权 |
| `GroupActionMainManager` | `am` | 链群行动主群 | 该身份近期投票支持过该行动，或正在参与该行动 |
| `GroupActionGovManager` | `ag` | 链群行动治理群 | 该身份近期投票支持过该行动 |

### 社区资格

发言时，持币看身份 NFT 当前持有人的社区代币余额，治理权看 `Stake.govPower(tokenAddress, currentPhase(), memberId)`。对应数值大于零即满足该项条件。

### 行动资格

两类行动群聊都从当前治理轮 `Vote.currentRound()` 起向前查，含当轮最多查 `RECENT_ROUNDS` 轮，最早到第 1 轮。该身份在任一轮投给该行动的票数大于零，即具备发言资格。

没有近期投票时，只有行动主群会调用该提案[执行器](https://github.com/LOVE20BSC/action/blob/main/docs/specs/05-group-action-executor.md)的 `isJoined(tokenAddress, actionId, memberId)`。返回真即具备发言资格。

## 创建与固定配置

首币及各子币分别对应一个社区。创建群聊时，代币地址须有合约代码，且 `Launch.isLOVE20Token` 返回真。

每个社区 Manager 对同一代币只创建一次群聊。每个行动 Manager 对同一 `(tokenAddress, actionId)` 只创建一次群聊，覆盖整项行动。主群与治理群独立创建。

行动编号须在 1 到该社区已创建的提案总数之间。提案须采用 `ExecutorMode.Callback`，且执行器地址有合约代码。激活时，Manager 通过 `Submit.proposalExecutor(tokenAddress, actionId)` 绑定执行器，绑定结果可通过 `executorByGroupId(groupId)` 查询。

激活时不检查执行器的业务类型、初始化状态或 `isJoined` 兼容性。发言时若 `isJoined` 调用失败，`GroupChat` 以 `ScopeSourceFailed` 拒绝本次发言。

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

Manager 在构造时从 `GroupChat` 取得 MemberNFT，经根代币的 `MINTER()` 和 `Mint.VOTE_ADDRESS()` 确定 Vote，再从 Vote 取得 Stake，从 Stake 取得 Launch 和 Phase。两个行动 Manager 还从 Vote 取得 Submit。

标准部署须确认各路径指向同一套 Core，依赖及规则合约接口兼容，`RECENT_ROUNDS > 0`，MemberNFT 名称上限能容纳类型码、分隔符及至少四位后缀。这些属于[部署脚本](../../script/deploy/README.md)的校验条件，合约构造函数未统一检查全部条件。

## 名称与反查

群聊 NFT 名称采用 `类型码_后缀` 格式。类型码由 `TYPE_CODE()` 返回，后缀用小写十六进制字符将名称补足至 `MAX_NAME_LENGTH`。最多尝试 8 个名称，全部占用时创建失败。

名称仅供展示，群聊归属以 Manager 的映射为准。社区与群聊通过 `tokenAddressByGroupId` 和 `groupIdByTokenAddress` 互查，行动与群聊通过 `actionByGroupId` 和 `groupIdByActionId` 互查。

社区及行动列表按创建顺序分页。映射查询中，未创建对象返回零值，按指定编号批量查询与输入逐项对齐。分页边界遵循 [GroupChat 的查询约定](01-group-chat.md)。创建成功后，Manager 发出对应的创建事件，同类事件按发出事件的 Manager 地址及类型码区分。精确接口见 [`IManagerBase`](../../src/interfaces/managers/IManagerBase.sol)、[`ITokenScopeManagerBase`](../../src/interfaces/managers/ITokenScopeManagerBase.sol) 和 [`IGroupActionChatManager`](../../src/interfaces/managers/IGroupActionChatManager.sol)。
