# Getting started

This page starts Zenaipa locally and completes the first sign-in. The Chinese version is [docs/getting-started.md](../getting-started.md).

## Prerequisites

| Tool | Version | Why |
| --- | --- | --- |
| [Zig](https://ziglang.org/download/) | 0.17.1 | Backend and tests |
| Node.js | 22 | Frontend dev server and build |
| C compiler and SQLite development headers | Whatever the OS provides | Default SQLite driver |
| Git | Any recent version | Fetch the pinned zent and zmodu tags |

Docker is optional and builds the API image. PostgreSQL is required only when `ZENAIPA_DB_DRIVER=postgres`.

## Run

```bash
git clone https://github.com/chy3xyz/zenaipa.git
cd zenaipa
zig build run
```

The API listens on port `8000`. The SQLite file is `zenaipa.db` in the current directory. Health check:

```bash
curl -s http://127.0.0.1:8000/health/live
```

In another terminal, create the administrator:

```bash
zig build
./zig-out/bin/zenaipa-admin create-admin \
  --email admin@example.com \
  --password 'YourPass123' \
  --name Boss
```

Then start the console:

```bash
cd web
npm install
npm run dev
```

Open <http://localhost:3001> and sign in with that email and password. The dev server proxies `/api` to `127.0.0.1:8000`.

Without SMTP, verification and reset mail is printed on the API console and is not delivered.

## First use

1. Confirm the administrator is verified on the Users page.
2. Public registration always joins the default tenant. To place a user in another tenant, call authenticated `POST /api/v1/users`.
3. Before using the AI assistant, set `ZENAIPA_AI_KEY_SECRET`, then add an OpenAI-compatible provider on the AI admin page.
4. Production must set `ZENAIPA_JWT_SECRET` explicitly and replace `ZENAIPA_CORS_ORIGINS=*` with concrete origins. The full list is in [Configuration](configuration.md).

## Docker

```bash
docker build -t zenaipa .
docker run --rm -p 8000:8000 \
  -e ZENAIPA_JWT_SECRET='replace-with-a-long-secret' \
  -v zenaipa-data:/data \
  zenaipa
```

The image builds the frontend bundle and starts the API. It does not serve the SPA. In production, host `web/dist` separately and proxy `/api` to the container. Volumes and backups are in the Chinese [backup playbook](../backup.md).

## Next

- Routes: [API](api.md)
- New modules: [development guide](../development-guide.md) (Chinese)
- Tests: `zig build test`, and `cd web && npm test`
