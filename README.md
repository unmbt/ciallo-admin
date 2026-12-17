# unmbt/ciallo-admin

Enterprise full-stack administration monorepo (**MoonBit + pnpm workspace**) built on [`unmbt/ciallo`](../ciallo) `v0.5` (Waves 1–5, ADR-001 ~ ADR-025).

## Architecture Overview

```text
                        ┌─────────────────────────────┐
                        │  admin-pc (Vue 3 + Naive UI) │ :5173
                        │  admin-h5 (Vue 3 + Vant 4)   │ :5174
                        └──────────────┬──────────────┘
                                       │ Strict TS Eden Client (zero `any`, 128 ops / 16 tags)
                                       │ packages/api-client + packages/web-common
                                       ▼
┌────────────────────────────────────────────────────────────────────────────┐
│  apps/admin-server (Native & Node.js/Bun, :8080, OpenAPI /docs)            │
│  ├── Global: CORS, ConcurrencyGuard(503), TokenSessionBundle, OpLogHook    │
│  ├── Probes: /healthz, /readyz (DB + Redis), /metrics, /openapi.json       │
│  └── /api/v1 Slices:                                                       │
│      auth · rbac · dict · region (+streaming CSV/XLSX) · log ·             │
│      file (Local/Memory/S3 + Range 206/416) · service_center (HTTP Proxy) ·│
│      job_admin (Cron preview + manual trigger)                             │
└───────────────────────────────┬─────────────────────────────┬──────────────┘
                                │ Internal HTTP Trigger       │
                                ▼                             │
┌──────────────────────────────────────────────┐              │
│  apps/job-server (Native & Node.js/Bun :8082)│              │
│  CronRunner (@runtime.Lifecycle) + DB/Redis  │              │
│  distributed lock + sys_job_log recording    │              │
└───────────────────────┬──────────────────────┘              │
                        ▼                                     ▼
     ┌──────────────────────────────────────────────────────────────┐
     │  packages/server-common (31-table V1 migrations + seeds)     │
     │  • SQL: MySQL 5.7.26 / 8.0+ (pure MoonBit wire) OR SQLite    │
     │  • KV & Lock: Redis 3.0+ (RESP2) OR Standalone MemoryKv + DB │
     └──────────────────────────────────────────────────────────────┘
```

## Workspace Layout

```text
ciallo-admin/
├── moon.work                 # MoonBit multi-module workspace (server-common, admin-server, job-server, ../ciallo)
├── pnpm-workspace.yaml       # pnpm workspace + catalog version governance
├── ciallo.config.json        # @unmbt/ciallo-cli multi-app codegen & dual-target build orchestration
├── .env.example              # Copy to `.env` for local MySQL / Redis / SQLite / standalone configuration
├── docs/
│   └── architecture-blueprint.md
├── apps/
│   ├── admin-server/         # Admin REST API (Native + Node.js/Bun) with 8 vertical slices
│   ├── job-server/           # Independent CronRunner scheduler service (Native + Node.js/Bun)
│   ├── admin-pc/             # Vue 3 + TypeScript + Vite + Naive UI desktop console (:5173)
│   └── admin-h5/             # Vue 3 + TypeScript + Vite + Vant 4 mobile console (:5174)
└── packages/
    ├── server-common/        # Shared MoonBit DTOs (snake_case -> camelCase), 31-table migrations & seeds, dual-mode stores
    ├── api-client/           # Generated Eden TS SDK (`admin.client.ts`) + SafeAuth replay & raw upload/proxy helpers
    └── web-common/           # Shared frontend types, formatting/masking utils, and Vue composables (`useDict`, `usePermission`, etc.)
```

## Key Capabilities

- **End-to-End Type-Safe Contract (Zero Hand-Written DTOs)**: Backend DTOs use idiomatic MoonBit `snake_case` with `#ciallo.serde(rename_all="camelCase")`. `pnpm gen` embeds migrations, generates `*.schema.gen.mbt`, exports `apps/admin-server/openapi.json` (128 operations across 16 namespaces), and generates `packages/api-client/src/generated/admin.client.ts` for strict `vue-tsc` checking across `admin-pc` and `admin-h5`.
- **Dual Persistence & Dual Runtime**:
  - **SQL**: Official pure MoonBit `unmbt/ciallo-driver-mysql` (MySQL 5.7.26+ & 8.0+, Native + Node.js/Bun) OR zero-setup SQLite (`:memory:` or file path).
  - **KV & Distributed Lock**: Optional Redis 3.0+ (`REDIS_URL=redis://127.0.0.1:6379`, RESP2 default) OR standalone zero-Redis mode (`MemoryKv` + SQL `sys_job_lease`).
  - **Enterprise ORM Hooks**: `BlockAttackHook` + `AuditHook` (`created_by`/`updated_by`, millisecond timestamps) + `SoftDeleteHook(ZeroOrId)` (`deleted = 0 / deleted = id`).
- **Security & Observability**: Stateful `TokenSessionBundle` (SHA-256 KV key isolation, sliding TTL, full-session revocation), RBAC fine-grained permission guards, `403 SAFE_AUTH_REQUIRED` one-time secondary password verification with automatic frontend replay, `AeadKeyRing` credential encryption at rest, Unicode-safe PII masking, `concurrency_limit_guard` (`503` + `X-Trace-Id`), and `op_log_around_hook` audit trails.

## Default Dev Credentials

On first startup, `init_admin_database` idempotently applies all 31 tables and seeds starter data (RBAC roles, 77 menu/permission entries, starter dictionaries, `local-default` storage, and 3 scheduled jobs):

- **Username**: `admin`
- **Password**: `admin123` (override via `ADMIN_INIT_PASSWORD` before first seed)

## Quick Start

### 1. Install Dependencies & Configure Environment

```bash
pnpm install
cp .env.example .env
# Edit `.env`:
# - Set DB_URL=mysql://demo:123456@127.0.0.1:3306/demo?sslmode=disable for MySQL (or leave :memory:/sqlite:// for SQLite)
# - Uncomment REDIS_URL=redis://127.0.0.1:6379 for Redis mode, or leave unset for standalone MemoryKv mode
```

### 2. Regenerate Full-Stack Contracts

```bash
pnpm gen          # Embeds MySQL+SQLite migrations, schemas, openapi.json, and Eden TS client
pnpm gen:check    # CI drift gate (fails if any generated artifact is stale)
```

### 3. Run Development Servers

```bash
# Admin Backend (http://127.0.0.1:8080, OpenAPI UI: http://127.0.0.1:8080/docs)
pnpm dev:admin-server        # Native binary runtime
pnpm dev:admin-server:js     # Node.js / Bun runtime

# Independent Job Scheduler (http://127.0.0.1:8082)
pnpm dev:job-server          # Native binary runtime
pnpm dev:job-server:js       # Node.js / Bun runtime

# Frontends (Vite dev server proxies /api, /healthz, /readyz -> http://127.0.0.1:8080)
pnpm dev:pc                  # Admin PC (http://localhost:5173)
pnpm dev:h5                  # Admin H5 (http://localhost:5174)
```

### 4. Production Builds

```bash
pnpm build:server:native     # Native release binaries for admin-server + job-server
pnpm build:server:js         # Node.js/Bun ESM builds for admin-server + job-server
pnpm build:server            # Both Native & JS server builds
pnpm build:web               # Production Vite builds for admin-pc + admin-h5
```

## Verification & Acceptance Gates

```bash
# 1. Backend lint, format, codegen drift, and --deny-warn check (Native & JS)
pnpm lint:server

# 2. Backend tests (standalone SQLite + MemoryKv)
pnpm test:server             # Native (server-common, admin-server, job-server)
pnpm test:server:js          # JS Node.js (server-common, admin-server, job-server)
pnpm test:server:slices      # All 8 admin-server vertical-slice test suites (Native & JS)

# 3. Live MySQL 5.7.26 / 8.0 + Live Redis 3.0+ E2E
CIALLO_TEST_MYSQL_URL="mysql://demo:123456@127.0.0.1:3306/demo?sslmode=disable" \
CIALLO_TEST_REDIS_URL="redis://127.0.0.1:6379" \
  pnpm test:server && \
CIALLO_TEST_MYSQL_URL="mysql://demo:123456@127.0.0.1:3306/demo?sslmode=disable" \
CIALLO_TEST_REDIS_URL="redis://127.0.0.1:6379" \
  pnpm test:server:js

# 4. Frontend strict TypeScript checks, unit tests, and production builds
pnpm typecheck
pnpm test:web
pnpm build:web
```
