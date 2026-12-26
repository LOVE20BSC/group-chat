# Agent 指引

- 开始前读 [本仓 README](README.md)，实现、接口、测试和部署入口分别查 `src/`、`test/` 与 `script/`。
- 修改 Group Chat 行为前核对[本仓 Group Chat 开发规格](docs/specs/README.md)。本仓当前规格、源码和测试是实现依据；跨仓取舍查阅 Matt-Gov 的 ADR。
- 本仓自有 ABI 以 `src/interfaces/` 为准，Action/Core 接口从锁定的 `lib/action` 子模块读取；接口、依赖、事件或错误变更按 [合约开发规范](https://github.com/LOVE20BSC/matt-gov/blob/main/docs/dev-standards.md)、[事件规范](https://github.com/LOVE20BSC/matt-gov/blob/main/docs/event-standards.md) 和 [错误规范](https://github.com/LOVE20BSC/matt-gov/blob/main/docs/error-standards.md) 查阅相关章节。
- 涉及社区可见规则或术语时核对 [正式协议文档](https://github.com/LOVE20BSC/docs/blob/main/index.md) 与 [术语表](https://github.com/LOVE20BSC/docs/blob/main/GLOSSARY.md)。
- 使用 README 中列出的构建、测试和部署脚本验证改动，并检查对应 `test/`。
