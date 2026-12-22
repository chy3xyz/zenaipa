# API

英文版见 [docs/en/api.md](en/api.md)。

所有业务接口使用 JSON 信封：

```json
{ "code": 0, "msg": "ok", "data": {} }
```

`code === 0` 表示成功。需要登录的接口使用 `Authorization: Bearer <token>`。租户来自 JWT，不从查询参数或 `X-Tenant-ID` 读取。

公开的注册、登录、找回密码接口按客户端 IP 限流。

## 路由

| 方法 | 路径 | 权限 |
| --- | --- | --- |
| `POST` | `/api/v1/auth/register` · `/login` · `/logout` · `/forgot-password` · `/reset-password` · `/verify-email` | 公开 |
| `GET` `PUT` `POST` | `/api/v1/auth/me` · `/profile` · `/password` · `/send-verification` | 已登录 |
| `GET` `POST` `PUT` `DELETE` | `/api/v1/users` · `/users/{id}` · `/users/export` · `/users/{id}/revoke-sessions` | 管理员 |
| `GET` | `/api/v1/audit-logs` · `/audit-logs/export` | 管理员 |
| `GET` `POST` `DELETE` | `/api/v1/tasks` · `/tasks/stats` · `/tasks/{id}` · `/tasks/{id}/retry` · `/tasks/{id}/cancel` · `/tasks/purge` | 管理员 |
| `GET` | `/api/v1/system/info` · `/system/dashboard` | 管理员 |
| `POST` `GET` `DELETE` | `/api/v1/files` · `/files/{id}` | 已登录；普通用户只能访问自己的文件 |
| `GET` `POST` `DELETE` | `/api/v1/notifications` · `/notifications/unread-count` · `/notifications/{id}` · `/notifications/{id}/read` · `/notifications/read-all` | 已登录 |
| `GET` `POST` `PUT` | `/api/v1/tenants` · `/tenants/{id}` | 管理员 |
| `GET` `PUT` | `/api/v1/email-templates` · `/email-templates/{code}` | 管理员 |
| `GET` `POST` `DELETE` | `/api/v1/ai/sessions` · `/ai/sessions/{id}` · `/ai/sessions/{id}/messages` · `/ai/sessions/{id}/chat` | 已登录，且只能访问自己的会话 |
| `GET` `POST` `PUT` `DELETE` | `/api/v1/ai/providers` · `/ai/providers/{id}` · `/ai/providers/{id}/check` | 管理员 |
| `GET` `POST` | `/api/v1/ai/approvals` · `/ai/approvals/{id}/approve` · `/ai/approvals/{id}/reject` | 管理员 |
| `GET` `POST` | `/api/v1/ai/runs` · `/ai/workflow/run` · `/ai/metrics` · `/ai/skills` | 管理员 |
| `GET` | `/health/live` · `/api/v1/health/live` · `/api/v1/health/ready` | 公开 |
| `GET` | `/metrics` | 公开，但受 `ZENAIPA_METRICS_ALLOW_IPS` 限制 |

聊天接口在请求头精确等于 `Accept: text/event-stream` 时返回 SSE，事件为 `reasoning`、`delta`、`done` 和 `error`。详见 [流式聊天](streaming.md)。

登录示例：

```bash
curl -s -X POST http://127.0.0.1:8000/api/v1/auth/login \
  -H 'Content-Type: application/json' \
  -d '{"email":"admin@example.com","password":"YourPass123"}'
```
