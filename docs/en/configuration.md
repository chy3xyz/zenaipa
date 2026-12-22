# Configuration

Runtime settings are `ZENAIPA_*` environment variables. Defaults follow [`src/config.zig`](../../src/config.zig). The Chinese version is [docs/configuration.md](../configuration.md).

## Production startup

When `ZENAIPA_ENV=production` or `ZENAIPA_DB_DRIVER=postgres`, the process refuses to start if:

- `ZENAIPA_JWT_SECRET` is unset, shorter than 16 characters, or still a placeholder such as `dev-secret-change-me`
- `ZENAIPA_CORS_ORIGINS` is `*`

Saving an AI provider key also requires `ZENAIPA_AI_KEY_SECRET`. The process can still start without that secret; the save fails.

## Variables

| Variable | Default | Meaning |
| --- | --- | --- |
| `ZENAIPA_ENV` | `development` | `development` or `production` |
| `ZENAIPA_HTTP_PORT` | `8000` | HTTP port |
| `ZENAIPA_HTTP_MAX_CONNECTIONS` | `1024` | Maximum connections |
| `ZENAIPA_HTTP_REQUEST_TIMEOUT_MS` | `30000` | Request timeout |
| `ZENAIPA_DB_DRIVER` | `sqlite` | `sqlite` or `postgres` |
| `ZENAIPA_SQLITE_PATH` | `zenaipa.db` | SQLite file path |
| `ZENAIPA_PG_CONNINFO` | local default connection string | PostgreSQL connection string |
| `ZENAIPA_JWT_SECRET` | development placeholder | Must be set explicitly in production |
| `ZENAIPA_TOKEN_EXPIRY` | `86400` | JWT lifetime in seconds |
| `ZENAIPA_PASSWORD_TOKEN_EXPIRATION` | `3600` | Password-reset token lifetime in seconds |
| `ZENAIPA_VERIFICATION_TOKEN_EXPIRATION` | `86400` | Email-verification token lifetime in seconds |
| `ZENAIPA_APP_HOST` | `http://localhost:3001` | Site URL used in mail links |
| `ZENAIPA_CORS_ORIGINS` | `*` | Comma-separated allowed origins; production cannot use `*` |
| `ZENAIPA_SMTP_HOST` | empty | SMTP host; empty means the process does not connect to SMTP |
| `ZENAIPA_SMTP_PORT` | `587` | SMTP port |
| `ZENAIPA_SMTP_USERNAME` | empty | SMTP username |
| `ZENAIPA_SMTP_PASSWORD` | empty | SMTP password |
| `ZENAIPA_SMTP_FROM` | `zenaipa@localhost` | From address |
| `ZENAIPA_SMTP_STARTTLS` | `true` | Enable STARTTLS |
| `ZENAIPA_MAIL_CONSOLE` | `true` | Also print outbound mail to the console |
| `ZENAIPA_UPLOAD_DIR` | `uploads` | Upload directory |
| `ZENAIPA_UPLOAD_MAX_BYTES` | `10485760` | Per-file limit, 10 MiB by default |
| `ZENAIPA_CACHE_MAX_ENTRIES` | `1024` | Cache entry limit |
| `ZENAIPA_CACHE_TTL_SECONDS` | `300` | Cache TTL |
| `ZENAIPA_TASK_MAX_ATTEMPTS` | `3` | Maximum task attempts |
| `ZENAIPA_TASK_RETRY_INTERVAL_SECONDS` | `60` | Task retry interval |
| `ZENAIPA_AI_KEY_SECRET` | empty | Master key that encrypts provider API keys |
| `ZENAIPA_AI_DAILY_RUN_LIMIT` | `100` | AI calls per user in a rolling 24 hours |
| `ZENAIPA_AUDIT_RETENTION_DAYS` | `180` | Audit log retention in days |
| `ZENAIPA_METRICS_ALLOW_IPS` | empty | Exact client IPs allowed to read `/metrics`, comma-separated; empty allows all. CIDR is not supported |

The frontend dev proxy is in [`web/rsbuild.config.ts`](../../web/rsbuild.config.ts). A production build can set `PUBLIC_API_BASE_URL` to the API origin. When it is empty, the console calls `/api/v1` on the current site.
