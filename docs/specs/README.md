# Group Chat 规格

本目录记录当前 Group Chat 合约的行为和验收。迁移差异、旧 ABI 对账与各版本审查记录统一收录在 Matt-Gov。[迁移差异](https://github.com/LOVE20BSC/matt-gov/blob/main/docs/specs/CHANGES-group-chat.md) · [接口对账](https://github.com/LOVE20BSC/matt-gov/tree/main/.scratch/interface-diff) · [历史审查](https://github.com/LOVE20BSC/matt-gov/tree/main/review)

| 文档 | 职责 |
| --- | --- |
| [00-overview.md](00-overview.md) | 系统边界、身份和数据对象 |
| [01-lifecycle.md](01-lifecycle.md) | 激活、管理和权限边界 |
| [02-rules.md](02-rules.md) | 规则槽位与身份接口 |
| [03-posting.md](03-posting.md) | 发言校验和插件失败 |
| [04-query.md](04-query.md) | Round、消息与分页 |
| [05-chat-types.md](05-chat-types.md) | 社区、治理、链群行动主群/治理群和成员名单资格 |
| [06-manager.md](06-manager.md) | 四个 Manager、付款、持有和精确 Executor 绑定 |
| [07-events-errors.md](07-events-errors.md) | 事件、错误与安全 |
| [08-testing.md](08-testing.md) | Manager、资格、黑名单和发言验收 |

托管链群命名及构造期绑定见 [Manager](06-manager.md)。依赖、构建测试命令与部署入口统一见 [仓库 README](../../README.md)。

跨仓约束与工程规范见 [领域上下文](https://github.com/LOVE20BSC/matt-gov/blob/main/CONTEXT.md)、[合约开发规范](https://github.com/LOVE20BSC/matt-gov/blob/main/docs/dev-standards.md) 和 [组织验收](https://github.com/LOVE20BSC/matt-gov/blob/main/docs/acceptance.md)。

本仓自有 ABI 以 [`src/interfaces/`](../../src/interfaces) 中的声明为唯一来源。行为以当前源码及锁定依赖为准，规格与测试同步维护。
