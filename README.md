# LOVE20BSC Group Chat

Group Chat 使用 Core 的成员身份 NFT 标识群聊和发言者。自管群聊由群聊 NFT 的持有人管理。去中心化自治群聊按社区或链群行动的链上记录判断发言资格，启用治理禁言后，成员可以通过投票决定禁言。

## 从你要做的事开始

| 目标 | 阅读入口 |
| --- | --- |
| 参与或管理群聊 | [链上群聊参与规则](https://love20bsc.github.io/docs/extensions/group-chat/) · [术语表](https://love20bsc.github.io/docs/GLOSSARY.html) |
| 了解合约如何协作 | [群聊模型与合约关系图](https://love20bsc.github.io/group-chat/specs/00-chat-model.html) · [开发规格索引](docs/specs/README.md) |
| 配置自管群聊 | [群聊核心](https://love20bsc.github.io/group-chat/specs/01-group-chat.html) · [权限与名单](https://love20bsc.github.io/group-chat/specs/02-group-permissions.html) |
| 扩展发言规则 | [发言来源与插件](https://love20bsc.github.io/group-chat/specs/03-post-sources-and-plugins.html) · [发言资格与禁言来源接口](src/interfaces/sources/) · [发言前后插件接口](src/interfaces/plugins/) |
| 核对自治群聊的发言资格和禁言投票 | [自治群聊管理](https://love20bsc.github.io/group-chat/specs/04-autonomous-chat-managers.html) · [治理禁言](https://love20bsc.github.io/group-chat/specs/05-gov-voted-ban-source.html) |
| 核对合约实现 | [源码](src/) · [接口](src/interfaces/) · [测试](test/) |
| 部署和核对合约 | [部署手册](https://love20bsc.github.io/group-chat/deploy/) · [网络配置](script/network/) |

## 本地构建与测试

本仓使用 Foundry 1.8.1，[编译配置](foundry.toml)指定 Solidity 0.8.37。用 Git 克隆仓库后，在仓库根目录运行以下命令。

```sh
git submodule update --init --recursive
forge build --force --deny warnings
forge build --sizes
forge test --summary
```

本仓通过 `lib/action` 引入 Action，Core 接口来自其子模块 `lib/action/lib/core`。直接依赖版本见 [foundry.lock](foundry.lock)，导入路径见 [remappings.txt](remappings.txt)。

[持续集成流程](.github/workflows/ci.yml)还包含静态检查、部署脚本测试和事件校验。
