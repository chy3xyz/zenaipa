# 配置

所有运行时配置都是 `ZENAIPA_*` 环境变量。默认值以 [`src/config.zig`](../src/config.zig) 为准。英文版见 [docs/en/configuration.md](en/configuration.md)。

## 生产启动条件

`ZENAIPA_ENV=production` 或 `ZENAIPA_DB_DRIVER=postgres` 时，进程在启动阶段拒绝：

- 未显式设置 `ZENAIPA_JWT_SECRET`，或长度小于 16，或仍是 `dev-secret-change-me` 这类占位符
- `ZENAIPA_CORS_ORIGINS=*`

AI Provider 密钥要落库时，还必须设置 `ZENAIPA_AI_KEY_SECRET`。

## 变量

| 变量 | 默认值 | 说明 |
| --- | --- | --- |
| `ZENAIPA_ENV` | `development` | `development` 或 `production` |
| `ZENAIPA_HTTP_PORT` | `8000` | HTTP 端口 |
| `ZENAIPA_HTTP_MAX_CONNECTIONS` | `1024` | 最大连接数 |
| `ZENAIPA_HTTP_REQUEST_TIMEOUT_MS` | `30000` | 请求超时 |
| `ZENAIPA_DB_DRIVER` | `sqlite` | `sqlite` 或 `postgres` |
| `ZENAIPA_SQLITE_PATH` | `zenaipa.db` | SQLite 文件路径 |
| `ZENAIPA_PG_CONNINFO` | 本机默认连接串 | PostgreSQL 连接串 |
| `ZENAIPA_JWT_SECRET` | 仅开发占位 | 生产必须显式设置 |
| `ZENAIPA_TOKEN_EXPIRY` | `86400` | JWT 有效期（秒） |
| `ZENAIPA_PASSWORD_TOKEN_EXPIRATION` | `3600` | 重置密码令牌有效期（秒） |
| `ZENAIPA_VERIFICATION_TOKEN_EXPIRATION` | `86400` | 邮箱验证令牌有效期（秒） |
| `ZENAIPA_APP_HOST` | `http://localhost:3001` | 邮件链接使用的站点地址 |
| `ZENAIPA_CORS_ORIGINS` | `*` | 逗号分隔的允许来源；生产不能为 `*` |
| `ZENAIPA_SMTP_HOST` | 空 | SMTP 主机；为空时不连 SMTP |
| `ZENAIPA_SMTP_PORT` | `587` | SMTP 端口 |
| `ZENAIPA_SMTP_USERNAME` | 空 | SMTP 用户名 |
| `ZENAIPA_SMTP_PASSWORD` | 空 | SMTP 密码 |
| `ZENAIPA_SMTP_FROM` | `zenaipa@localhost` | 发件人 |
| `ZENAIPA_SMTP_STARTTLS` | `true` | 是否启用 STARTTLS |
| `ZENAIPA_MAIL_CONSOLE` | `true` | 是否把邮件同时打到控制台 |
| `ZENAIPA_UPLOAD_DIR` | `uploads` | 上传目录 |
| `ZENAIPA_UPLOAD_MAX_BYTES` | `10485760` | 单文件上限，默认 10 MiB |
| `ZENAIPA_CACHE_MAX_ENTRIES` | `1024` | 缓存条目上限 |
| `ZENAIPA_CACHE_TTL_SECONDS` | `300` | 缓存 TTL |
| `ZENAIPA_TASK_MAX_ATTEMPTS` | `3` | 任务最大尝试次数 |
| `ZENAIPA_TASK_RETRY_INTERVAL_SECONDS` | `60` | 任务重试间隔 |
| `ZENAIPA_AI_KEY_SECRET` | 空 | 加密 Provider API key 的主密钥 |
| `ZENAIPA_AI_DAILY_RUN_LIMIT` | `100` | 每用户 24 小时 AI 调用上限 |
| `ZENAIPA_AUDIT_RETENTION_DAYS` | `180` | 审计日志保留天数 |
| `ZENAIPA_METRICS_ALLOW_IPS` | 空 | `/metrics` 允许的精确 IP，逗号分隔；空表示不限制。不支持 CIDR |

前端开发代理写在 [`web/rsbuild.config.ts`](../web/rsbuild.config.ts)。生产构建可用 `PUBLIC_API_BASE_URL` 指向 API 源；留空则请求当前站点的 `/api/v1`。
