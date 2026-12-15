# ciallo-admin Workspace Agent Guide

本仓库采用 **MoonBit (`moon.work`) + pnpm (`pnpm-workspace.yaml`)** 混合 Monorepo 架构，基于同级 `../ciallo` 框架开发。

## 核心工程约定

1. **协议与命名**：
   - 前后端统一采用 `ciallo` 原生 REST + RFC 9457 `ProblemDetails`，不包装 `{ code, message, data }` 外壳；
   - MoonBit DTO 使用 `snake_case` 字段并标注 `#ciallo.schema` + `#ciallo.serde(rename_all="camelCase")`，严禁同时挂载 `#derive(ToJson, FromJson)`；
   - 前端严禁手写接口类型，统一经 `pnpm gen` 更新 `packages/api-client/src/generated/admin.client.ts` 并通过 `pnpm gen:check` 门禁。
2. **数据层与安全**：
   - 所有业务表变更通过 `packages/server-common` 的 `enterprise_hooks()`（`AuditHook` + `BlockAttackHook` + `SoftDeleteHook(ZeroOrId)`）；
   - 同时保证 Native 与 Node.js/Bun 双目标编译与运行，支持 `DB_URL=mysql://...` 与 SQLite 单测。
3. **验证门禁**：
   - `pnpm gen:check`
   - `pnpm lint:server`
   - `pnpm test:server`
   - `pnpm typecheck`
   - `pnpm build:web`
