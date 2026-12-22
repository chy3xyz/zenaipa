# API

Business endpoints use this JSON envelope:

```json
{ "code": 0, "msg": "ok", "data": {} }
```

`code === 0` means success. Authenticated endpoints use `Authorization: Bearer <token>`. The tenant comes from the JWT, not from a query parameter or `X-Tenant-ID`.

Public register, login, and password-recovery endpoints are rate-limited per client IP.

The Chinese version is [docs/api.md](../api.md).

## Routes

| Method | Path | Access |
| --- | --- | --- |
| `POST` | `/api/v1/auth/register` · `/login` · `/logout` · `/forgot-password` · `/reset-password` · `/verify-email` | Public |
| `GET` `PUT` `POST` | `/api/v1/auth/me` · `/profile` · `/password` · `/send-verification` | Signed in |
| `GET` `POST` `PUT` `DELETE` | `/api/v1/users` · `/users/{id}` · `/users/export` · `/users/{id}/revoke-sessions` | Admin |
| `GET` | `/api/v1/audit-logs` · `/audit-logs/export` | Admin |
| `GET` `POST` `DELETE` | `/api/v1/tasks` · `/tasks/stats` · `/tasks/{id}` · `/tasks/{id}/retry` · `/tasks/{id}/cancel` · `/tasks/purge` | Admin |
| `GET` | `/api/v1/system/info` · `/system/dashboard` | Admin |
| `POST` `GET` `DELETE` | `/api/v1/files` · `/files/{id}` | Signed in; non-admins can access only their own files |
| `GET` `POST` `DELETE` | `/api/v1/notifications` · `/notifications/unread-count` · `/notifications/{id}` · `/notifications/{id}/read` · `/notifications/read-all` | Signed in |
| `GET` `POST` `PUT` | `/api/v1/tenants` · `/tenants/{id}` | Admin |
| `GET` `PUT` | `/api/v1/email-templates` · `/email-templates/{code}` | Admin |
| `GET` `POST` `DELETE` | `/api/v1/ai/sessions` · `/ai/sessions/{id}` · `/ai/sessions/{id}/messages` · `/ai/sessions/{id}/chat` | Signed in; callers can access only their own sessions |
| `GET` `POST` `PUT` `DELETE` | `/api/v1/ai/providers` · `/ai/providers/{id}` · `/ai/providers/{id}/check` | Admin |
| `GET` `POST` | `/api/v1/ai/approvals` · `/ai/approvals/{id}/approve` · `/ai/approvals/{id}/reject` | Admin |
| `GET` `POST` | `/api/v1/ai/runs` · `/ai/workflow/run` · `/ai/metrics` · `/ai/skills` | Admin |
| `GET` | `/health/live` · `/api/v1/health/live` · `/api/v1/health/ready` | Public |
| `GET` | `/metrics` | Public, and restricted by `ZENAIPA_METRICS_ALLOW_IPS` |

The chat endpoint returns SSE when the `Accept` header is exactly `text/event-stream`. Events are `reasoning`, `delta`, `done`, and `error`. See the Chinese [streaming contract](../streaming.md).

Login example:

```bash
curl -s -X POST http://127.0.0.1:8000/api/v1/auth/login \
  -H 'Content-Type: application/json' \
  -d '{"email":"admin@example.com","password":"YourPass123"}'
```
