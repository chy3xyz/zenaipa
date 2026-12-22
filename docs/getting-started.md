# 快速开始

本文说明如何在本机跑起 Zenaipa，并完成第一次登录。英文版见 [docs/en/getting-started.md](en/getting-started.md)。

## 前置条件

| 工具 | 版本 | 用途 |
| --- | --- | --- |
| [Zig](https://ziglang.org/download/) | 0.17.1 | 编译后端和测试 |
| Node.js | 22 | 前端开发与构建 |
| C 编译器与 SQLite 开发包 | 系统自带即可 | 默认 SQLite 驱动 |
| Git | 任意近期版本 | 拉取按 tag 锁定的 zent / zmodu |

可选：Docker，用于构建 API 镜像。PostgreSQL 仅在 `ZENAIPA_DB_DRIVER=postgres` 时需要。

## 启动

```bash
git clone https://github.com/chy3xyz/zenaipa.git
cd zenaipa
zig build run
```

默认监听 `8000`，数据库文件是当前目录的 `zenaipa.db`。健康检查：

```bash
curl -s http://127.0.0.1:8000/health/live
```

另开一个终端创建管理员：

```bash
zig build
./zig-out/bin/zenaipa-admin create-admin \
  --email admin@example.com \
  --password 'YourPass123' \
  --name Boss
```

再启动前端：

```bash
cd web
npm install
npm run dev
```

浏览器打开 <http://localhost:3001>，使用上面的管理员邮箱和密码登录。开发服务器会把 `/api` 代理到 `127.0.0.1:8000`。

未配置 SMTP 时，验证邮件和重置邮件打印在 API 进程的控制台，不会真正发出。

## 第一次使用

1. 在「用户管理」里确认管理员已验证。
2. 公开注册的新用户固定进入默认租户。要把用户放到其他租户，使用已登录的管理端 `POST /api/v1/users`。
3. 使用 AI 助手前，先设置 `ZENAIPA_AI_KEY_SECRET`，再到「AI 管理」添加 OpenAI 兼容 Provider。
4. 生产环境必须显式设置 `ZENAIPA_JWT_SECRET`，并把 `ZENAIPA_CORS_ORIGINS` 改成具体来源。完整变量见 [配置](configuration.md)。

## Docker

```bash
docker build -t zenaipa .
docker run --rm -p 8000:8000 \
  -e ZENAIPA_JWT_SECRET='replace-with-a-long-secret' \
  -v zenaipa-data:/data \
  zenaipa
```

镜像构建前端静态资源，并启动 API。生产环境把 `web/dist` 放到静态主机，并把 `/api` 反代到容器。数据卷和备份见 [备份](backup.md)。

## 下一步

- 查接口：[API](api.md)
- 加业务模块：[开发指南](development-guide.md)
- 跑测试：`zig build test`，以及 `cd web && npm test`
