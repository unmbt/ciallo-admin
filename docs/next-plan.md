# ciallo-admin 审计与修复计划

> 依据：2026-12-20 对 `ciallo-admin` 源码、配置、脚本与 CI 的静态核验（未执行编译与运行）。
> 结论：P0 缺陷全部属实，必须在下一轮迭代立即修复；P1 主体属实；P2 基本属实，个别表述已在本文件中修正。

---

## 0. 核验修正

原审计对 `ciallo-admin` 的结论整体可靠，需修正/补充以下三点：

1. **`has_session_permission` 的 `":*"` 边界误匹配（原 P2 项）不成立**：`packages/server-common/helpers.mbt:296-300` 中 `prefix = granted[:granted.length() - 1]` 保留末尾冒号（如 `sys:user:*` → `sys:user:`），再以 `perm.has_prefix(prefix)` 匹配，已天然带 `:` 边界，不存在 `sys:user` 误配 `sys:user2` 的问题。该项降级为非缺陷，可补单测固化即可。
2. **「README 标注 ciallo v0.5，但 moon.mod 实为 0.4.0」口径需精确**：仓库根目录没有 `moon.mod`，`apps/admin-server/moon.mod`、`apps/job-server/moon.mod` 等依赖声明仍为旧版本（`unmbt/ciallo@0.4.0` 等，`moon.work` 实际走本地 `../ciallo/packages/*` 路径）。现上游 `ciallo` 已推进至 `v0.6`（含 Round 6 Breaking 收口与 v0.6 Breaking 变更），本轮应统一迁移 Breaking API 并对齐 `moon.mod` 与 README 至 `ciallo v0.6`（其中 `unmbt/ciallo` 等 v0.6 变更包目标 `v0.6.0`，其余未发新版的子包保持 `v0.5.0`）。
3. **`job-server` 环境变量失配细节补充**：`.env.example:46` 的 `JOB_SERVER_TOKEN` 同时被 `admin-server` 使用（`validate_admin_config` 校验非空并转发给 job-server），而 `job-server/config.mbt` 读取 `JOB_INTERNAL_TOKEN`。即不仅名字不一致，`admin-server` 与 `job-server` 对同一内部令牌使用了两个 env 名，修名时必须统一为同一个变量并同步转发逻辑。

---

## 1. P0（必须立即修复）

### P0-1 统一 `job-server` 环境变量命名，修复启动后全接口 503

核验事实：

- `.env.example:43-54` 写的是 `JOB_SERVER_TOKEN`、`NODE_ID`、`MAX_CONCURRENT_JOBS`、`SHUTDOWN_DRAIN_MS`、`DEFAULT_LOCK_TTL_MS`。
- `apps/job-server/config.mbt:76-92` 的 `RawJobConfig` 字段映射到 env 为 `JOB_INTERNAL_TOKEN`、`JOB_NODE_ID`、`JOB_MAX_CONCURRENT`、`JOB_SHUTDOWN_DRAIN_MS`、`JOB_LOCK_TTL_MS`（`JOB_PORT`、`JOB_SYNC_INTERVAL_MS` 恰好一致）。
- `apps/job-server/app.mbt:204` 未取到 token 时返回 `503 JOB_TOKEN_NOT_CONFIGURED`。

修复：

- 选定一套规范变量名（建议 `JOB_INTERNAL_TOKEN` 作为内部共享令牌，`JOB_NODE_ID`、`JOB_MAX_CONCURRENT`、`JOB_SHUTDOWN_DRAIN_MS`、`JOB_LOCK_TTL_MS`）。
- 同步修改 `.env.example`、README、`apps/admin-server`（读取 `JOB_INTERNAL_TOKEN` 并发送给 job-server）、`apps/job-server`。
- `validate_admin_config` 中涉及 `JOB_SERVER_TOKEN` 的校验与错误文案一并更新。
- 补测试：加载 `.env.example` 同构配置后 `job-server` 能正确解析 token、并发、锁 TTL 与 drain 配置，且 admin-server 转发请求带上的 token 与 job-server 校验的 token 一致。

### P0-2 修复用户状态更新绕过 SafeAuth、超管保护与会话吊销

核验事实：

- `apps/admin-server/rbac/users.mbt` 的 `PUT /system/users/:id/status`（约 665-715）对禁用保护与会话吊销仅判断 `req.status == 0`。
- 另一处用户更新路径（约 431-553）仅在 `st == 0` 时触发超管/自身保护、SafeAuth 消费和禁用标记。
- `apps/admin-server/auth/routes.mbt:50` 以 `status != 1` 判定不可登录。
- 因此传入 `status: 2` 或 `-1` 可绕过全部保护，把任意用户（含超管）置为不可登录状态且不吊销会话。

修复：

- 在 DTO/schema 层将 `status` 限定为合法枚举（如 `status ∈ {0, 1}`，或与现有业务约定一致的白名单），非法值在 Stage 3 直接 422。
- 所有状态变更路径统一逻辑：`next_status != 1` 即视为禁用/不可用，触发超管与自身保护、Require SafeAuth、写审计、吊销会话（`sessions.revoke_subject`），并在事务提交后执行；不要只判断 `== 0`。
- 将 `/system/users/:id/status` 与通用用户更新中的状态变更收敛到同一辅助函数，消除两套判断。
- 补测试：`status` 传 `2`、`-1`、`99` 均被拒绝或按禁用保护处理，无法锁死超管/自己；禁用后已有会话失效。

### P0-3（下游联动）`SafeAuth` 一次性令牌提前消费

核验事实：`apps/admin-server` 的路由把 `@security.require_safe_once` 放在 `before_handle`，而该实现（`ciallo/packages/kit-security/token_session.mbt:722+`）在 `before_handle` 阶段即调用 `consume_safe_token`。若后续参数校验失败或事务回滚，令牌已被消耗。

修复：

- 短期：在 `ciallo-admin` 侧只把 `require_safe_once` 放在已完成全部业务校验后的最末守卫，或改为在 handler 事务成功提交前手动 `consume_safe_token`（参照 `rbac/users.mbt` 中已有的「事务成功后 consume」写法）。
- 长期：由 `ciallo v0.6.x` 提供 `peek + commit` 两阶段 API 后统一切换。

### P0-4 适配 `ciallo v0.6` Breaking API 变更

核验事实：上游 `ciallo`（`../ciallo`）已落地 Round 6（ADR-028）与 `v0.6` Breaking 变更，导致当前 `ciallo-admin` 编译报错：

- `RouteOptions.bearer_auth` / `guard_group(bearer_auth=...)` 已移除，统一改用 `security=[@ciallo.bearer_security()]`（条件鉴权按 `if cond { [@ciallo.bearer_security()] } else { [] }`）。
- `App::post_no_content_unit` 已收敛为 `App::post_no_content`（无 body），带 body 的 NoContent 路由统一为 `post_no_content_typed` / `put_no_content_typed` / `patch_no_content_typed`。
- `ContextKey::new` 已移除，统一使用 `ContextKey::ContextKey`。
- `JsServeOptions.idle_timeout_seconds` 已更名为 `keep_alive_timeout_ms`。
- `TestClient::{get, delete, post_json, put_json, patch_json, ws}` 改为 `raise Error`（不再 `abort()`）。

修复：全仓迁移上述 API，同步更新 `apps/*/moon.mod`、`packages/server-common/moon.mod` 依赖版本与 README 中的 `ciallo v0.6` 标注，确保 native + js 双端 `moon check --deny-warn` 与 `moon test` 全通。

---

## 2. P1（本轮必须修复）

### P1-1 登录与二次验证无限流，且可枚举禁用账号

- `apps/admin-server/auth/routes.mbt:12-91,194-238` 的 login / open-safe 路由没有任何限流或登录失败锁定（全仓未发现限流接入）。
- 第 50 行附近在 `verify_password`（约第 71 行）之前就判断 `status != 1` 并返回 `403 ACCOUNT_DISABLED`，攻击者可枚举已存在但被禁用的账号。

修复：

- 调换顺序：先执行恒定开销的密码校验（对不存在用户也执行 dummy PBKDF2），失败统一返回 401 `INVALID_CREDENTIALS`；仅当凭据正确后才检查 `status` 并返回 403/统一提示。
- 接入限流：按 `username` + `client_ip` 双维度，失败计数 + 指数退避/锁定窗口；open-safe 同样限流；返回统一 ProblemDetails，避免暴露账号状态。
- 补测试覆盖：禁用账号用错误密码返回 401 而非 403；连续失败触发 429。

### P1-2 `admin-pc` 登录失败误触发全局 401 拦截并吞掉错误提示

核验事实：`apps/admin-pc/src/stores/auth.ts:86` 调用 `api.auth.login({ body: payload })` 未传 `meta: { skipUnauthorized: true }`；`apps/admin-h5/src/store/auth.ts:69` 已传。`apps/admin-pc/src/api/client.ts:41-43` 在 401 且未 skip 时直接 `return`，导致错误弹窗被抑制且可能清 token。

修复：`admin-pc` 登录调用补 `{ body: payload, meta: { skipUnauthorized: true } }`，并检查 401 拦截器在登录请求上的行为，补前端单测。

### P1-3 `service_center` 动态代理三处安全隐患

核验位置：`apps/admin-server/service_center/proxy_routes.mbt`、`crypto_and_cache.mbt`。

1. **query 拼接未编码**（`proxy_routes.mbt:234-237` 附近）：用户 query 与预设参数直接字符串拼接，含 `&`、`=`、`#` 可注入/篡改上游参数。修复：对参数名与值分别做 percent-encoding；用户 query 解析后重新编码，或按白名单透传并编码。
2. **`substitute_secret_placeholders` 链式替换**（`proxy_routes.mbt:141-157` 附近）：循环逐个 `replace_all`，若密钥值中包含 `${secret:other}`，后续迭代会继续展开，导致越界泄密。修复：单遍扫描替换（一次性匹配所有占位符并从原始模板读取，不二次展开替换结果）。
3. **缓存键缺少 `session.subject`**（`build_proxy_cache_key` 约 257-287）：开启缓存时不同登录用户可能命中同一响应，存在跨用户串号风险。修复：缓存键纳入 `session.subject`（或按接口鉴权策略区分）；带用户凭证/私有数据的接口默认禁用共享缓存。

### P1-4 其余安全与可靠性修复

| 问题 | 位置 | 修复 |
| :--- | :--- | :--- |
| 生产环境接受默认弱 `JOB_SERVER_TOKEN="ciallo-job-internal-secret"` | `apps/admin-server/app.mbt:175-188` | 与 `AEAD_MASTER_KEY` / `ADMIN_INIT_PASSWORD` 同策略，生产校验拒绝默认值并检查长度 |
| 重置密码仅校验非空 | `apps/admin-server/rbac/users.mbt:746-748` | 增加最小长度（如 ≥8）与强度/与旧密码相同的约束，复用登录密码策略 |
| 删除记录成功后删 Blob 失败被静默吞掉产生孤儿对象 | `apps/admin-server/file/routes.mbt:234-237` | 记录结构化告警并进入补偿/重试队列，或改为先删 Blob 失败则回滚/标记待清理 |
| Bearer Token 存 `localStorage` | `apps/admin-pc/src/api/client.ts:15-18`（`storageType: 'local'`） | 评估迁移至 HttpOnly Cookie session，或至少增加 CSP、缩短 TTL、XSS 防护说明；属于架构级改动可排期 |
| SafeAuth 在 `before_handle` 提前消费 | 各 `require_safe_once` 路由 | 见 P0-3 |

---

## 3. P2（架构、规范与工程改进）

### 3.1 文档与脚本漂移

- `README.md:99-100` 使用 `pnpm dev:admin-server` / `dev:admin-server:js`，而 `package.json` 实际脚本为 `dev:admin:server` / `dev:admin:server:js`（还有 `dev:job:server` 等）。统一 README 为实际脚本名，并核对 job-server 启动命令。
- `README.md:3` 称 `ciallo v0.5`，应用 `moon.mod` 依赖仍为旧版本；本轮统一迁移并同步 README 至 `ciallo v0.6`。

### 3.2 代码重复与职责不清

- `apps/admin-server/auth/service.mbt:346` 与 `apps/admin-server/log/audit.mbt:257` 存在两套 `record_login_log`，且 `application_name` 默认值不一致（硬编码 `"ciallo-admin-server"` vs 默认 `"admin-server"`）。合并为单一实现，默认值统一从配置读取。
- `apps/job-server/app.mbt` 6 个内部路由手写 `verify_internal_token`（且 `app.mbt:98` 的 `IdFactory` 初始化失败直接 `abort()`）。改用 `guard_group` 复用鉴权；初始化失败返回可诊断错误而非 `abort`。
- `admin-pc`（`stores/` + `usePermission`）与 `admin-h5`（`store/` + 手写 `permits()`）目录/命名与权限判断不统一，建议抽公共 composable 并统一 store 命名。

### 3.3 边界与可观测性

- `op_log_around_hook`（`log/audit.mbt` 约 561-665）在写请求关键路径同步写库且吞错：改为有界异步批量队列（丢弃时计数告警），避免拖慢主链路与静默丢失审计。
- `StorageSyncLifecycle::on_start`（`app.mbt:329-338`）吞错继续启动：至少标记 degraded 状态并暴露到健康检查，或按配置 fail-fast。
- `has_session_permission`：现状冒号边界正确；补单测覆盖 `sys:user:*` 不匹配 `sys:user2:x`、`*`、`*:*:*` 等即可（原审计将此列为缺陷不成立）。
- `file/storage_routes.mbt:138-199` 的 multipart 上传对字段顺序敏感（先遇到 `file` 就立即落盘，后续 `storageId` 被忽略）：改为两阶段解析（先收集所有 part 元数据/必要时缓存，再决定存储目标），或约束并校验字段顺序返回明确 400。
- `job_admin/routes.mbt:416` 远程触发 URL 直接拼接 `job_code`：对路径段做 percent-encoding（并校验 `job_code` 字符集）。
- `.github/workflows/ci.yml`：上游 `unmbt/ciallo` checkout 未锁 commit SHA，MoonBit 通过 curl 安装未固定版本；补固定版本、补 Dockerfile 验证任务、补 MySQL + Redis 集成测试作业。

---

## 4. 核验证据速查

| 结论 | 证据 | 结果 |
| :--- | :--- | :--- |
| 5 个 env 名失配 | `.env.example:43-54` vs `apps/job-server/config.mbt:76-92,146-160` | 属实 |
| 状态更新绕过保护 | `rbac/users.mbt` status 路由与更新路径仅判 `== 0`；`auth/routes.mbt:50` 判 `!= 1` | 属实 |
| 登录无限流 + 枚举 | `auth/routes.mbt:12-91` 无 guard；`status != 1` 在 `verify_password` 前 | 属实 |
| admin-pc 缺 skipUnauthorized | `apps/admin-pc/src/stores/auth.ts:86`，对照 `admin-h5/src/store/auth.ts:69` | 属实 |
| 代理 query/占位符/缓存键 | `proxy_routes.mbt` 对应三处 | 属实 |
| 默认 token 未拒绝 | `app.mbt:175-188` 仅判非空 | 属实 |
| 重置密码仅非空 | `rbac/users.mbt:746-748` | 属实 |
| 删除 Blob 吞错 | `file/routes.mbt:234-237` | 属实 |
| token 存 localStorage | `admin-pc/src/api/client.ts:15-18` | 属实 |
| README 脚本名不一致 | `README.md:99-100` vs `package.json:13-18` | 属实 |
| 两套 `record_login_log` | `auth/service.mbt:346,385` vs `log/audit.mbt:257,35` | 属实 |
| job-server 手写校验 + abort | `job-server/app.mbt:98,191,253+` | 属实 |
| op_log 同步写 | `log/audit.mbt:561-665` | 属实 |
| StorageSync 吞错 | `app.mbt:329-338` | 属实 |
| multipart 字段顺序敏感 | `file/storage_routes.mbt:138-199` | 属实 |
| job_code 未路径编码 | `job_admin/routes.mbt:416` | 属实 |
| CI 未锁版本 | `.github/workflows/ci.yml` checkout 无 ref / curl 安装 moon | 属实 |
| `":*"` 边界误匹配 | `packages/server-common/helpers.mbt:286-303` | **不成立（已修正）** |

---

## 5. 实施顺序与验收

1. 第一批（P0）：P0-1 env 对齐、P0-2 状态机修复、P0-3 SafeAuth 消费位置；配套单测。
2. 第二批（P1）：登录安全（顺序 + 限流）、admin-pc 登录 meta、service_center 三项、P1-4 清单。
3. 第三批（P2）：日志合并、guard_group、异步审计、multipart、CI 固定版本与集成测试、README 对齐。
4. 验收：`pnpm lint:web`、`pnpm typecheck`、`pnpm test:web`、`pnpm build:web`、`pnpm lint:server`、`pnpm test:server`、`pnpm test:server:js`、`pnpm test:server:slices`、`pnpm build:server` 全通；另需人工验证 `.env.example` 按 README 启动后 `job-server` 不再 503。
