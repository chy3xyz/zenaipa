# 安全策略

## 支持的版本

安全修复面向当前 `main` 和最新的 `0.4.x` 发布。更早的版本不保证继续接收补丁。

## 报告漏洞

请不要用公开的 GitHub Issue 报告安全问题。

优先使用本仓库的 [私密漏洞报告](https://github.com/chy3xyz/zenaipa/security/advisories/new)。如果该入口不可用，请通过仓库所有者的 GitHub 主页联系，并在标题中注明这是一份私密安全报告。

报告里请尽量包含：

- 影响的版本或提交
- 复现步骤
- 影响范围
- 你已经想到的缓解办法

## 处理预期

- 在确认报告可复现之前，维护者会先回复已收到
- 修复会先进入 `main`，再视影响决定是否发补丁版本
- 在修复发布前，请给维护者合理的处理时间，不要公开细节

## 部署时请同时检查

- 生产环境显式设置足够长的 `ZENAIPA_JWT_SECRET`
- 生产环境不要使用 `ZENAIPA_CORS_ORIGINS=*`
- 保存 AI Provider 密钥前设置 `ZENAIPA_AI_KEY_SECRET`
- 用 `ZENAIPA_METRICS_ALLOW_IPS` 限制 `/metrics`
- 按 [备份手册](docs/backup.md) 保护数据库和上传目录
