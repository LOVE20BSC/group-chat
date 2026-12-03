# group-chat 部署脚本

统一结构见根目录 `LOVE20BSC/matt-gov/docs/dev-standards.md` 第六节；本文只记录本库特有部分。

```
script/
├── deploy/
│   ├── one_click_deploy.sh      # 入口：纯编排（解析 keystore 密码、按序调用三个步骤、校验失败回滚地址文件）
│   ├── 11_deploy.sh             # 步骤一：部署 12 个合约并写入 addresses.group-chat.params
│   ├── 21_check.sh               # 步骤二：只读校验部署与参数绑定
│   ├── 31_verify.sh              # 步骤三：开源验证，VERIFY_SKIP_CHAIN_IDS 列出的链跳过
│   └── DeployGroupChat.s.sol     # Foundry 部署脚本（输出 KEY=VALUE 地址行，由 11_deploy.sh 落盘）
└── network/
    ├── verifier.params            # 开源验证端点与跳过链（所有网络共用一份）
    ├── sync-anvil-addresses.py    # 从 anvil 的规范导出生成三份本地地址文件
    └── <链名><链id>_<部署类型>/
        ├── .account                  # KEYSTORE_ACCOUNT / ACCOUNT_ADDRESS / KEYSTORE_PASSWORD（可选）/ ETHERSCAN_API_KEY，已 gitignore
        ├── network.params            # CHAIN_ID / 公开 RPC_URL
        ├── group-chat.params         # 本库 12 个合约的构造参数
        ├── addresses.group-chat.params  # 本库已部署地址，11_deploy.sh 写入
        ├── addresses.core.params     # 被依赖方：MemberNFT、Phase（从 core 对应网络复制）
        └── addresses.action.params   # 被依赖方：GroupActionExecutor（从 action 对应网络复制）
```

## 用法

```sh
# 一键部署（本地 anvil 或已配置的公网）
script/deploy/one_click_deploy.sh <network>

# 分步执行（每步自包含，互不调用）
script/deploy/11_deploy.sh <network>
script/deploy/21_check.sh <network>
script/deploy/31_verify.sh <network>
```

`one_click_deploy.sh` 只做编排：先重置并解析 `KEYSTORE_PASSWORD`（环境 → `.account` → macOS 弹窗，全程一次），
备份地址文件后依次执行部署与校验；校验失败则回滚到上次已保存的地址，不属于失败重试的一部分。
广播阶段或其后的校验失败时，`11_deploy.sh` 保留部署日志并打印日志与 broadcast 产物路径；广播前失败只清理本次临时文件。
keystore 密码不继承调用方环境变量，非交互场景请写进 `.account`。密码经权限 600 的临时文件以
`--password-file` 传给 forge，不进进程参数；广播结束或脚本退出时删除。

## 部署内容

`DeployGroupChat.s.sol` 依次部署本库全部 12 个合约：`GroupAdmin` → `GroupChat` →
`GroupChatBanList` / `AdminBanSource` / `GovVotedBanSource` / `GroupMember` / `GroupMemberScope` /
`GroupJoinScopeSource` → 四个 Manager（`TokenMainManager`、`TokenGovManager`、
`GroupActionMainManager`、`GroupActionGovManager`）。

依赖项（MemberNFT、Phase、Core Vote/Submit/Stake/Launch、GroupActionExecutor）必须在广播前已部署，由
`DeployGroupChat.s.sol` 在 `startBroadcast()` 前校验代码与派生绑定，避免白广播本库合约；`11_deploy.sh`
只做文件、链、账户与密码编排。

MemberNFT 的 `MAX_NAME_LENGTH` 必须 ≥ 各 Manager 的 `bytes(TYPE_CODE()).length + 5`（1 字节分隔符 + 4 位 hex；当前四类均为 2 字节类型码即 7；默认 32 满足）。`TokenMainManager`、`TokenGovManager`、`GroupActionMainManager`、`GroupActionGovManager` 分别使用 `tm`、`tg`、`am`、`ag`。广播前 Manager 尚未部署，脚本按「当前最长类型码 2 字节」预检 `MAX_NAME_LENGTH ≥ 7`，该假设由 `testT181` 对四个已部署 Manager 的实际 `TYPE_CODE()` 反向锁定；部署后 `_validateDeployment` 与 `21_check.sh` 都按 Manager 逐一核对精确类型码及名称空间，合约运行期不再检查。`21_check.sh` 对 `cast` 返回的原始字符串要求恰好一对包围引号，不折叠空格、大小写或字符；缺引号、多余引号及内嵌引号都会失败。

`GROUP_CHAT_ACTION_RECENT_ROUNDS` 必须 >0，由 `DeployGroupChat.s.sol` 的 `_validateConfig` 广播前校验；两个链群行动 Manager 都绑定同一值，`21_check.sh` 分别复核各自的 `RECENT_ROUNDS`。`GroupActionMainManager` 对该值内的投票和当前参与行动生效，`GroupActionGovManager` 只对该值内的投票生效。

单条消息的正文与提及上限不是部署参数，而是 `GroupChat` 的协议常量 `MAX_CONTENT_LENGTH = 4096`（字节）与 `MAX_MENTIONED_SENDER_IDS = 32`：事件按条携带正文与逐条提及，单条消息的日志量随两者线性增长，规格的 gas 估算以这两个值为前提，故不允许按部署调整。`group-chat.params` 不再有对应键，`21_check.sh` 只复核两者非零，具体取值由开源验证比对源码。

`GROUP_CHAT_BEFORE_POST_PLUGIN_ADDRESS` / `GROUP_CHAT_AFTER_POST_PLUGIN_ADDRESS` 是必填键：零地址表示不挂载，省略键或留空都失败（不按「未挂载」兜底）。两个步骤各自用 `params_require_values` 对 `group-chat.params` 断言（`11_deploy.sh` 与 `21_check.sh` 在这里、`31_verify.sh` 也要编码构造参数，所以在三处都断言）；键集合由 `deploy_scripts_test.py` 交叉核对，漏一处即失败。

`31_verify.sh` 与 core / action / dex 三个仓同口径：端点取自 `verifier.params` 的 `ETHERSCAN_VERIFIER_URL`，API Key 取自 `.account` 的 `ETHERSCAN_API_KEY`（空=验证失败，不会静默跳过）。验证默认开启，只有列在 `VERIFY_SKIP_CHAIN_IDS` 的链才打印 `Skip` 并返回成功（本地 anvil 即 `31337`）；`56`、`97` 不允许进跳过名单，部署回归测试会拒绝。

`group-chat.params` 里的长整数可写成 `<整数>e<指数>`（`3e15` 即 0.3%）或带下划线的分组写法（`1_000_000`），由 `script/deploy/params.sh` 在载入时展开为十进制再导出；尾数必须是不带小数点的整数（`2.5e15` 不会被展开，写成 `25e14`）；展开是纯词法的、没有键表，写错的写法会留给 `vm.envUint` 在广播前报错。

构造期静态校验已按 dev-standards §5.7 从合约移除，统一放在部署脚本：

- `DeployGroupChat.s.sol` 广播前：Core 直接依赖与派生依赖（submit/vote/stake/launch）有代码且与 core 地址文件一致，以 `LOVE20_TOKEN_ADDRESS` 和 proposal ID `0` 调用 `Submit.proposalExecutor(address,uint256)`，要求回滚数据精确等于 `ProposalNotFound(address,uint256)` 的 typed payload；`GroupActionExecutor.MEMBER_NFT_ADDRESS/PHASE_ADDRESS/STAKE_ADDRESS/VOTE_ADDRESS/SUBMIT_ADDRESS` 与参数一致，`isGroupMember(0,0) == false` 排除同 Core 上的其他 Executor，MemberNFT 根代币与 `LOVE20_TOKEN_ADDRESS` 一致，根代币 `MINTER()` 与 `Launch.MINT_ADDRESS()` 及参数文件 `VOTE_ADDRESS` 对应的 `Mint.VOTE_ADDRESS()` 一致，`Stake.PHASE_ADDRESS` 与参数文件的 `PHASE_ADDRESS` 一致（Manager 的 phase 从 `IStake.PHASE_ADDRESS()` 派生，而 `GroupChat` 取参数文件，不一致会在 12 个合约全部广播后才暴露）、`Phase.ORIGIN_PHASE_BLOCKS() > 0`、MemberNFT `MAX_NAME_LENGTH` 名称空间下限、group-chat 参数（`BAN_THRESHOLD_RATIO` 允许 0，仅要求 ≤1e18；其余非零）、插件地址非零时有代码；部署后 `_validateDeployment` 校验完整绑定图（Group/Admin/Chat/Member/Scope/Source/Manager 的地址、上限、四个 Manager 的精确 `TYPE_CODE` 与实际 `VOTE_ADDRESS`、两个链群行动 Manager 的 `GROUP_ACTION_EXECUTOR_ADDRESS`、`SUBMIT_ADDRESS` 与 `RECENT_ROUNDS`）。
- `11_deploy.sh` 只负责自包含加载、链/账户/密码、调用 forge 与地址文件原子写入，不重复上述校验。
- `21_check.sh` 部署后独立复核 Submit 兼容性 probe、绑定、参数、根代币 `MINTER()` 与 `Launch.MINT_ADDRESS()`、`Mint.VOTE_ADDRESS()` 与参数文件 `VOTE_ADDRESS`、`GroupActionExecutor.isGroupMember(0,0) == false`、四个 Manager 的精确 `TYPE_CODE()` 与实际 `VOTE_ADDRESS`，以及两个链群行动 Manager 的 `GROUP_ACTION_EXECUTOR_ADDRESS`、`SUBMIT_ADDRESS` 与 `RECENT_ROUNDS`。Submit probe 对同一 token 和 ID `0` 发起只读 JSON-RPC `eth_call`，只接受 HTTP 200 且禁止跟随重定向；响应必须是 JSON-RPC 2.0，整数 ID 与本次请求一致，`result`/`error` 恰好出现一个，`error.code` 必须是整数，随后只读取 `error.data` 并要求它精确等于完整的 68 字节 typed payload。`error.message` 中的诊断字节、data 错误或缺失、空回滚以及调用成功均判为不兼容。失败分支只输出 `<http-error>`、`<invalid-response>`、`<missing>`、`<data-mismatch>` 等固定标记，不回显服务端响应、原始 RPC URL 或认证信息；运行期输入/状态校验（token/action/member/auth/content）仍由合约执行。

两处 probe 用于识别新 Core 的 `proposalExecutor(address,uint256)` 入口及其 ID `0` 行为，不承诺证明生产字节码，也不覆盖所有调用响应。

## 新增网络

```sh
mkdir -p script/network/<链名><链id>_<部署类型>
cp script/network/anvil31337_dev/{network.params,group-chat.params} script/network/<新目录>/
```

`.account` 已 gitignore、不在拷贝范围，需按部署账户自建（`KEYSTORE_ACCOUNT` / `ACCOUNT_ADDRESS` /
`KEYSTORE_PASSWORD`，密码可留空走交互）；`addresses.group-chat.params` 无需自建，由 `11_deploy.sh` 写入。

## 地址来源

`anvil31337_dev` 的唯一规范来源是完整导出 `../anvil/export/deployments/anvil31337_dev.json`。
三份已跟踪的 `addresses.*.params` 是从 cut parent `46650c4` 原样保留的历史部署快照，本仓最后一次
对齐它们的提交是 `45f1966`。这些文件仍是迁移前的地址语义，本次四类 Manager 改造不伪造、改名或
手工同步其中任何地址。

当前生成器契约与历史快照的键不同：Core 固定输出 8 个键；Action 输出 3 个执行器与 6 个链接库键；
group-chat 输出 `ADDRESS_FIELDS` 的 12 个键，其中链群行动 Manager 使用
`GROUP_ACTION_MAIN_MANAGER_ADDRESS` 与 `GROUP_ACTION_GOV_MANAGER_ADDRESS`。历史 Action 文件仍含
`ACTION_TARGET_ADDRESS`，且早于当前 6 个链接库键；历史 group-chat 文件仍使用
`TOKEN_ACTION_MAIN_MANAGER_ADDRESS` / `TOKEN_ACTION_GOV_MANAGER_ADDRESS`。不要把旧快照改造成
生成器格式，也不要据此伪造新部署地址。

单独部署 group-chat 时，必须从同一链上已部署的 core 与 action 网络目录重新复制匹配的完整文件，
不要手工转抄地址：

```sh
cp ../core/script/network/<network>/addresses.core.params script/network/<network>/
cp ../action/script/network/<network>/addresses.action.params script/network/<network>/
```

workspace 内复核 `anvil31337_dev` 时使用 canonical 生成器。`--check` 只读验证导出与三份地址文件，
不连接链：

```sh
python3 test/deploy_scripts_test.py
python3 script/network/sync-anvil-addresses.py --check
```

第一条命令使用自包含的模拟导出覆盖完整 Core、Action 与四类 Manager schema，不读取或修改已跟踪快照。
第二条命令在当前历史快照上会报告缺键或过期，这是地址快照迁移被明确推迟后的预期结果；在统一重新部署、
发布新的 canonical 导出并重导三份快照之前，不应把该失败当作 CI 回归。只 checkout 本仓与 `lib/` 时，
第一条仍应通过 20 个部署脚本用例及生成器 fixture，第二条会明确报告 canonical 导出或快照不匹配。

`addresses.core.params`、`addresses.action.params` 与 `addresses.group-chat.params` 必须一起更新；
其中 Action 文件包含三个执行器地址和六个链接库地址。干净 bootstrap 重新导出后先检查，实际地址变化时再同步：

```sh
python3 script/network/sync-anvil-addresses.py
```

统一重新部署并发布新的 canonical 导出后，先执行写入命令从同一导出重写三份文件，再执行 `--check`，
最后审查三文件 diff。生成器通过临时文件加 rename 保证每个文件单独原子替换，但三文件不是同一事务；
中途失败时可能只有部分文件已更新，必须按 diff 重跑并在三份输出一致后提交。两条命令都不连接链。
`test/deploy_scripts_test.py` 使用临时目录中的虚构 Core、3 个 Action 执行器、6 个 Action 链接库与
12 个 group-chat 地址，精确校验输出 schema、Main/Gov 地址互异、可重现输出、`--check` 和坏输入；
模拟地址不写入已跟踪快照。

公开参数和地址会随仓库发布到 GitHub Pages。`network.params` 的 `RPC_URL` 只填公开节点；验证 API Key、密码和带凭据的私有 RPC 统一写入已忽略的 `.account`，其中 `RPC_URL` 可覆盖公开节点。部署步骤必需 `.account`；只读校验在它存在时读取；验证步骤仅在实际提交验证时要求其中的 `ETHERSCAN_API_KEY`，不接受环境变量补位。
