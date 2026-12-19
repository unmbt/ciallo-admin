# ciallo-admin 安全加固、数据一致性与双端工程治理计划（Next Plan）

> **基线状态**：承接上一轮 Wave 1–4（`0807969` 已完成架构垫片收敛、`guard_group`、ORM Bundle 与双端对齐）  
> **驱动场景**：基于全仓前后端源码深度审计与逐项复核，优先止血 RBAC 提权、文件水平越权与 SSRF 等高危安全漏洞，随后修复后端事务/锁/局部更新边界缺陷、补齐 `admin-h5` 安全与单测，并衔接 `ciallo` v0.5.0 Round 5 新能力。  
> **当前状态**：`Completed`（Wave 1–4 共 12 项任务已全部落地并验证通过；注：`CA-12` 的 `moon.mod` `@0.5.0` 版本号升级待 `ciallo` 正式打 tag 发布 `v0.5.0` 后同步，当前通过 `moon.work` 已全量接入 `ciallo` v0.5.0 Round 5 新能力）

---

## 0. 核验概览与优先级矩阵

| 编号 | 优先级 | 领域 | 核心问题摘要 |
| :---: | :---: | :--- | :--- |
| `CA-01` | P1 | 安全 / RBAC | 角色赋菜单未校验权限子集；非超管可将用户/自己绑定至 `ROLE_SUPER_ADMIN` |
| `CA-02` | P1 | 安全 / 文件 | 文件详情/批量/预览/下载仅校验登录态且无归属/ACL 隔离，存在水平越权（IDOR） |
| `CA-03` | P1 | 安全 / SSRF | `service_center` 放行非标准 IPv4 与展开形式 IPv6，且代理跟随重定向未复检目标 URL |
| `CA-04` | P1 | 安全 / 任务 | `job-server` `/api/v1/jobs*` 查询接口裸露（含 `error_detail`/`trace_id`）；`http.ping` 无 SSRF 防护 |
| `CA-05` | P1 | 安全 / 代理 | 代理缓存 4xx 响应、空配置默认透传全量 Header 且缓存键纳入任意 Header 致缓存投毒 |
| `CA-06` | P2 | 后端 / 正确性 | 多处局部更新把 `None` 写为 `NULL` 清空数据；空白字符串绕过校验与 409 友好提示 |
| `CA-07` | P2 | 后端 / 事务与锁 | `SafeAuth` 事务前消费、`set_default` 缺二级验证、锁释放标志提前置位、分页 `Int32` 溢出、存储 env 覆盖被冲回、删前检查在事务外 |
| `CA-08` | P2 | 后端 / 日志与脱敏 | 日志回退 ID 同毫秒冲突、UTF-16 截断风险、`/auth/open-safe` 冗余审计、`Repr(err)` 外泄到 HTTP 响应 |
| `CA-09` | P2 | 前端 / 安全 | `admin-h5` 与 `admin-pc` 均存在 `//evil.com` 开放重定向与演示账号未用 `DEV` 隔离；`admin-pc` Vite 默认 `0.0.0.0` |
| `CA-10` | P2 | 前端 / 体验与测试 | `admin-h5` 网络抖动误踢下线、配置硬编码、缺 `vitest` 单测；`admin-pc` 401 错误提示未抑制 |
| `CA-11` | P2 | 架构 / 性能 | 13 条 `repeat_guard` 集中硬编码、冗余 `bearer_auth`、启动无条件 Argon2id 哈希、共享 helper 重复 |
| `CA-12` | P2 | 升级 / `ciallo` v0.5 | 升级对齐 `ciallo` v0.5.0（清 `@0.0.0`、`priv struct` Schema、`AuditHook` opt-out、`on_redirect`） |

---

## Wave 1：高危安全漏洞止血（P1 优先）

### - [x] `CA-01` [P1] 修复 RBAC 垂直/水平提权漏洞
- **定位**：`apps/admin-server/rbac/roles.mbt`（`579-658`、`662-735`）、`apps/admin-server/rbac/users.mbt`（`102-170`、`418-425`、`487-490`、`696-713`）
- **现状问题**：
  - `PUT /system/roles/:id/menus` 仅校验 `system:role:assignMenus` 和菜单存在性，未限制非超管只能授予自身已拥有的权限/菜单子集。
  - `PUT /system/users/:id/roles`、`PUT /system/users/:id`（携带 `roleIds`）与 `POST /system/roles/:id/users` 未限制非超管操作 `ROLE_SUPER_ADMIN`（该角色绑定全部 77 项菜单/按钮权限），导致具角色/用户管理权限的非超管可为自己或他人提权。
- **改造内容**：
  1. `PUT /system/roles/:id/menus`：若操作者非超管（`!session.is_super_admin`），禁止修改 `ROLE_SUPER_ADMIN`，且要求传入的 `menu_ids` 必须为操作者当前拥有菜单/权限集的真子集或子集；超出部分返回 `403`。
  2. `replace_user_roles_tx` 与 `POST /system/roles/:id/users`：若目标角色包含 `ROLE_SUPER_ADMIN`（或目标用户为超管），强制要求操作者为超管；非超管仅允许分配“权限集合 ⊆ 自身权限集合”的角色。
- **验收标准**：补充负向单测：非超管越权赋菜单返回 `403`、非超管将自己/他人绑入 `ROLE_SUPER_ADMIN` 返回 `403`、超管正常操作通过。

### - [x] `CA-02` [P1] 治理文件详情/批量/预览/下载水平越权（IDOR）
- **定位**：`apps/admin-server/file/routes.mbt`（`16-50`、`152`、`159-208`）、`docs/architecture-blueprint.md`（`794-800`）
- **现状核验**：`architecture-blueprint.md` 原先刻意将详情/批量/预览/下载定为仅需登录态（便于展示头像/附件），但 `sys_file` 当前无可见性（`visibility`）或归属（`created_by`/业务关联）校验，导致任意登录用户可通过 `file_id` 遍历下载全站所有文件。
- **改造内容**：
  1. 明确权限分层策略（二选一并在 `docs/architecture-blueprint.md` 同步契约）：
     - **方案 A（推荐）**：为 `sys_file` 引入最小访问控制——拥有 `system:file:query` 的管理员可访问全部文件；普通登录用户仅允许预览/下载本人上传（`created_by == actor_id`）或明确标记为公开/头像场景（如 `biz_type = "avatar"` / `is_public = 1`）的文件，其余返回 `403`。
     - **方案 B（纯后台封闭模式）**：若业务定位全站文件仅限有文件管理权人员查看，则直接为 `batch`/`preview`/`download`/`detail` 全部补齐 `system:file:query` 校验。
- **验收标准**：补充负向单测：无 `system:file:query` 的普通用户请求他人私有文件的详情/批量/预览/下载均被 `403` 拦截；本人文件与授权管理员正常访问。

### - [x] `CA-03` [P1] 封堵 `service_center` 多重 SSRF 绕过与替换手写 URL 解析
- **定位**：`apps/admin-server/service_center/service.mbt`（`5-30`、`101-127`、`143-220`）、`apps/admin-server/service_center/proxy_routes.mbt`（`625`、`694`）
- **现状核验**：
  - `parse_ipv4_octets` 仅认 4 段十进制 IPv4，放行整数（`2130706433`）、十六进制（`0x7f000001`）、八进制（`0177.0.0.1`）和简写 IPv4（`127.1`）。
  - `is_blocked_ipv6` 虽拦截了 `::ffff:7f00:1`，但依赖字符串前缀匹配，放行展开形式 `0:0:0:0:0:ffff:7f00:1`、`0:0:0:0:0:ffff:127.0.0.1`、`0000::1`、`::0:1`。
  - 代理透传 `follow_redirects` 时未对重定向目标复检 `validate_base_url`；且缺 DNS 解析后 IP 校验（防 DNS rebinding）。
- **改造内容**：
  1. 移除手写 `extract_upstream_host`，统一使用 `unmbt/webstd/url` 的 `Url::parse` 解析 scheme/host/port，拒绝含 userinfo、非法字符或非 `http`/`https` 的 URL。
  2. 补齐完整 IPv4（拒绝八进制/十六进制/整数/简写形式或归一化后校验）与完整 RFC 4291 IPv6 解析器（展开 `::` 为 8 组 16 位整数后统一判定回环、ULA `fc00::/7`、链路本地 `fe80::/10`、IPv4-mapped `::ffff:0:0/96`、未指定 `::` 等私网地址）。
  3. 代理路径默认禁用自动重定向；待 `ciallo` R5 `TASK-13` 落地 `on_redirect` 后，允许重定向前逐跳复检 `validate_base_url`（在此之前若启用 `follow_redirects` 须拒绝或强制覆写为 `false`）。
  4. 在支持 DNS 解析的运行目标上增加连接前解析 IP 复检（或限定显式白名单模式），缓解 DNS rebinding。
- **验收标准**：单测全覆盖 `2130706433`、`0x7f000001`、`0177.0.0.1`、`127.1`、`0:0:0:0:0:ffff:7f00:1`、`0:0:0:0:0:ffff:127.0.0.1`、`0000::1`、`::0:1` 及重定向到内网地址均被拒绝。

### - [x] `CA-04` [P1] 收口 `job-server` 查询接口鉴权并修复 `http.ping` SSRF
- **定位**：`apps/job-server/app.mbt`（`246-327`）、`apps/job-server/handlers.mbt`（`183-200`、`214-215`）
- **改造内容**：
  1. 为 `GET /api/v1/jobs`、`GET /api/v1/jobs/info`、`GET /api/v1/jobs/logs`、`POST /api/v1/jobs/cron/preview` 全部接入 `verify_internal_token`（与 `/api/v1/internal/jobs/*` 保持一致，避免未鉴权泄露 `error_detail`、`node_id`、`trace_id`），并核对 `admin-server` `job_admin` 调用端已统一携带内部令牌。
  2. 将 `CA-03` 的公共 SSRF URL 校验器下沉至 `packages/server-common/`，`job-server` 的 `handle_http_ping`（同时服务 `http.ping` 与 `proxy_health_probe`）在发请求前校验 `payload.url` 并强制 `follow_redirects=false`。
- **验收标准**：未携带内部 token 访问 `/api/v1/jobs*` 返回 `401`；`http.ping` 传入回环/私网/元数据地址被拒绝并记录明确错误原因。

### - [x] `CA-05` [P1] 修复代理缓存 4xx 响应、缓存键投毒与默认全量透传 Header
- **定位**：`apps/admin-server/service_center/proxy_routes.mbt`（`252-271`、`478-487`、`612-660`）、`apps/admin-server/service_center/crypto_and_cache.mbt`（`47-49`）
- **现状核验**：仅跳过 `>= 500` 响应导致 `401`/`403`/`404` 被缓存 60s；当 `allowed_headers_json` 为空时默认透传全部非 hop-by-hop 请求头，且 `build_proxy_cache_key` 将全部透传头（含 `user-agent` 与任意 `X-*`）拼入缓存键，易遭恶意打满 16 MB 总缓存池（单条上限 2 MB）。
- **改造内容**：
  1. 代理缓存仅缓存 `2xx`（如 `200`/`203`/`206`）响应，跳过 `3xx`/`4xx`/`5xx`。
  2. 将 `allowed_headers_json` 为空时的行为改为**最小安全白名单透传**（如 `accept`、`accept-language`、`content-type`），不再默认全量透传任意自定义请求头。
  3. 缓存键仅纳入显式白名单 Header（或上游 `Vary` 指定的安全子集），剔除 `user-agent` 与非白名单头。
- **验收标准**：单测验证上游返回 `401`/`403`/`404` 不写缓存；变化 `User-Agent` / 任意 `X-Spam-*` 头不产生新缓存键且不透传到上游。

---

## Wave 2：后端数据一致性、事务边界与日志健壮性（P2）

### - [x] `CA-06` [P2] 统一局部更新 `None` 保留语义与输入校验完善
- **定位**：`apps/admin-server/rbac/users.mbt`（`440-482`）、`apps/admin-server/rbac/roles.mbt`（`364-365`、`417-420`、`432`、`453`）、`apps/admin-server/rbac/menus.mbt`（`453-454`）、`apps/admin-server/file/storage_service.mbt`（`510-513`、`573`、`581`）
- **现状核验**：`PUT` 更新接口对 `avatar`/`phone`/`email`/`remark` 等通过 `opt_str` 将 `None` 写为 `SqlValue::Null`，与同接口中 `dept_id`/`status` 保留原值冲突；另外密码原始长度、状态枚举与 409 状态码已由 Schema 与 `OrmBundle` 覆盖，但空白密码（如 6 个空格）与 3 处 `.trim()` 后空串仍会通过。
- **改造内容**：
  1. 统一局部更新语义：未传（`None`）一律保留 `existing.*` 原值；若需支持显式清空，约定传空字符串 `""` 转为 `NULL` 并在契约文档注明。
  2. 为密码字段（创建/重置）补齐 `.trim().is_empty()` 校验；为 `PUT /system/users/:id`、`POST /system/roles`、`PUT /system/roles/:id` 补齐 `.trim()` 后非空校验。
  3. 对用户名/角色编码重复触发的 `DataError::UniqueViolation` 映射为领域友好的 `409` 提示消息（避免透出底层数据库约束文本）。
- **验收标准**：局部更新省略可选字段时原字段不被置空；纯空白密码/名称返回 `400`/`422`；重复用户名/角色码返回语义清晰的 `409`。

### - [x] `CA-07` [P2] 修复事务、锁释放、分页溢出与存储配置同步边界 Bug
- **定位**：`apps/admin-server/rbac/users.mbt`（`427-437`）、`apps/admin-server/rbac/roles.mbt`（`490-508`）、`apps/admin-server/rbac/menus.mbt`（`485-503`）、`apps/admin-server/file/storage_routes.mbt`（`49-67`）、`apps/admin-server/file/storage_service.mbt`（`602,660,670-712`）、`apps/admin-server/app.mbt`（`370-383`）、`packages/server-common/store.mbt`（`80-86`）、`packages/server-common/helpers.mbt`（`30`）
- **改造内容**：
  1. **SafeAuth 消费时机**：`PUT /system/users/:id` 仅在所有前置参数/角色校验通过后（或事务内/提交前最后一步）再消费一次性 `SafeAuth` token，避免校验/事务失败白耗验证；评估为 `PUT /system/files/storages/:storage_id/default` 补齐 `require_safe_once`（并同步 `docs/architecture-blueprint.md`）。
  2. **锁释放标志**：`SysJobLeaseLockLease::release`（`store.mbt:83`）改为仅在 `db_lease_release` 返回成功后再将 `self.released = true`，允许瞬时 DB 失败后重试释放。
  3. **分页溢出**：将 `NormalizedPage.offset` 改为 `Int64`（`(p.to_int64() - 1L) * sz.to_int64()`）或对 `page_num` 设合理上限。
  4. **`local-default` 环境变量持久化**：在 `StorageService` 记录启动注入的 `local_root` 覆盖值，`sync_from_db()` 重载时保持该覆盖（或启动时同步写回配置），防止后续新增/切换存储将其冲回 `./data/uploads`。
  5. **删除前置检查入事务**：将 `roles.mbt:490`、`menus.mbt:485`、`storage_service.mbt:670` 的子节点/引用计数检查移入 `conn.transaction` 内，消除并发 TOCTOU。
- **验收标准**：补充针对性单测覆盖事务失败不误耗 SafeAuth、锁释放失败可重试、超大 `page_num` 不溢出、调用 `sync_from_db()` 后 `local_root` 覆盖保持生效。

### - [x] `CA-08` [P2] 审计与任务日志健壮性加固 + 清理 `Repr(err)` 外泄
- **定位**：`apps/admin-server/log/audit.mbt`（`141-150,175,239,291-294,392`）、`apps/job-server/log_writer.mbt`（`36-42,77-79,150-152`）、`apps/admin-server/service_center/proxy_routes.mbt`（`712`）、`apps/admin-server/service_center/crypto_and_cache.mbt`（`135,194`）、`apps/admin-server/job_admin/routes.mbt`（`402`）、`apps/job-server/app.mbt`（`358`）
- **改造内容**：
  1. 在 `packages/server-common/` 提取公共安全 ID 回退生成器（使用单调递增序列或 `UuidV7` 哈希，消除 4 处 `ts_ms * 1000L + 1L` 同毫秒主键碰撞）。
  2. 移除 `audit.mbt` 与 `log_writer.mbt` 的手写 UTF-16 切片截断，统一改用 `@security.truncate_codepoints`（避免截断 Emoji/代理对）。
  3. 将 `/auth/open-safe` 加入 `audit.mbt` 的 `skip_path_prefixes`（与 `/auth/login` 保持一致，避免在已有 `sys_login_log` 外重复落 `sys_op_log`；注：JSON `password` 已受 `sanitize_json_value` 脱敏）。
  4. 清理上述 5 处将 `Repr(err)` 直接拼入 HTTP 响应体的代码，改为后端结构化日志记录详情、对客户端返回泛化错误消息与 `trace_id`。
- **验收标准**：同毫秒并发触发回退 ID 无碰撞；含四字节 Emoji 字符串截断不产生孤立代理码元；上游/内部错误响应不含内部结构体 `Repr` 字符串。

---

## Wave 3：前端双端安全、体验与测试补齐（P2）

### - [x] `CA-09` [P2] 修复 `admin-h5` 与 `admin-pc` 开放重定向、演示账号暴露与 Vite 监听配置
- **定位**：`apps/admin-h5/src/pages/LoginView.vue`（`12-21,33-38,110-118`）、`apps/admin-pc/src/pages/login/index.vue`（`68-72,88-91,224,244`）、`apps/admin-pc/src/router/index.ts`（`110`）、`apps/admin-pc/vite.config.ts`（`82`）
- **改造内容**：
  1. 抽取统一的安全站内跳转校验函数 `sanitizeRedirect(raw)`：仅允许单斜杠开头且非 `//`、非 `/\` 的相对路径（排除 `/login`），同步修复 `admin-h5` 与 `admin-pc` 两端。
  2. 将 `admin/admin123` 默认填充与演示账号入口卡片全部使用 `import.meta.env.DEV` 隔离，生产构建彻底移除默认演示凭据。
  3. 将 `apps/admin-pc/vite.config.ts` 的 `server.host` 默认改为 `'localhost'`（需要局域网调试时通过环境变量 `VITE_DEV_HOST` 开启）。
- **验收标准**：单测验证 `//evil.com`、`/\evil.com`、`https://evil.com` 均回退至默认首页；生产构建产物不含演示账号卡片与硬编码密码。

### - [x] `CA-10` [P2] 补齐 `admin-h5` 鉴权容错、环境配置、单测与 `admin-pc` 401 提示去重
- **定位**：`apps/admin-h5/src/store/auth.ts`（`92-95`）、`apps/admin-h5/src/api/client.ts`（`24`）、`apps/admin-h5/vite.config.ts`（`13-24`）、`apps/admin-h5/package.json`、`apps/admin-pc/src/api/client.ts`（`40-42`）
- **改造内容**：
  1. `admin-h5` `fetchCurrentUser()` 仅在确认 `401` 时调用 `clearSession()`，遇到网络异常或 `5xx` 时保留当前会话并展示重试/离线提示（与 `admin-pc` 行为对齐）。
  2. `admin-h5` 对齐 `admin-pc` 环境变量：`client.ts` 读取 `VITE_API_BASE_URL`，`vite.config.ts` 读取 `VITE_API_PROXY_TARGET`（默认回退 `http://127.0.0.1:8080`）。
  3. `admin-pc/src/api/client.ts` 在 `onErrorMessage` 过滤 `status === 401`（避免触发登录跳转的同时弹出多余/并发多条错误 Toast）。
  4. 为 `apps/admin-h5` 引入 `vitest`，补充 `sanitizeRedirect`、认证 store 容错（401 vs 5xx/网络异常）与 API client 核心单测，并接入根级 `pnpm test`。
- **验收标准**：`pnpm -C apps/admin-h5 test` 与 `pnpm -C apps/admin-pc test` 均通过；401 场景无多余错误提示，5xx 场景 H5 不误清登录态。

---

## Wave 4：架构收敛与 `ciallo` v0.5.0 Round 5 升级衔接

### - [x] `CA-11` [P2] 路由治理收敛、启动性能优化与公共封装去重
- **定位**：`apps/admin-server/app.mbt`（`598-635`）、`apps/admin-server/auth/routes.mbt`（`92,156-159,186-297`）、`apps/admin-server/file/routes.mbt`（`9-11,46-205`）、`packages/server-common/migrate.mbt`（`367-368`）、`apps/admin-server/service_center/crypto_and_cache.mbt`（`74-96`）
- **改造内容**：
  1. 将 `app.mbt:598-635` 集中硬编码的 13 条 `repeat_guard` `(method, path)` 匹配分支下沉到各业务切片的路由选项中（随路由就近声明，避免改路径遗漏）。
  2. 清理 `auth/routes.mbt` 与 `file/routes.mbt` 在 `guard_group` 内冗余重复挂载的 `bearer_auth` / `require_authenticated()`。
  3. 优化 `packages/server-common/migrate.mbt:367-368`：将 `hash_password_auto(admin_init_password)` 改为惰性求值，仅在种子 `0002_rbac_core` 尚未执行时才计算 Argon2id，消除每次服务重启的无效 CPU 开销。
  4. 将重复的 `has_session_permission` 与 `resolve_actor_id`/`current_actor_id` 收敛至 `packages/server-common/`（或 `auth` 统一导出）。
- **验收标准**：重复提交防护单测全绿；已有种子库二次启动不再执行 Argon2id 哈希；`moon check --all` 零告警。

### - [x] `CA-12` [P2] 升级对齐 `ciallo` v0.5.0 Round 5（消除 `@0.0.0` 与下游垫片）
- **定位**：`apps/admin-server/moon.mod`、`apps/job-server/moon.mod`、`moon.work`、`apps/admin-server/app.mbt`（`224-255`）、`apps/job-server/config.mbt`（`94-116`）、`packages/server-common/helpers.mbt`（`230-284`）、`apps/admin-server/auth/routes.mbt`（`92-110`）
- **前置依赖**：`ciallo` v0.5.0 Round 5 (`TASK-06`、`TASK-10`、`TASK-11`、`TASK-13`、`TASK-14`) 落地
- **改造内容**：
  1. 将 `apps/admin-server/moon.mod` 与 `apps/job-server/moon.mod` 中 22 个 `unmbt/ciallo-*` 依赖统一升级至 `v0.5.0` 基线，彻底消除 `driver-mysql@0.0.0`、`kit-blob@0.0.0` 及版本错配。
  2. 用 `#ciallo.schema` 派生替换 `RawAdminConfig`（`app.mbt:224-255`）与 `RawJobConfig`（`config.mbt:94-116`）手写的 `SchemaNode::object([...])` 样板。
  3. 接入 `ciallo-orm` `AuditHook` 表级排除与操作级 `skip_audit`：重构 `packages/server-common/helpers.mbt:230-284`（`insert_ignore_exec`）减少裸 SQL 拼装；修复 `auth/routes.mbt:92-110` 登录态更新真正不覆写 `updated_at`（使实现与注释一致）。
  4. 接入 `HttpClient` `on_redirect` 完成代理安全重定向闭环；升级 `packages/api-client` 采用 Eden TS 的 `onUnauthorized` 协同能力。
- **验收标准**：`moon check --all`、`moon test --all`、`pnpm gen:check`、`pnpm test` 全部通过，全仓无 `@0.0.0` 依赖。
