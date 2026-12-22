<div align="center">

# Zenaipa

**一个 Zig 二进制 + SolidJS 控制台，开箱即用的生产级管理平台。**

JWT 认证、后台任务、文件、审计、多租户，以及带人工审批的 AI 助手，本地即可跑起来。

[![CI](https://github.com/chy3xyz/zenaipa/actions/workflows/ci.yml/badge.svg)](https://github.com/chy3xyz/zenaipa/actions/workflows/ci.yml)
[![Zig](https://img.shields.io/badge/Zig-0.17.1-orange?logo=zig&logoColor=white)](https://ziglang.org)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![Version](https://img.shields.io/badge/version-0.4.0-blue)](CHANGELOG.md)

[English](README.md) · **简体中文**

![Zenaipa 概览](docs/images/dashboard.png)

</div>

Zenaipa 是一套可以克隆后直接运行的内部管理台。后端是基于 [zmodu](https://github.com/chy3xyz/zmodu) 与 [zent](https://github.com/chy3xyz/zent) 的 Zig HTTP 服务，前端是 SolidJS 单页应用。默认使用 SQLite，切换 PostgreSQL 只需一个环境变量。

## 为什么选择 Zenaipa

- **能力齐全。** 账号、邮箱验证、任务、上传、通知、缓存、租户、审计、概览和邮件模板一起交付。
- **AI 有人工闸门。** Provider、加密密钥、平台技能、流式聊天、配额，以及写操作审批队列。
- **默认安全。** 按 IP 登录限流、会话立即吊销、上传内容嗅探、生产 fail-closed、错误信息脱敏。
- **部署面小。** 后端单二进制、前端静态包、Docker、CI、优雅关闭和备份手册。

## 界面

| 用户管理 | AI 助手 |
| --- | --- |
| ![用户管理](docs/images/users.png) | ![AI 助手](docs/images/ai-chat.png) |

| 登录 | 个人资料 |
| --- | --- |
| ![登录](docs/images/signin.png) | ![个人资料](docs/images/profile.png) |

## 快速开始

前置条件：Zig **0.17.1**、Node.js **22**，以及编译 SQLite 所需的 C 工具链。

```bash
git clone https://github.com/chy3xyz/zenaipa.git
cd zenaipa

# API 监听 :8000，SQLite 文件为 zenaipa.db
zig build run

# 创建首个管理员
zig build
./zig-out/bin/zenaipa-admin create-admin --email admin@example.com --password 'YourPass123' --name Boss

# 控制台监听 :3001
cd web && npm install && npm run dev
```

打开 <http://localhost:3001>，用管理员账号登录。未配置 SMTP 时，验证和重置邮件会打印在 API 控制台。

完整步骤、Docker 和首次启动检查见 [docs/getting-started.md](docs/getting-started.md)。英文版在 [docs/en/getting-started.md](docs/en/getting-started.md)。

## 功能

**账号。** 注册、登录、重置密码、邮箱验证、JWT + PBKDF2、按 IP 限流，以及改密或管理员踢下线后的会话吊销。

**运维。** 持久化任务队列、SMTP 与控制台兜底、带 MIME 嗅探的文件上传、用户通知、LRU 缓存、租户隔离、审计 CSV 导出，以及 IP 白名单后的 Prometheus 指标。

**AI 助手。** OpenAI 兼容 Provider、AES-256-GCM 密钥存储、只读平台技能、需人工审批的 `notify.send`、流式推理、滚动配额、Bulkhead 和熔断。

**工程。** 启动时 schema 迁移、类型安全查询、39 个后端测试、22 个前端测试、`zig fmt` 和 `zmodu ci`。

## 文档

| 文档 | 内容 |
| --- | --- |
| [快速开始](docs/getting-started.md) | 前置条件、本地运行、管理员引导、Docker |
| [配置](docs/configuration.md) | 全部 `ZENAIPA_*` 变量和生产 fail-closed 规则 |
| [API](docs/api.md) | JSON 信封和路由表 |
| [开发指南](docs/development-guide.md) | 模块分层、事务、租户、测试陷阱 |
| [流式聊天](docs/streaming.md) | AI 助手的 SSE 契约 |
| [备份](docs/backup.md) | SQLite、PostgreSQL 和上传快照 |
| [更新日志](CHANGELOG.md) | 版本记录 |
| [参与贡献](CONTRIBUTING.md) | 分支、测试和 PR 要求 |
| [安全](SECURITY.md) | 如何报告漏洞 |
| [行为准则](CODE_OF_CONDUCT.md) | Issue 和 Pull Request 中的讨论规范 |

## 架构

```
浏览器（SolidJS）
   │  /api/v1   { code, msg, data }
   ▼
Zig HTTP 服务（zmodu）
   │  安全响应头 → 访问日志 → CORS → JWT → token 版本
   ▼
API → 服务 → 持久化（zent）→ SQLite / PostgreSQL
   ├── 任务调度器
   └── AI Agent → 技能 → 审批 → 运行审计
```

每个领域按 `model` → `persistence` → `service` → `api` → `module` 分层。`ai` 模块拆成 `provider`、`session`、`governance` 三个子域。

## 测试

```bash
zig build test
cd web && npm run typecheck && npm test && npm run build
scripts/run_e2e.sh
```

## 许可证

[MIT](LICENSE) © Zenaipa contributors
