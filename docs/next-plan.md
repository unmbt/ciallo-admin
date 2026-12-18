# unmbt/ciallo-admin 架构、安全、规范与 DX 改进计划（Next Plan）

> **对照基线**：企业级参照工程 `demo`（Java 21 / Spring Boot 3.5 / Vue 3）与上游 `../ciallo` v0.5（Round 3 已有能力 + Round 4 规划）  
> **保留的既有优势**：继续坚持原生 REST + RFC 9457 `ProblemDetails`（不包装 `{ code, message, data }` 外壳）、`ciallo-gen eden --target ts --with-runtime` 零手写前端接口类型、Native + Node.js/Bun 双目标运行，以及 ESLint 中已加强的 `vue/no-restricted-html-elements` 与内联 `zh-CN`/`en-US` 文案禁令。  
> **当前状态**：`Completed`（Wave 1–4 全部 `CA-01` ~ `CA-13` 已完成并通过交付验收门禁）

---

## 0. 总体分批路线与任务矩阵

| Wave | Task | 优先级 | 依赖 `ciallo` R4 | 归属范围 | 核心交付 |
| :--- | :--- | :---: | :---: | :--- | :--- |
| **Wave 1** | `CA-01` | **P0** | 否 | `apps/admin-server/{rbac,file,service_center,job_admin}` | 补齐写操作数据库事务，消除 `replace_user_roles` N+1 查询 |
| **Wave 1** | `CA-02` | **P0** | 否 | `apps/{admin-server,job-server}` | 封堵 `SafeAuth` 绕过、内部接口 fail-open & 时序比较、IP 伪造、动态代理 SSRF；启用 `repeat_submit_guard` |
| **Wave 1** | `CA-03` | **P0** | 否 | `apps/{admin-server,job-server}`、`packages/server-common` | 配置密钥切换 `@config.Secret[String]`、生产弱密钥/CORS fail-fast、Snowflake `worker_id` 可配置 |
| **Wave 1** | `CA-04` | **P0** | 否 | `apps/{admin-server,job-server}`、`packages/server-common` | 修复 `/readyz` 重复探活、SQLite 转义、`truncate_utf16`、`parse_id_param` 400→422、收敛 70 处静默吞错与未类型化响应 |
| **Wave 1** | `CA-05` | **P0** | 否 | `package.json`、`eslint.config.ts` | 修复 `lint:server` 漏检 `server-common`；修复 ESLint flat config 规则覆盖并恢复相对 `demo` 回退项 |
| **Wave 2** | `CA-06` | **P1** | 否 | `apps/{admin-server,job-server}`、`packages/server-common` | 切换 `ciallo` 既有能力：`OrmBundle`、`App::guard_group`、`ConfigLoader::load_as`、`InsertAst.on_conflict` |
| **Wave 2** | `CA-07` | **P1** | 否 | `apps/{admin-server,job-server}`、`packages/server-common` | 消除内部重复代码（`cfg_*`/`DbHealthCheck`/`and_expr`/`extract_client_ip`/启动样板），统一 `mount_*_routes` 签名 |
| **Wave 2** | `CA-08` | **P1** | 否 | 根目录、`.github/`、`packages/*` | 补齐 git hooks / `commitlint` / `mise.toml` / `devEngines` / CI、`turbo` 接入、动态切片测试、脚本整理与单测统一 |
| **Wave 2** | `CA-09` | **P1** | 否 | `docs/`、`apps/admin-{pc,h5}/docs/` | 补齐 SDD 文档体系（后端规范、建表规范、`architecture/`、`decisions/`、`specs/`、`design.md`）并更新过期蓝图 |
| **Wave 3** | `CA-10` | **P1** | 是（R4 W1–W4） | `apps/*`、`packages/server-common`、`ciallo.config.json` | 删除已上收 `ciallo` 的后端垫片（SHA-256、204 路由、`err_*`、Redis URL、探针、盐、脱敏、JS env、锁、Cron、迁移配置） |
| **Wave 3** | `CA-11` | **P1** | 是（R4 `TASK-10`） | `packages/api-client/src/index.ts` | 基于 Eden `client.raw` 重构 `createAdminRawClient` 与 `invokeProxyRaw`，补齐 `timeoutMs` 与钩子，删除冗余重导出 |
| **Wave 4** | `CA-12` | **P2** | 部分（R4 `TASK-12`） | `packages/server-common`、`apps/admin-server/*` | 真正落实垂直切片：业务 DTO 下沉、拆分超长 `routes.mbt`、逐步用 ORM DSL 收口 132 处裸 SQL |
| **Wave 4** | `CA-13` | **P2** | 部分（R4 `TASK-11`） | `apps/admin-{pc,h5}` | `admin-pc` 单测齐平（3 → 19+）、`admin-h5` 功能与目录命名齐平（`pages/`/`store/`）、接入 `ciallo dev` 热重启 |

---

## 1. 分项详细计划

### Wave 1（P0，立即可做）：安全、正确性与门禁止血

#### - [x] `CA-01` [P0] 补齐数据库事务与消除 N+1 查询
- **定位**：`apps/admin-server/rbac/{users,roles,menus}.mbt`、`file/`、`service_center/`、`job_admin/`
- **现状问题**：全仓 `.transaction(` 仅出现在 `dict/routes.mbt`、`region/routes.mbt`、`region/import_service.mbt`（19 处）。`rbac/users.mbt` 中：
  - `replace_user_roles` 在无事务下执行 `DELETE FROM sys_user_role` + 循环 `INSERT` + `bump_rbac_revision`，中途失败会导致用户权限丢失；且角色存在性校验为循环内逐条 `SELECT`（N+1）。
  - `PUT /system/users/:id` 与 `DELETE /system/users/:id` 的主表更新/软删、关联表清理与 revision 递增均未包裹在事务内。
- **改造内容**：
  1. 为 `replace_user_roles`、`PUT /system/users/:id`、`DELETE /system/users/:id` 及 `roles.mbt`/`menus.mbt` 中的多表写操作补齐事务（会话吊销等外部副作用留在事务提交成功之后）。
  2. 将 `replace_user_roles` 的角色存在性校验改为单次 `IN (...)` 批量查询 + 数量/集合比对。
  3. 同步审计 `file/`、`service_center/`、`job_admin/` 跨表写操作并补齐事务。
- **验收标准**：新增/更新单测验证中途报错回滚后关联表与 revision 保持一致；`pnpm test:server` 与 `pnpm test:server:slices` 通过。

#### - [x] `CA-02` [P0] 封堵认证、权限、内部接口与代理安全漏洞
- **定位**：`apps/admin-server/rbac/users.mbt`、`apps/admin-server/cmd/{native,node}/main.mbt`、`apps/admin-server/auth/routes.mbt`、`apps/admin-server/log/audit.mbt`、`apps/admin-server/service_center/`、`apps/job-server/app.mbt`
- **现状问题**：
  - `PUT /system/users/:id` 允许提交 `status=0` 禁用用户，未校验 `require_safe_once`，绕过了 `PUT /system/users/:id/status` 的二级验证。
  - `job-server` `verify_internal_token` 在 `JOB_INTERNAL_TOKEN` 为空时直接放行（fail-open），且使用 `provided != expected`（非常量时间比较）。
  - `extract_client_ip` 盲信 `X-Forwarded-For` / `X-Real-IP` 请求头，存在 IP 伪造风险。
  - `service_center` 动态代理未见对上游 `base_url` 的 SSRF/内网/回环/元数据地址校验。
  - `repeat_submit_guard` 在全仓使用次数为 **0**。
- **改造内容**：
  1. `PUT /system/users/:id` 禁止直接变更 `status`（或仅在 `status == 0` 时调用 `sessions.consume_safe_token` 并与 `PUT /status` 保持一致）。
  2. `job-server` `verify_internal_token` 改为 **fail-closed**（空 token 拒绝启动或返回 503/401，仅在显式 `ALLOW_INSECURE_DEV=true` 时允许），比对改为 `@crypto.constant_time_equal`。
  3. 服务端入口按配置透传 `trust_proxy` / `trusted_proxy_cidrs`，业务层统一读取 `@ciallo.remote_addr_key`。
  4. `service_center` 新增/更新 `sc_service` 与代理转发前校验 `base_url`：仅允许 `http`/`https`，默认拒绝回环、私有网段（RFC 1918/4193）、链路本地（含 `169.254.169.254`），并提供可选显式域名/CIDR 白名单配置。
  5. 为高频敏感写接口（创建用户/角色/菜单/字典/任务、触发任务、代理保存等）挂载 `@resilience.repeat_submit_guard`。
- **验收标准**：针对上述 5 类安全场景补充自动化负向单测（未过 `SafeAuth` 返 403、空 token 拒绝、伪造 `X-Forwarded-For` 无效、内网 `base_url` 被拒、短时重复提交返 409/429）。

#### - [x] `CA-03` [P0] 配置密钥保护与生产 Fail-Fast
- **定位**：`apps/admin-server/app.mbt`、`apps/job-server/config.mbt`、`packages/server-common/helpers.mbt`
- **现状问题**：`AdminServerConfig` 与 `JobServerConfig` 均 `#derive(Debug, Eq)`，但 `aead_master_key`、`admin_init_password`、`job_server_token`、`internal_token` 为明文 `String`；默认弱密钥/弱密码与 `cors_allow_localhost_any_port=true` 缺生产环境拒启校验；Snowflake `worker_id` 硬编码为 1（`admin-server`）和 2（`job-server`）。
- **改造内容**：
  1. 敏感字段切换为 `@config.Secret[String]`（并核对日志/调试输出不再打印明文）。
  2. 新增 `APP_ENV`（默认 `development`）；当 `APP_ENV=production` 时，若使用默认弱密钥/密码、空 `JOB_INTERNAL_TOKEN` 或 `cors_allow_localhost_any_port=true`，启动阶段直接 fail-fast 报错退出。
  3. 新增 `WORKER_ID` 环境变量配置（校验有效范围）注入 `IdFactory`。
- **验收标准**：单测验证 `Debug` 输出不含密钥明文、`production` 下默认配置启动报错、自定义 `WORKER_ID` 生效。

#### - [x] `CA-04` [P0] 修复运行时正确性缺陷与收敛吞错
- **定位**：`apps/admin-server/app.mbt`、`packages/server-common/{migrate,helpers}.mbt`、`apps/admin-server/log/sanitize.mbt`、`apps/job-server/app.mbt`
- **改造内容**：
  1. **修复 `/readyz` 重复探活**：`admin-server/app.mbt` 仅保留 `app.register_health_check(probe)`，不再同时传 `ActuatorOptions.extra_checks`（待 `ciallo` R4 `TASK-02` 落地后亦受去重兜底）。
  2. **修复 `migrate.mbt` SQLite 转义**：`sql_escape_literal` 按方言区分，SQLite 仅将 `'` 转义为 `''`，不把 `\` 转义为 `\\`；同时移除 `hash_password` 失败静默回退 `"$argon2id$locked"`，改为显式 `raise`。
  3. **修复 `sanitize.mbt` 截断**：`truncate_utf16` 改为按 Unicode 标量值截断（避免劈开代理对）。
  4. **对齐 `parse_id_param` 状态码**：将非法的路径/查询 ID 从 `400` 统一为 `422`（或与前后端契约/文档明确同步），并与 `ciallo` 约定保持一致。
  5. **收口 70 处 `catch { _ =>` 静默吞错**：优先排查 `.env` 解析失败（`app.mbt` / `job-server/config.mbt` 应 fail-fast）、`StorageSyncLifecycle.on_start` 同步失败（至少记录错误日志或按配置 fail-fast）、会话吊销与任务锁/日志写入失败（记录结构化日志而非静默丢弃）。
  6. **`job-server` 内部接口 DTO 化**：`POST /api/v1/internal/jobs/sync` 用 `#ciallo.schema` 响应 DTO 替代手拼 `Json::object`。
  7. 核查 `UserItem` 列表查询，避免 `find_page` 隐式 `SELECT *` 把 `password_hash` 拉出数据库。
- **验收标准**：对应单测覆盖 `/readyz` 仅执行一次、SQLite 含反斜杠种子、emoji 截断、`.env` 语法错报错、`pnpm gen:check` 通过。

#### - [x] `CA-05` [P0] 修复门禁漏网与 ESLint 回退
- **定位**：`package.json`、`eslint.config.ts`
- **现状问题**：
  - `lint:server` 的 `moon fmt --check` 漏了 `packages/server-common`。
  - `eslint.config.ts` 第 221 行 `no-restricted-syntax` 在 flat config 中覆盖了第 212 行对 `useStore` 的禁令；且相对 `demo` 回退了多项规则。
- **改造内容**：
  1. `package.json` `lint:server` 补全 `packages/server-common` 到 `moon fmt --check`。
  2. `eslint.config.ts`：
     - 合并第 212 行与第 221 行 `no-restricted-syntax`，确保 `apps/admin-pc/src/{pages,components}/` 下两条规则同时生效；
     - 恢复 `unocss: true`（附 `**/*.md/**` 关闭 `unocss/order*`）、`formatters`（css/html/markdown）、`import-x/order`；
     - 恢复 `sonarjs/no-hardcoded-passwords: 'warn'` 并评估恢复 `cognitive-complexity` / `no-nested-conditional`；
     - 将 `pnpm/json-enforce-catalog: 'off'` 收窄回仅根 `package.json`；
     - 恢复 `localStorage` / `sessionStorage`（及 `window.*`）禁令、`@web/common/utils` & `@web/common/hooks` 直接引用禁令、`DataTable` 的 `@search` 与 `:page-size(s)` AST 禁令；
     - 将基础规范与 Vant 自动引入 / `van-dialog` / `van-popup` 约束扩展到 `apps/admin-h5/**`。
  3. 同步修复启用上述规则后暴露的前端违规代码。
- **验收标准**：`pnpm lint:web` 与 `pnpm lint:server` 零报错通过。

---

### Wave 2（P1，立即可做）：复用 `ciallo` 既有能力与补齐工程基建

#### - [x] `CA-06` [P1] 切换到 `ciallo` 既有能力
- **定位**：`apps/{admin-server,job-server}`、`packages/server-common`
- **改造内容**：
  1. 接入 `@orm_plugin.OrmBundle`（`db_key`、`on_close`、`actor_id_extractor`），移除自定义 `admin_db_key`、`DatabaseLifecycle` 与各处手写 `db_with_actor`。
  2. 各切片路由统一改用 `App::guard_group(prefix~, bearer_auth=true, before_handle~)` 消除重复权限/鉴权声明。
  3. 将 `AdminServerConfig` 与 `JobServerConfig` 接入 `ConfigLoader::load_as`（在 `ciallo` R4 `TASK-01` 落地前保留最小 CSV 拆分适配，落地后彻底删掉）。
  4. 将 6 个文件中 **14 处**手写 `INSERT IGNORE` / `INSERT OR IGNORE` 方言分支迁移为 `InsertAst(on_conflict=...)` / `Db::insert_many` / `Db::upsert`。
- **验收标准**：`guard_group` 覆盖全部受保护切片；`INSERT IGNORE` 手写分支归零（`migrate.mbt` 除外或一并迁出）；全量服务端测试通过。

#### - [x] `CA-07` [P1] 消除内部重复代码与统一切片约定
- **定位**：`packages/server-common/`、`apps/{admin-server,job-server}/`
- **改造内容**：
  1. 将 `and_expr`（4 处）、`extract_client_ip`（2 处，改为封装 `remote_addr_key`）、`DbHealthCheck`/`JobDbHealthCheck`、`cfg_*`/`merged_*` 临时统一收口到 `packages/server-common`（并在 Wave 3 进一步替换为 `ciallo` R4 原生 API）。
  2. 统一 8 个切片的 `mount_*_routes(api, slice_ctx)` 签名（全部使用显式 `*Context` 结构体，`rbac` 拆出独立 `RbacContext` 或明确共享边界）。
  3. 抽出 `admin-server` / `job-server` 公共的启动组装函数，精简 4 份 `cmd/{native,node}/main.mbt` 样板。
- **验收标准**：上述重复函数在 `apps/` 下均只剩单一来源；`pnpm lint:server && pnpm test:server` 通过。

#### - [x] `CA-08` [P1] 补齐 Monorepo 工程门禁与 CI
- **定位**：根目录、`package.json`、`turbo.json`、`.github/workflows/ci.yml`、`packages/{api-client,web-common}`
- **改造内容**：
  1. 对齐 `demo` 引入：`simple-git-hooks`（`commit-msg` + `pre-commit`）、`lint-staged`（ESLint + MoonBit `moon fmt`）、`@commitlint/{cli,config-conventional}`、`mise.toml` 与 `package.json` `devEngines`。
  2. 在 `devDependencies` 安装 `turbo`，将 `typecheck` / `build:web` 等切换为 `turbo` 并行缓存任务（避免 `turbo.json` 成为摆设）。
  3. 新增 `.github/workflows/ci.yml`，串联 `gen:check`、`lint:server`、`test:server`、`test:server:js`、`test:server:slices`、`lint:web`、`typecheck`、`test:web`、`build:server`、`build:web`。
  4. 将 `test:server:slices` 从硬编码 8 个路径改为动态发现脚本（或统一由 `ciallo check` / `moon test` 覆盖）。
  5. 清理 `package.json` 冗余脚本别名（统一 `dev:admin:server` / `dev:admin:pc` 冒号命名），补全根级 `build` 与 `test` 汇总脚本；检查 `apps/admin-pc/tsconfig.tsbuildinfo` 确保已 gitignore 且移出跟踪。
  6. 统一 `packages/api-client` 与 `packages/web-common` 的单测运行器到 `vitest`（或直接用 Node 22 原生 TS），移除重复的 `tests/ts-loader.mjs`。
- **验收标准**：本地 `pre-commit`、`commitlint` 与 CI 全流程跑通。

#### - [x] `CA-09` [P1] 补齐 SDD 文档体系与更新过期蓝图
- **定位**：`docs/`、`apps/admin-pc/docs/`、`apps/admin-h5/docs/`、`AGENTS.md`
- **改造内容**：
  1. 参照 `demo` 补齐 `docs/后端规范.md`（适配 MoonBit + `ciallo` 垂直切片、事务、裸 SQL 白名单、双守卫约定）与 `docs/数据库表设计规范.md`。
  2. 建立 `docs/architecture/`（`system-overview.md`、`api-contracts.md`、`database-schema.md`）、`docs/decisions/`（ADR-0001 起步，记录 REST+RFC 9457、双目标、无 BPMN 等关键取舍）、`docs/specs/_template/`（五件套模板：`requirements.md`/`design.md`/`tasks.md`/`acceptance.md`/`changelog.md`）。
  3. 补齐 `apps/admin-pc/docs/design.md` 与 `apps/admin-h5/docs/design.md`。
  4. 更新过期的 `docs/architecture-blueprint.md`（修正 `ciallo` Wave 3–5 状态与 `admin-pc` 现状），并在 `AGENTS.md` 中链接新规范。
- **验收标准**：`AGENTS.md` 路由完整无死链，Markdown 门禁通过。

---

### Wave 3（P1，承接 `ciallo` v0.5 Round 4）：删除自研垫片与精简 `api-client`

#### - [x] `CA-10` [P1] 替换已上收 `ciallo` 的后端垫片
- **前置依赖**：`ciallo` v0.5 Round 4 对应 `TASK-01` ~ `TASK-14` 完成。
- **改造内容**：
  - `apps/admin-server/file/sha256_stream.mbt` → 删掉，改用 `@crypto.Sha256State`；
  - 14 处 `204` 非类型化路由 → 改用 `post_no_content` / `put_no_content` / `delete_no_content`；
  - `guard_group` 补上 `tags~`，移除各路由重复 `tags`；`extract_client_ip` → `ctx.client_ip()`；
  - `packages/server-common/helpers.mbt` `err_*` → 改用 `@problem.*`；`escape_like_literal` / `like_contains` → 改用 `orm` 内置；`ms * 1000L` → `now_ms?`；
  - `packages/server-common/store.mbt` `parse_redis_url` → `RedisConfig::from_url`；`DistributedLock` → `ciallo` 统一契约；
  - `DbHealthCheck` / `RedisHealthCheck` → 改用 `orm/plugin` 与 `redis-plugin` 内置探针；
  - `auth/service.mbt` 与 `migrate.mbt` 密码哈希 → `hash_password_auto`（移除 `UuidV7` 盐）；
  - `apps/admin-server/log/sanitize.mbt` → 改用 `kit-security` 通用脱敏器；
  - `cmd/node/main.mbt` 手写 `extern "js"` env/dotenv → 改用 `ciallo` 跨目标读取器；
  - `job-server` `parse_cron_auto` → `CronExpr::parse_auto`；启用 `CronRunner` 租约自动续期；
  - `ciallo.config.json` 将 `gen.migrations` 合并为数组，并将 `gen.schemas` 改为目录/glob 扫描；`serve` 与 `TrustProxyOptions` 对齐新签名。
- **验收标准**：`packages/server-common` 显著瘦身；全部 Native + JS 单测与 `pnpm gen:check` 通过。
- **落地说明**：`file/sha256_stream.mbt` 已删除并切换为 `@crypto.Sha256State`；21 处 204 路由已迁移至 `post_no_content` / `post_no_content_unit` / `put_no_content` / `delete_no_content`；`guard_group` 已补齐 `tags` 并移除组内重复标签；`err_*` 与 `parse_id_param` 已委托 `@problem.*`；`escape_like_literal` / `like_contains` 改为 `@orm_ast.*`；`db_with_actor` 改为 `QueryContext(..., now_ms?)`；`store.mbt` 已移除 `parse_redis_url` 与自研 `DistributedLock`，改用 `RedisConfig::from_url` 与 `&@runtime.DistributedLock`（`RedisDistributedLock` / `KvDistributedLock` / 兼容 V1 `sys_job_lease` 表的 `SysJobLeaseLock`）；密码哈希改为 `Argon2idHasher::hash_password_auto`；`log/sanitize.mbt` 瘦身为 22 行委托 `@security.sanitize_*`；`job-server` 与 `job_admin` 改用 `CronExpr::parse_auto`、`CronLockGuard::from_lease` 与 `lock_renew_interval_ms`；`ciallo.config.json` 已合并 `gen.migrations` 数组并切换 `gen.schemas` 为目录/glob 扫描（`OrmBundle`、`RedisHealthCheck`、`ctx.client_ip()`、`read_process_env`、`read_optional_text_file`、`serve`/`TrustProxyOptions` 已在 Wave 2 对齐）。

#### - [x] `CA-11` [P1] 精简 `packages/api-client/src/index.ts`
- **前置依赖**：`ciallo` v0.5 Round 4 `TASK-10`（Eden `client.raw` 与工具导出）。
- **改造内容**：
  1. 删除顶部与 `export * from './generated/admin.client'` 重复的显式重导出块（第 24–55 行）。
  2. 基于 `client.raw(...)` 重构 `createAdminRawClient`（`uploadFile`、`fetchBlob`、`fetchFileBlobUrl`）与 `invokeProxyRaw`，删除重复的 `buildUrlWithQuery`、`resolveAuthHeader`、重试循环与 `dispatchRawError`，使两者完整继承 `timeoutMs`、`onRequest`、`onResponse`、`onError`。
  3. 复用 Eden 导出的 `extractProblemDetails` / `extractProblemMessage` / `parseContentDispositionFilename`。
- **验收标准**：`packages/api-client` 代码行数大幅下降；`api-client` 测试、`pnpm typecheck` 与 `pnpm build:web` 通过。
- **落地说明**：`packages/api-client/src/index.ts` 从 788 行精简至 428 行（-45.7%）；删除重复显式重导出块与自研 `extractProblemDetails` / `extractProblemMessage` / `parseContentDispositionFilename` / `buildUrlWithQuery` / `resolveAuthHeader` / 重试循环；`createAdminRawClient`（含 `uploadFile`、`fetchBlob`、`fetchFileBlobUrl`、`invokeProxyRaw`、`sendActionBeacon`）统一基于 Eden `client.raw` 构建并继承 `timeoutMs` 与 `onRequest`/`onResponse`/`onError` 钩子（`invokeProxyRaw` 保持非 2xx 返回 `ProxyRawResponse` 而不抛出异常）。

---

### Wave 4（P2）：切片深度重构与前端齐平

#### - [x] `CA-12` [P2] 真正落实垂直切片与收口裸 SQL
- **定位**：`packages/server-common/dto*.mbt`、`apps/admin-server/*`
- **改造内容**：
  1. 将各业务域 DTO 从 `packages/server-common` 下沉回对应切片目录（`server-common` 仅保留跨 `admin-server`/`job-server` 共享 DTO），配合 `ciallo.config.json` `gen.schemas` 自动扫描。
  2. 按 `routes.mbt`（协议适配）/ `service.mbt`（业务逻辑与事务）/ `repo.mbt`（数据访问与行映射）拆分超长单文件，优先处理 `service_center/crud_routes.mbt`（2,045 行）、`dict/routes.mbt`（1,681 行）、`region/routes.mbt`（1,099 行）、`job_admin/routes.mbt`（947 行）、`file/routes.mbt`（809 行），目标单文件控制在 500 行以内。
  3. 借助 `ciallo` R4 `TASK-12` ORM DSL，将普通 CRUD 与动态条件查询从 132 处裸 SQL 中逐步迁回类型安全 AST（仅将复杂多表联查/闭包表批量 SQL 留在明确注释的 `repo.mbt` 白名单内）。
- **验收标准**：`server-common` DTO 与 `.schema.gen.mbt` 体积大幅下降；OpenAPI 快照零破坏性变更（`pnpm gen:check`）；全量测试通过。
- **落地说明**：84 个领域 DTO 已下沉至 8 个切片目录（`packages/server-common` DTO 从 1,673 行降至 262 行 `-84.3%`，`.schema.gen.mbt` 从 10,460 行降至 990 行 `-90.5%`，仅保留 `dto.mbt`、`dto_shared.mbt` 与跨服务 `dto_job.mbt`）；`ciallo.config.json` `gen.schemas` 同步扫描 `apps/admin-server/**/*.mbt`；5 个超长路由文件已全部拆分（`service_center/crud_routes.mbt` 2,264 → 6 文件 233–524 行、`dict/routes.mbt` 1,809 → 7 文件 34–493 行、`region/routes.mbt` 1,211 → 4 文件 222–323 行、`job_admin/routes.mbt` 962 → 3 文件 204–464 行、`file/routes.mbt` 835 → 3 文件 254–317 行）；`scripts/fmt-check-common.mjs` 扩展为递归校验全仓非 `.gen.mbt`；已将 `service_center` / `file` / `job_admin` / `auth` / `rbac` 中 15 处简单单表 CRUD 裸 SQL 及 3 处 `where_id_*` 条件构造迁回 `@orm_ast` DSL（`admin-server` 非测试代码剩余 107 处多表联查/闭包表/追加日志/修订计数等 `raw_query`/`raw_exec`，可按需继续演进）。

#### - [x] `CA-13` [P2] 前端齐平、测试补全与 `ciallo dev` 接入
- **定位**：`apps/admin-pc/`、`apps/admin-h5/`、`apps/{admin-server,job-server}/package.json`
- **改造内容**：
  1. `apps/admin-pc/tests/` 从 3 个测试文件逐步补齐（对标 `demo` 的 19 个），优先覆盖 `DataTable`、`CommonModal`、分页契约、请求客户端与权限/菜单/字典/区划核心逻辑。
  2. 推进 `apps/admin-h5`（当前 16 个文件 vs `demo` 113 个）按需补齐基础组件、页面与规范；统一目录命名为 `pages/` 与 `store/`（与 `demo` 及 ESLint 规则对齐）。
  3. 在 `apps/admin-server` 与 `apps/job-server` 的 `dev` / `dev:js` 脚本接入 `ciallo dev`（`ciallo` R4 `TASK-11`），提供自动重建重启与增量 `gen`。
- **验收标准**：`pnpm lint:web && pnpm typecheck && pnpm test:web && pnpm build:web` 全部通过。
- **落地说明**：`apps/admin-pc/tests/` 由 3 个扩展至 19 个测试文件（87 个用例，覆盖 `DataTable`、`CommonModal`/`ModalHost`/`use-overlay-session`、`api/client` 与 `ui-bridge`、`router/menu`、`auth`/`dict`/`tabs`/`app` stores 与全部核心 `utils`）；`apps/admin-h5` 已将 `src/views/` 重命名为 `src/pages/`、`src/stores/` 重命名为 `src/store/`，新增 `CommonPopup.vue` 与 `CommonDialog.vue` 并替换 `SafeAuthDialog.vue` 与业务页面中的裸 `van-dialog`/`van-popup`（同步移除 `eslint.config.ts` 遗留 `views/` 降级规则）；`apps/{admin-server,job-server}/package.json` 的 `dev` / `dev:js` 已接入 `ciallo dev --config ../../ciallo.config.json --app <name> [--target js]`。

---

## 2. 交付验收门禁

任一 Wave 完成前必须依次通过（按改动范围执行，最终合入前全量执行）：

```bash
pnpm gen:check
pnpm lint:server
pnpm test:server
pnpm test:server:js
pnpm test:server:slices
pnpm lint:web
pnpm typecheck
pnpm test:web
pnpm build:web
```
