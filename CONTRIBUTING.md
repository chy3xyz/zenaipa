# 参与贡献

欢迎提交问题和 Pull Request。开始前请先读 [开发指南](docs/development-guide.md)。

## 本地准备

需要 Zig 0.17.1 和 Node.js 22。完整启动步骤见 [快速开始](docs/getting-started.md)。

```bash
git checkout -b feat/your-change
zig build test
cd web && npm ci && npm run typecheck && npm test && npm run build
```

Zig 代码保持 `zig fmt`。前端保持现有 TypeScript 风格。

## 约定

- 新领域按 `model` → `persistence` → `service` → `api` → `module` 放置。
- 新的 zent schema 登记到 `src/schema.zig`。
- 后端行为补测试，入口在 `src/tests.zig`。
- 新的环境变量使用 `ZENAIPA_` 前缀，并同步 [配置文档](docs/configuration.md) 与两份 README 中的必要说明。
- 用户可见的变更写入 [CHANGELOG.md](CHANGELOG.md) 的 Unreleased 节。

## Pull Request

请针对 `main` 打开 PR，说明改了什么、如何验证。模板会在打开 PR 时出现。

安全问题不要开公开 Issue，按 [SECURITY.md](SECURITY.md) 报告。讨论请遵守 [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md)。

## 报告问题

使用 GitHub Issues。请附上 Zig 版本、操作系统和复现步骤。
