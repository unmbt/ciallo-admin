# ciallo-admin Workspace Agent Guide

本仓库采用 **MoonBit (`moon.work`) + pnpm (`pnpm-workspace.yaml`)** 混合 Monorepo 架构，基于同级 `../ciallo` 框架开发。

## 文档导航（SDD）

- **架构与决策**：[`docs/architecture/system-overview.md`](docs/architecture/system-overview.md) · [`docs/architecture/api-contracts.md`](docs/architecture/api-contracts.md) · [`docs/architecture/database-schema.md`](docs/architecture/database-schema.md) · [`docs/decisions/README.md`](docs/decisions/README.md) · [`docs/architecture-blueprint.md`](docs/architecture-blueprint.md)
- **开发规范**：[`docs/后端规范.md`](docs/后端规范.md) · [`docs/数据库表设计规范.md`](docs/数据库表设计规范.md) · [`docs/前端规范.md`](docs/前端规范.md)
- **前端应用设计**：[`apps/admin-pc/docs/design.md`](apps/admin-pc/docs/design.md) · [`apps/admin-h5/docs/design.md`](apps/admin-h5/docs/design.md)
- **规格模板与规划**：[`docs/specs/_template/`](docs/specs/_template/requirements.md) · [`docs/next-plan.md`](docs/next-plan.md)

## 核心工程约定

1. **协议与命名**：
   - 前后端统一采用 `ciallo` 原生 REST + RFC 9457 `ProblemDetails`，不包装 `{ code, message, data }` 外壳；
   - MoonBit DTO 使用 `snake_case` 字段并标注 `#ciallo.schema` + `#ciallo.serde(rename_all="camelCase")`，严禁同时挂载 `#derive(ToJson, FromJson)`；
   - 前端严禁手写接口类型，统一经 `pnpm gen` 更新 `packages/api-client/src/generated/admin.client.ts` 并通过 `pnpm gen:check` 门禁。
2. **后端与数据层**：
   - 详见 [`docs/后端规范.md`](docs/后端规范.md) 与 [`docs/数据库表设计规范.md`](docs/数据库表设计规范.md)；
   - 所有切片统一采用 `mount_<slice>_routes(api, slice_ctx)` 与 `App::guard_group` 集中鉴权；
   - 所有业务表变更通过 `packages/server-common` 的 `enterprise_hooks()`（`AuditHook` + `BlockAttackHook` + `SoftDeleteHook(ZeroOrId)`）；跨方言冲突忽略统一走 `@common.insert_ignore_exec`；
   - 严禁直接运行 `moon fmt packages/server-common`（会改写 `*.schema.gen.mbt`），使用 `node scripts/fmt-check-common.mjs` 或 `moonfmt -w`；
   - 同时保证 Native 与 Node.js/Bun 双目标编译与运行，支持 `DB_URL=mysql://...` 与 SQLite 单测。
3. **验证门禁**：
   - `pnpm lint:server`（含 `gen:check`、格式化与双目标 `moon check --deny-warn`）
   - `pnpm test:server && pnpm test:server:js && pnpm test:server:slices`
   - `pnpm lint:web && pnpm typecheck && pnpm test:web && pnpm build:web`

## 前端开发（apps/admin-pc / admin-h5）

- 开发前**必须**阅读并严格遵循 [`docs/前端规范.md`](docs/前端规范.md)（来源 demo 工程，已适配本工程）。
- 硬性红线（ESLint 强制）：**严禁手写 `NModal` / `NDrawer`**（统一 `DataTable` 内置弹窗 `doOpen` / `doOpenDetail`、`CommonModal`、`useModal()`、`DetailDrawer`）；严禁 `NTag`；页面严禁裸写 `NDataTable` / `NPagination`；严禁显式 import 自动引入项与 `@/utils/*` / `@/hooks/*` 深层路径；按钮禁 `tiny` / `secondary` / `type="default"`。
- 自底向上：`types` → `api`（`@ciallo-admin/api-client`）→ `stores`（按需）→ 公共组件检索复用 → `pages`。
