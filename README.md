# unmbt/ciallo-admin

企业级全栈管理中台 Monorepo（**MoonBit + pnpm 混合 Workspace**），基于 [`unmbt/ciallo`](../ciallo) v0.5（Wave 1 + Wave 2）构建，参考 `demo-starter` 的前后端一体化工程布局。

## 目录结构

```text
ciallo-admin/
├── moon.work                 # MoonBit 多模块工作区（server-common + admin-server + job-server + ../ciallo）
├── pnpm-workspace.yaml       # pnpm 工作区 + catalogs 统一版本治理
├── ciallo.config.json        # @unmbt/ciallo-cli 多应用契约生成与双目标构建编排
├── apps/
│   ├── admin-server/         # 管理后端服务（Native + Node.js/Bun 双入口，支持 MySQL 5.7/8.0 & SQLite）
│   ├── job-server/           # 独立定时任务服务（Native + Node.js/Bun 双入口）
│   ├── admin-pc/             # Vue 3 + TypeScript + Vite + Naive UI 管理端
│   └── admin-h5/             # Vue 3 + TypeScript + Vite + Vant 移动端
└── packages/
    ├── server-common/        # 共享 MoonBit DTO（snake_case -> camelCase 自动映射）与数据库/Hook 工厂
    ├── api-client/           # 共享 Eden TypeScript 客户端（零手写 DTO，严格类型检查）
    └── web-common/           # 共享前端工具与权限 Hook
```

## 核心特性

- **全链路类型契约闭环**：MoonBit 后端 DTO 坚持惯用 `snake_case`，通过 `#ciallo.serde(rename_all="camelCase")` 由 `ciallo-gen` 自动生成匹配的 `Schema` / `ToJson` / `FromJson`，再经 OpenAPI 3.1 + `ciallo-gen eden --target ts --with-runtime` 输出到 `@ciallo-admin/api-client`，供 `admin-pc` / `admin-h5` 全链路 `vue-tsc` 零 `any` 校验；
- **MySQL 5.7/8.0 + SQLite 双持久化**：支持通过 `DB_URL=mysql://user:pass@127.0.0.1:3306/demo?sslmode=disable` 直连 MySQL（`unmbt/ciallo-driver-mysql`），或默认使用 SQLite 本地/内存库快速启动与单测；
- **企业级 ORM 拦截链**：内置 `AuditHook`（`created_by`/`updated_by` + 毫秒时间戳）、`BlockAttackHook`（拦截无 `WHERE` / 恒真全表写）与 `SoftDeleteHook(ZeroOrId)`（`deleted = 0 / deleted = id` 防 MySQL 联合唯一索引冲突）。

## 快速启动

```bash
# 1. 安装 pnpm 依赖
pnpm install

# 2. 生成全链路契约（Schema + OpenAPI + Eden TS）
pnpm gen

# 3. 后端单测（Native / JS）与前端严格类型检查
pnpm test:server
pnpm typecheck

# 4. 启动管理后端（默认 SQLite 内存库；可设 DB_URL=mysql://... 切 MySQL）
pnpm dev:admin:server       # Native 运行时（http://127.0.0.1:8080，文档 /docs）
pnpm dev:admin:server:js    # Node.js / Bun 运行时

# 5. 启动前端（另开终端）
pnpm dev:admin:pc           # http://localhost:5173
pnpm dev:admin:h5           # http://localhost:5174
```
