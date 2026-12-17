# LOVE20BSC Group Chat

Group Chat 提供基于成员身份的公开链上群聊，支持所有者管理的群聊和按链上规则运行的去中心化自治群聊，依赖 `core` 和 `action`。

## 文档入口

| 目标 | 权威入口 |
| --- | --- |
| 面向社区的协议规则与术语 | [LOVE20 协议文档](https://github.com/LOVE20BSC/docs/blob/main/index.md) · [正式术语表](https://github.com/LOVE20BSC/docs/blob/main/GLOSSARY.md) |
| Group Chat 合约的预期行为与验收 | [Group Chat 开发规格](docs/specs/README.md) · [跨仓验收标准](https://github.com/LOVE20BSC/matt-gov/blob/main/docs/acceptance.md) |
| 合约工程、接口、事件与错误规范 | [合约开发规范](https://github.com/LOVE20BSC/matt-gov/blob/main/docs/dev-standards.md) · [事件规范](https://github.com/LOVE20BSC/matt-gov/blob/main/docs/event-standards.md) · [错误规范](https://github.com/LOVE20BSC/matt-gov/blob/main/docs/error-standards.md) |
| 本仓实现、接口、测试与部署 | `src/`、`test/`、[`script/deploy/README.md`](script/deploy/README.md)；本仓自有 ABI 以 `src/interfaces/` 为准 |

`lib/action/docs/` 和 `lib/action/lib/core/docs/` 中出现的 Action、Core 文档随各自 Git 子模块固定版本提供，属于依赖快照。权威维护位置分别是 [`action/docs/`](https://github.com/LOVE20BSC/action/tree/main/docs) 与 [`core/docs/`](https://github.com/LOVE20BSC/core/tree/main/docs)；更新依赖文档时升级相应子模块指针。

## 依赖

| 子模块 | 用途 |
| --- | --- |
| `lib/action` | Action 层接口的来源；Core 依赖、`libs` 与 OpenZeppelin 从该子模块的嵌套依赖解析 |
| `lib/forge-std` | 测试与脚本 |

通过 `@action/`、`@core/` 和 `@libs/` 直接导入依赖，路径见 [remappings.txt](remappings.txt)。Manager 的合约依赖和发言资格见[自治群聊管理](docs/specs/04-autonomous-chat-managers.md)。

直接依赖由子模块 gitlink 和 `foundry.lock` 在同一提交固定，嵌套依赖由 `lib/action` 的提交固定。`lib/action` 须与 `action` 的 `main` 同步。升级时须同步其嵌套子模块与 `action` 的 `foundry.lock`，并重跑本仓完整构建与测试。详见[合约开发规范](https://github.com/LOVE20BSC/matt-gov/blob/main/docs/dev-standards.md) §3.2。

## 当前状态

- 已交付 12 个部署合约（`GroupChat` / `GroupAdmin` / `GroupMember` / `GroupChatBanList` / 两个 ban 与 scope 源 / 四个 Manager）、14 个测试套件、部署脚本与事件工具链；编译基线为 Solidity `0.8.37`、Foundry `1.8.1`、`evm_version = "osaka"`，不使用 `via_ir`。
- 当前行为与验收见[本仓 Group Chat 开发规格](docs/specs/README.md)；实现、接口、测试和部署入口以本仓为准。

## 构建与测试

```sh
git submodule update --init --recursive
forge build --force --deny warnings   # 编译与告警门禁
forge build --sizes                   # 24KB 上限
forge lint                            # 静态检查
forge test                            # 14 套件
python3 test/deploy_scripts_test.py   # 20 个自包含部署脚本用例与地址生成器 fixture
python3 script/network/sync-anvil-addresses.py --check  # 新 canonical 导出与地址快照就绪后执行
python3 script/events/check-events.py # 事件 ABI 与规格清单
```

部署入口见 [`script/deploy/README.md`](script/deploy/README.md)（一键 `one_click_deploy.sh` 或分步 `11`/`21`/`31`）。
