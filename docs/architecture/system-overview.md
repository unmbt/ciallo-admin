# 系统概览

`unmbt/ciallo-admin` 是基于 `../ciallo` v0.5 的混合 Monorepo（`moon.work` + `pnpm-workspace.yaml`）企业级后台管理系统，支持 **Native** 与 **Node.js / Bun** 双目标运行，以及 **MySQL 5.7+ / SQLite** 双数据库方言。

## 1. 仓库拓扑

| 路径 | 角色 | 技术栈 |
| :--- | :--- | :--- |
| `packages/server-common` | 后端公共库（DB 工厂、ORM Hooks、迁移/种子、租约、通用辅助、DTO） | MoonBit（Native + JS） |
| `apps/admin-server` | 主后台 API 服务（8 个垂直切片 + OpenAPI/Scalar `/docs`） | MoonBit + `ciallo` |
| `apps/job-server` | 独立定时任务调度服务（`CronRunner` + DB/Redis 租约） | MoonBit + `ciallo-queue` |
| `packages/api-client` | Eden TS 强类型 API 客户端（零手写接口类型）与 Raw 请求封装 | TypeScript + Vitest |
| `packages/web-common` | 前端共享 Composables、工具函数与类型 | Vue 3 + TypeScript + Vitest |
| `apps/admin-pc` | PC 管理端 | Vue 3 + Naive UI + UnoCSS + Vite |
| `apps/admin-h5` | 移动端 H5 管理端 | Vue 3 + Vant 4 + UnoCSS + Vite |

## 2. 后端 8 个垂直切片（`apps/admin-server`）

- `auth`：登录/登出、当前用户与权限菜单、SafeAuth 二级验证。
- `rbac`：用户、角色（展示用树 + `data_scope`，无权限继承）、菜单与授权，共享 `@auth.AuthContext`。
- `dict`：字典类型、树形字典项、有效候选查询与乐观锁版本控制。
- `region`：行政区划树/闭包表、候选查询与异步 CSV/XLSX 预览导入。
- `file`：多命名实例 `BlobRegistry`（Local/S3）、流式上传下载与 RFC 9110 `Range` 预览。
- `log`：操作日志（`sys_op_log`）、登录日志（`sys_login_log`）与行为日志批量/Beacon 上报（`sys_action_log`）。
- `job_admin`：任务管理台、Cron 预览与转发触发 `job-server` 内部接口。
- `service_center`：第三方服务/接口/结构配置、`AeadKeyRing` 凭据加密、SSRF 校验与动态流式代理/调试网关。

## 3. 运行时与可观测性

- **ORM 与健康检查**：`admin-server` 与 `job-server` 均通过 `@orm_plugin.OrmBundle` 注入 `db_key`、关闭生命周期与 `SqlHealthCheck`；`admin-server` 在启用 Redis 时附加 `@redis_plugin.RedisHealthCheck`；直接调用 `@actuator.mount_actuator(app)` 暴露 `/healthz`、`/readyz`、`/metrics`。
- **会话与存储**：有状态 `TokenSessionBundle` 配合 Redis（`RedisKvStore` / `RedisLock`）或零 Redis 回退（`MemoryKv` / `sys_job_lease` DB 租约）。
- **反向代理信任**：Native/JS 入口统一使用 `@ciallo` 的 `TrustProxyOptions` 与 `serve(app, options~)`。

## 4. 关键参考

- [API 契约](api-contracts.md)
- [数据库结构说明](database-schema.md)
- [架构决策记录](../decisions/README.md)
- [后端规范](../后端规范.md) · [前端规范](../前端规范.md) · [数据库表设计规范](../数据库表设计规范.md)
