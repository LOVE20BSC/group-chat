# Manager 与 Executor 绑定

## 四个 Manager

标准部署包含四个 Manager。

| Manager | 类型码 | 管理对象 |
| --- | --- | --- |
| [`TokenMainManager`](../../src/managers/TokenMainManager.sol) | `tm` | 社区主群 |
| [`TokenGovManager`](../../src/managers/TokenGovManager.sol) | `tg` | 社区治理群 |
| [`GroupActionMainManager`](../../src/managers/GroupActionMainManager.sol) | `am` | 具体 GroupAction Executor 下的行动主群 |
| [`GroupActionGovManager`](../../src/managers/GroupActionGovManager.sol) | `ag` | 具体 GroupAction Executor 下的行动治理群 |

四个 Manager 各自可管理多个 Chat。每个 `tokenAddress` 在同一个 Token Manager 内只能激活一次。每个 `(tokenAddress, actionId)` 在同一个 GroupAction Manager 内只能激活一次，因此同一行动可由 `am` 和 `ag` 分别激活，创建两个不同的 Chat。重复激活在相应 Manager 内回滚 `AlreadyManaged(groupId)`。

两个 Token Manager 的构造参数为 GroupChat 地址、ban source 地址、before 插件地址和 after 插件地址。两个 GroupAction Manager 在这四项之后接收 GroupAction Executor 地址与近期投票轮次数量。两类 Manager 均在构造期派生并固定实际 Vote 地址，派生关系见本页 [Core 依赖](#core-依赖)。

## GroupAction Manager 绑定

`GROUP_ACTION_EXECUTOR_ADDRESS()` 返回构造时固定的 Executor，`RECENT_ROUNDS()` 返回投票资格窗口。两个行动 Manager 的部署键分别为 `GROUP_ACTION_MAIN_MANAGER_ADDRESS` 和 `GROUP_ACTION_GOV_MANAGER_ADDRESS`。

激活入口先校验社区代币有代码且已由 Launch 登记，再校验 `(tokenAddress, actionId)` 尚未被本 Manager 管理，之后检查以下行动条件。

1. `actionId` 非零，且不超过 `Submit.proposalIds(tokenAddress, 0, 0, false)` 返回的 Proposal 总数。
2. `Submit.proposalExecutor(tokenAddress, actionId)` 返回的 Executor 地址等于 `GROUP_ACTION_EXECUTOR_ADDRESS`，且模式为 `ExecutorMode.Callback`。
3. 绑定 Executor 的 `joinTokenAddress(tokenAddress, actionId)` 非零，表明该行动已完成业务初始化。

行动条件未满足时回滚 `ActionNotExist(tokenAddress, actionId)`。同一个 Manager 通过自己的 `(tokenAddress, actionId)` 映射管理各行动群。`am` 与 `ag` 的具体 scope 资格见 [Chat 类型与资格](05-chat-types.md#链群行动资格)。

## Core 依赖

四个 Manager 均从 `IGroupChat(groupChatAddress).GROUP_ADDRESS()` 取得 MemberNFT 地址。实际 Vote 来源分为两条构造期派生路径。

| Manager | Vote 派生路径 |
| --- | --- |
| `tm` / `tg` | MemberNFT 的 `LOVE20_TOKEN_ADDRESS()` → 根代币的 `MINTER()` → Mint 的 `VOTE_ADDRESS()` |
| `am` / `ag` | 绑定的 GroupAction Executor 的 `VOTE_ADDRESS()` |

取得 Vote 后，共用基座 `ManagerBase` 读取其 `STAKE_ADDRESS()`，经 Stake 读取 `LAUNCH_ADDRESS()` 与 `PHASE_ADDRESS()`。两个 GroupAction Manager 还从 Vote 的 `SUBMIT_ADDRESS()` 取得 Submit。四个 Manager 都公开实际派生的 `VOTE_ADDRESS()`，两个行动 Manager 另公开 `SUBMIT_ADDRESS()` 和 `GROUP_ACTION_EXECUTOR_ADDRESS()`。这些依赖在构造时冻结。相关实现见 [`TokenScopeManagerBase.sol`](../../src/managers/TokenScopeManagerBase.sol)、[`GroupActionChatManagerBase.sol`](../../src/managers/GroupActionChatManagerBase.sol) 与 [`ManagerBase.sol`](../../src/managers/ManagerBase.sol)。

标准部署要求两条派生路径收敛到同一套 Core 依赖。部署脚本在广播前核对根代币、Mint、Vote、Stake、Launch、Phase、Submit 和 GroupAction Executor 的地址关系，部署后按各 Manager 的实际 getter 复核绑定。`RECENT_ROUNDS > 0`、名称长度下限、依赖代码及 Submit 兼容性同属部署验收条件。具体部署配置与检查方式见 [部署说明](../../script/deploy/README.md)。

## 激活与付款

1. 任意地址调用 `activate`。校验社区代币有代码且由 Launch 登记，再校验对应 token 或 action 尚未被本 Manager 管理。两个 GroupAction Manager 另校验上述行动条件。
2. 生成 `type[_payload]_random` 名称，最多尝试 8 个候选名。
3. Manager 按 MemberNFT 报价从 `msg.sender` 收取根代币铸造费并授权 MemberNFT 合约使用该费用。费用为零时直接铸造。
4. Manager 铸造并持有链群 MemberNFT，以 `memberId` 作为 `groupId`，写入管理映射并激活 GroupChat。
5. 任一步失败整笔回滚。激活付款者不会因此取得 Manager 持有的链群 NFT 管理权。

社区群名称的 payload 取经过 `TokenManagerBase._sanitizeNameSymbol` 清理的代币符号，行动群的 payload 为清理后的符号与十进制行动 ID，以 `_` 分隔。符号为空时行动群仅使用行动 ID。完整的 `type_payload_random` 名称符合长度上限时，随机后缀为四位十六进制字符。当 payload 为空或整体超长时使用 `type_random`，随机后缀填满 `MAX_NAME_LENGTH` 的剩余字节。最多检查八个候选名，均已占用时回滚 `ManagerGroupNameUnavailable`。部署要求 `MAX_NAME_LENGTH >= bytes(TYPE_CODE()).length + 5`，当前四类类型码均长两字节，下限为七字节。

## 查询

两个 Token Manager 提供 `tokens(offset, limit, reverse)`、`tokenAddressByGroupId` 与 `groupIdByTokenAddress`。两个 GroupAction Manager 分别维护自己的行动映射，并提供 `actions(tokenAddress, offset, limit, reverse)`、`actionByGroupId`、`groupIdByActionId`、`groupIdsByActionIds` 与 `actionsByGroupIds`。分页返回按激活顺序排列的代币或行动及对应 groupId，`reverse` 取逆序，越界返回空数组与真实总数，`limit = 0` 只取总数。未建立映射的 ID 或地址返回零值，按 ID 批量读取逐项对齐并为未建立映射项保留零值。

完整 ABI 见 [`IManagerBase.sol`](../../src/interfaces/managers/IManagerBase.sol)、[`ITokenScopeManagerBase.sol`](../../src/interfaces/managers/ITokenScopeManagerBase.sol) 与 [`IGroupActionChatManager.sol`](../../src/interfaces/managers/IGroupActionChatManager.sol)。
