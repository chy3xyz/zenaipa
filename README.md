<div align="center">

# Zenaipa

**A production-ready admin platform in one Zig binary and a SolidJS console.**

JWT auth, background jobs, files, audit, multi-tenancy, and an approval-gated AI assistant — ready to run locally.

[![CI](https://github.com/chy3xyz/zenaipa/actions/workflows/ci.yml/badge.svg)](https://github.com/chy3xyz/zenaipa/actions/workflows/ci.yml)
[![Zig](https://img.shields.io/badge/Zig-0.17.1-orange?logo=zig&logoColor=white)](https://ziglang.org)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![Version](https://img.shields.io/badge/version-0.4.0-blue)](CHANGELOG.md)

**English** · [简体中文](README.zh-CN.md)

![Zenaipa dashboard](docs/images/dashboard.png)

</div>

Zenaipa is an internal admin console you can clone and run. The backend is a Zig HTTP service built on [zmodu](https://github.com/chy3xyz/zmodu) and [zent](https://github.com/chy3xyz/zent). The frontend is a SolidJS SPA. SQLite works out of the box; PostgreSQL is one environment variable.

## Why Zenaipa

- **Batteries included.** Accounts, email verification, jobs, uploads, notifications, cache, tenants, audit log, dashboard, and mail templates ship together.
- **AI with a human gate.** Providers, encrypted keys, platform skills, streaming chat, quotas, and an approval queue for write actions.
- **Safe defaults.** Per-IP login limits, instant session revocation, upload sniffing, fail-closed production startup, and redacted errors.
- **Small deploy surface.** One backend binary, a static frontend bundle, Docker, CI, graceful shutdown, and a backup playbook.

## Screenshots

| Users | AI assistant |
| --- | --- |
| ![User management](docs/images/users.png) | ![AI assistant](docs/images/ai-chat.png) |

| Sign in | Profile |
| --- | --- |
| ![Sign in](docs/images/signin.png) | ![Profile tabs](docs/images/profile.png) |

## Quick start

Prerequisites: Zig **0.17.1**, Node.js **22**, and a C toolchain for SQLite.

```bash
git clone https://github.com/chy3xyz/zenaipa.git
cd zenaipa

# API on :8000, SQLite file zenaipa.db
zig build run

# First administrator
zig build
./zig-out/bin/zenaipa-admin create-admin --email admin@example.com --password 'YourPass123' --name Boss

# Console on :3001
cd web && npm install && npm run dev
```

Open <http://localhost:3001> and sign in with the admin account. Without SMTP, verification and reset mail is printed on the API console.

Full setup, Docker, and the first-run checklist: [docs/en/getting-started.md](docs/en/getting-started.md).

## Features

**Accounts.** Register, login, password reset, email verification, JWT + PBKDF2, per-IP rate limits, and session revocation after a password change or an admin kick.

**Operations.** Durable task queue, SMTP with a console sink, file upload with MIME sniffing, per-user notifications, LRU cache, tenant isolation, audit CSV export, and Prometheus metrics behind an IP allow-list.

**AI assistant.** OpenAI-compatible providers, AES-256-GCM key storage, read-only platform skills, `notify.send` behind human approval, streaming reasoning, rolling quota, bulkhead, and circuit breaker.

**Engineering.** Schema migrations at startup, typed queries, 39 backend tests, 22 frontend tests, `zig fmt`, and `zmodu ci`.

## Documentation

User-facing guides are in English under `docs/en/`. The development guide, streaming contract, and backup playbook are maintained in Chinese.

| Doc | What it covers |
| --- | --- |
| [Getting started](docs/en/getting-started.md) | Prerequisites, local run, admin bootstrap, Docker |
| [Configuration](docs/en/configuration.md) | Every `ZENAIPA_*` variable and production fail-closed rules |
| [API](docs/en/api.md) | JSON envelope and route map |
| [Development guide](docs/development-guide.md) | Module layout, transactions, tenancy, testing pitfalls |
| [Streaming chat](docs/streaming.md) | SSE contract for the AI assistant |
| [Backup](docs/backup.md) | SQLite, PostgreSQL, and upload snapshots |
| [Changelog](CHANGELOG.md) | Release notes |
| [Contributing](CONTRIBUTING.md) | Branch, test, and pull request expectations |
| [Security](SECURITY.md) | How to report a vulnerability |
| [Code of conduct](CODE_OF_CONDUCT.md) | Expected behavior in issues and pull requests |

## Architecture

```
Browser (SolidJS)
   │  /api/v1   { code, msg, data }
   ▼
Zig HTTP server (zmodu)
   │  security headers → access log → CORS → JWT → token version
   ▼
API → service → persistence (zent) → SQLite / PostgreSQL
   ├── task dispatcher
   └── AI agent → skills → approval → run audit
```

Each domain uses `model` → `persistence` → `service` → `api` → `module`. The `ai` module splits into `provider`, `session`, and `governance` subdomains.

## Testing

```bash
zig build test
cd web && npm run typecheck && npm test && npm run build
scripts/run_e2e.sh
```

## License

[MIT](LICENSE) © Zenaipa contributors
