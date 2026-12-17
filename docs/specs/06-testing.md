# 群聊验收

本表列出当前实现必须覆盖的场景及预期结果。测试入口见各行所列文件，构建与执行命令见 [仓库 README](../../README.md)。

| 范围 | 场景 | 预期 |
| --- | --- | --- |
| 身份 | 一 MemberNFT 最多激活一 Chat、转移 | owner 实时变化，历史消息和禁言快照不回写 |
| 管理员 | 授权、撤销与 NFT 转移 | 管理员名单只记 adminId；重复写入不写不发。覆盖群 NFT 与管理员 NFT 转移后的管理员操作，管理员 NFT 新持有人可管理成员名单、人工禁言并使用 `mentionAll`。见 [`GroupAdmin.t.sol`](../../test/GroupAdmin.t.sol) 的 `testT129C`、`testT129E`、`testT129F`，[`AdminBanSource.t.sol`](../../test/AdminBanSource.t.sol) 的 `testT124`，[`GroupMemberScope.t.sol`](../../test/GroupMemberScope.t.sol) 的 `testT133E` 与 [`GroupChatMessages.t.sol`](../../test/GroupChatMessages.t.sol) 的 `testT049B` |
| 身份边界 | 默认身份、地址主体、群内委托 | 对应 ABI、状态、索引、事件与错误均不存在 |
| 发言 | 鉴权、激活、scope、ban、插件 | 通过重入检查后先校验 senderId 持有人，再校验群聊状态。scope/ban 拒绝或调用失败可定位 source。before 失败整笔回滚，捕获到的 after 失败保留消息。阶段未开始时 `post` 回滚 `PhaseNotStarted` |
| 查询 | 阶段、sender、mention、分页 | 越界返回空页和真实总数，`limit = 0` 只取总数，reverse 按当前存储顺序 |
| 社区主群（`tm`） | 余额与治理权 | 治理权为零时，余额 `0` 不满足 scope，`1` 个最小单位满足。正治理权也可独立满足，不要求参与 Action |
| 社区治理群（`tg`） | 治理权 | 当前治理权大于零才满足 scope |
| 链群行动主群（`am`）与治理群（`ag`） | 提案 Executor 解析 | 激活时从 `Submit.proposalExecutor` 读取并记录该 action 的 executor；覆盖零 ID、超出 Proposal 总数、`NoCallback` 模式和无代码 executor，统一回滚 `ActionNotExist`。见 [激活条件](04-autonomous-chat-managers.md#创建与固定配置) 与 [`TypedManagers.t.sol`](../../test/TypedManagers.t.sol) 的 `testT112`、`testT113B` 至 `testT113D`；`testT113F` 确认两个 Manager 的激活和映射相互独立 |
| 链群行动主群（`am`） | 当前参与 | 调用该群聊记录的执行器的 `isJoined`；自有或受资助参与量大于零即满足，加入轮未开放时为假。覆盖仅使用 Provider 额度、清空参与、加入轮未开放。见 `TypedManagers.t.sol` 的 `testT113A`、`testT113E`、`testT113G` |
| 链群行动主群（`am`）与治理群（`ag`） | 近期投票 | 覆盖最近 `RECENT_ROUNDS` 轮的边界、Round 1 和投票窗口过期。`testT113H` 核对两个 Manager 的窗口边界，`RECENT_ROUNDS > 0` 由部署检查保证 |
| 链群行动治理群（`ag`） | 参与资格隔离 | 仅当前参与、不含近期投票时不得发言；参与状态不构成 `ag` 资格 |
| 所有者管理的群聊 | 成员名单与链群行动当前参与 | 仅名单型只查成员；组合源在名单命中或具体执行器的当前参与记录命中时通过；退出该链群的全部行动后失去当前参与分支，首次归属不单独提供资格 |
| 禁言 | 权重与阈值结算 | 人工名单和治理票独立。测试 `10` 倍、`0.3%` 配置的严格倍率与阈值边界。覆盖新增、改票、撤票、同值刷新重判阈值、权重归零及已结算视图。见 [`GovVotedBanSource.t.sol`](../../test/GovVotedBanSource.t.sol) 的 `testT130B`、`testT131`、`testT131C`、`testT133`、`testT134B` 等场景；刷新见 `testT142` 至 `testT147` |
| 禁言权重 | 两类权重来源 | 两个社区 Manager 使用成员当前治理权，两个行动 Manager 使用成员当前治理轮投给对应行动的实际票数，四者分母均为当前轮社区总治理权。仅有历史轮投票的成员可满足近期投票资格，当前轮的禁言票权重仍为零。由 `GovVotedBanSource.t.sol` 的 `testT134`、`testT134C` 与 `TypedManagers.t.sol` 的 `testT110`、`testT111` 验证 |
| 群聊边界 | 链群服务角色 | 服务激励铸造身份不单独产生群聊参与资格 |
| Manager | 激活、付款、NFT 持有 | 调用者支付，Manager 持有；失败整笔回滚；付款者不能取得管理权。重复激活同一 token/action 回 `AlreadyManaged(existingGroupId)`，由 `testT110_tokenMainManagerStoresTokenAndCombinesEligibility` 与 `testT112_groupActionChatManagerStoresParamsAndUsesRecentVotes` 的末段断言 |
| Manager | 分页与映射 | Token/action 分页返回窗口和真实总数，正反向映射一致，批量映射保留缺失项零值，一个 Manager 可管理多个 Chat |
| Manager | 名称 | `tm` / `tg` / `am` / `ag` 类型码、含 payload 的四位 hex 后缀、超长 payload 回退和最小名称空间均符合 [名称规则](04-autonomous-chat-managers.md#身份名称与发现)。八个候选名均已占用时回滚 `ManagerGroupNameUnavailable` |
| Manager | Vote 派生路径 | 四类 Manager 均经根代币的 `MINTER()` 与 Mint 的 `VOTE_ADDRESS()` 派生 Vote，不再读取 GroupActionExecutor 的 Vote。四个 Manager 的 getter 及派生的 Stake 地址均对应实际 Vote。见 `TypedManagers.t.sol::testT129_managerVotesDeriveFromRootToken` |
| 部署 | Vote、Submit 与 RECENT_ROUNDS | 标准部署的四个 Manager 使用同一套 Core 的 Vote；两个行动 Manager 的 Vote 与 Submit 由根代币路径派生，`RECENT_ROUNDS` 在部署后复核。见 [`DeployGroupChat.t.sol`](../../test/DeployGroupChat.t.sol) 的 `testT193`、`testT198`、`testT198B`、`testT198C`、`testT199` |
| 部署 | Core Submit 兼容性 | 对照 [部署说明](../../script/deploy/README.md) 中 Submit 兼容性校验要求，覆盖预期的 `ProposalNotFound` typed revert、返回不兼容、缺失入口及 RPC 响应格式。见 `DeployGroupChat.t.sol` 的 `testT194` 至 `testT196` 和 [`deploy_scripts_test.py`](../../test/deploy_scripts_test.py) |
| 部署 | 合约数量与配置 | 部署 `TokenMainManager`、`TokenGovManager`、`GroupActionMainManager` 与 `GroupActionGovManager`；名称长度、内容上限、提及上限、依赖代码与地址关系由部署脚本检查 |

跨仓验收与证据要求见 [Matt-Gov 组织验收](https://github.com/LOVE20BSC/matt-gov/blob/main/docs/acceptance.md)。
