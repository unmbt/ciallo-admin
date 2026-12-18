# ADR-0002: 排除 BPMN 工作流、采用垂直切片与双数据库方言

- **状态**：Accepted
- **日期**：2026-12-18

## 1. 背景

`demo` 包含 Flowable 7 BPMN 引擎及大量 `ACT_*` / `wf_*` 表。本仓库定位为基于 `ciallo` 的轻量化企业级后台基座，需在功能完备度与维护复杂度之间取得平衡。

## 2. 决策

1. **不包含 Flowable BPMN**：明确不引入 BPMN 工作流引擎及相关表结构。
2. **8 个垂直切片与统一上下文**：`apps/admin-server` 按业务域划分为 `auth`、`rbac`、`dict`、`region`、`log`、`file`、`service_center`、`job_admin`，统一采用 `mount_<slice>_routes(api, slice_ctx)` 与 `App::guard_group` 集中鉴权（`rbac` 显式共享 `@auth.AuthContext`）。
3. **MySQL 5.7+ / SQLite 双目标数据库**：生产与联调兼容 MySQL 5.7.26+（`utf8mb4`、`ROW_FORMAT=DYNAMIC`，不使用 MySQL 8.0 专属语法），单测与零依赖本地开发使用 SQLite 3.24+；`admin-server` 唯一拥有 DDL 迁移权，`job-server` 共享同一 `DB_URL`。

## 3. 后果

- 数据库迁移与测试可在毫秒级 SQLite 内存库下完成，同时保持与 MySQL 5.7 生产环境等价；
- 跨方言冲突忽略必须统一经 `@common.insert_ignore_exec`（`OnConflict::DoNothing`），禁止在业务代码中手写方言分支。
