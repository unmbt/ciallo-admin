# `unmbt/ciallo-admin` Architecture Blueprint

> **Reference Baseline**: `E:\project\zjzt\demo-starter` (Java 21 / Spring Boot 3.5 / Vue 3)  
> **Target Stack**: MoonBit (`moon.work`, Native + Node.js/Bun dual target) + pnpm Monorepo (`Vue 3` + `TypeScript` + `Naive UI` + `Vant 4`) on top of `../ciallo` v0.5 (Waves 1–5)  
> **Protocol Invariant**: Native REST + RFC 9457 `ProblemDetails` (zero `{ code, message, data }` envelope), `snake_case` MoonBit DTOs with `#ciallo.schema` + `#ciallo.serde(rename_all="camelCase")`, zero hand-written frontend API types (`ciallo-gen eden --target ts --with-runtime`).

---

## 1. Current State Audit & Gap Analysis

### 1.1 Live MySQL Test Database Findings (`127.0.0.1:3306/demo`)

Read-only inspection against `mysql://demo:123456@127.0.0.1:3306/demo`:

| Parameter | Observed Value | Architectural Impact |
| :--- | :--- | :--- |
| `VERSION()` | **`5.7.26`** | **MySQL 5.7 baseline** — must avoid 8.0-only features (`WITH RECURSIVE`, `FOR UPDATE SKIP LOCKED`, `CHECK` enforcement, functional indexes, `DEFAULT (expr)` on `JSON`/`TEXT`, `INSTANT` DDL). |
| `@@sql_mode` | `ONLY_FULL_GROUP_BY,STRICT_TRANS_TABLES,NO_ZERO_IN_DATE,NO_ZERO_DATE,ERROR_FOR_DIVISION_BY_ZERO,NO_AUTO_CREATE_USER,NO_ENGINE_SUBSTITUTION` | Strict mode enabled: every non-aggregated `SELECT` column in `GROUP BY` must be grouped; invalid dates/truncation fail hard. |
| `@@character_set_database` / `@@collation_database` | **`utf8` / `utf8_general_ci`** | **CRITICAL**: Database default is 3-byte `utf8`! Every `CREATE TABLE` **MUST** explicitly declare `ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci ROW_FORMAT=DYNAMIC` (or `utf8mb4_bin` for case-sensitive code tables). |
| `@@innodb_large_prefix` / `@@innodb_file_format` | `1` / `Barracuda` | `ROW_FORMAT=DYNAMIC` allows 3072-byte index prefixes (up to 768 `utf8mb4` chars). Still keep indexed `VARCHAR` columns `<= 191` where practical for maximum compatibility. |
| `@@lower_case_table_names` | `1` | Table names are stored/compared lowercase on Windows; always use lowercase `snake_case` table & column names. |
| `@@max_allowed_packet` | `16777216` (16 MiB) | Batch `INSERT` chunks (e.g., region import) must stay well under 4 MiB per statement (`insert_many` batch size 200–500 rows). |
| Existing Tables (`SHOW TABLE STATUS`) | **`[]` (Empty — 0 tables)** | Clean empty database ready for initial `ciallo-migrate` execution. |

### 1.2 What Is Already Built vs. What Remains

| Workspace Path | Already Built (Wave 1+2 Starter) | Remaining to Build |
| :--- | :--- | :--- |
| **Root** (`moon.work`, `ciallo.config.json`, `package.json`, `pnpm-workspace.yaml`) | Hybrid MoonBit + pnpm workspace; `pnpm gen`/`gen:check`/`lint:server`/`test:server`/`typecheck`/`build:web`; `ciallo.config.json` orchestrating `admin-server` + `job-server` dual-target builds & single DTO schema gen. | Add `../ciallo/packages/redis`, `../ciallo/packages/redis-plugin`, `../ciallo/packages/kit-compress` to `moon.work` (as Waves 4–5 land); expand `ciallo.config.json` `gen.schemas` for domain DTO files & `gen.migrations` for embedded SQL migrations. |
| **`packages/server-common`** | 7 starter DTOs (`PageQuery`, `PageResult[T]`, `UserItem`, `CreateUserReq`, `DictItem`, `SystemInfoResp`, `JobStatusItem`); `open_database` (MySQL/SQLite); `DatabaseLifecycle`; `enterprise_hooks()` (`BlockAttackHook` + `AuditHook(Millis)` + `SoftDeleteHook(ZeroOrId)`). | Split DTOs into domain modules (`dto_common.mbt`, `dto_auth.mbt`, `dto_rbac.mbt`, `dto_dict.mbt`, `dto_region.mbt`, `dto_file.mbt`, `dto_log.mbt`, `dto_job.mbt`, `dto_proxy.mbt`); add Snowflake ID generator factory (`@id.SnowflakeGenerator`), dual-dialect `migrations/` (`mysql/` + `sqlite/`) + `seeds/`, `.env` config loader (`kit-config`), and `DbLeaseLock` helper for MySQL/SQLite fallback locking. |
| **`apps/admin-server`** | Inline `init_admin_schema` for 2 tables (`sys_user`, `sys_dict`); 5 routes (`GET /system/info`, `GET/POST/DELETE /system/users`, `GET /system/dicts`); optional stateless JWT guard; OpenAPI `/docs` + `sync_openapi` test; Native + Node entrypoints. | Replace inline DDL with `ciallo-migrate` V1 migrations + idempotent seeds; upgrade auth to stateful `TokenSessionBundle` + `SafeAuth` + `require_permission`; add full vertical slices: `auth`, `rbac` (users/roles/menus/authz), `dict` (types/items/lookup), `region` (tree/closure/lookup/async CSV+XLSX import), `file` (multi-storage `BlobRegistry` + `Range` 206/416 preview), `log` (op/login/action audit), `job_admin` (console + cron preview + proxy trigger), `service_center` (configs + `AeadKeyRing` secrets + streaming proxy/debug gateway); add `concurrency_limit_guard` & `repeat_submit_guard`. |
| **`apps/job-server`** | Static 2-item `GET /api/v1/jobs`, `GET /api/v1/jobs/info`; `CronExpr::parse` validator; Native + Node entrypoints (no DB, no scheduler loop, no lock). | Connect shared MySQL/SQLite DB (`@common.open_database`); wire Wave 4 `CronRunner` (`@runtime.Lifecycle`) with dynamic DB sync from `sys_job`; plug `RedisLock` (primary) + `sys_job_lease` DB lock (fallback); persist execution history to `sys_job_log`; add internal authenticated `trigger_now` endpoint; implement built-in handlers (`audit_log_archive`, `session_cleanup`, `region_import_gc`, `proxy_health_probe`). |
| **`packages/api-client`** | Generated `admin.client.ts` (for 5 starter routes) + `createAdminApiClient` wrapper (Bearer injection, empty-query filter, `403 SAFE_AUTH_REQUIRED` single replay, 401/error hooks). | Regenerate `admin.client.ts` after all API routes land; add typed streaming download / `FormData` upload / `X-Proxy-Response-Mode` helpers and `BehaviorEvent` beacon helper while keeping zero hand-written DTOs. |
| **`packages/web-common`** | `formatProblemMessage`, `formatTimestamp`, `usePermission`. | Add `useLoading`, `useBoolean`, `useSubmit`, `useLatestRequest`, `useDict` / `useDictRefs`, `useFilePreview`, `useUploadQueue`, `BehaviorQueue` (debounced client action reporter), `formatFileSize`, `storage` (typed local/session storage), `tree` helpers (flat-to-tree, ancestor path, filter tree), `normalizeMenuLocation`. |
| **`apps/admin-pc`** | Minimal 100-line `App.vue` smoke demo (plain HTML table calling `systemInfo.get` & `systemUser.page`); Naive UI / Pinia / Vue Router / UnoCSS installed in `package.json` but unused. | Build full Naive UI admin app: UnoCSS config, `AdminLayout` (dynamic RBAC sidebar, breadcrumbs, header, theme), Pinia stores (`auth`, `app`, `dict`, `region`), Vue Router + RBAC route guard, `SafePasswordModal` wired to `onSafeAuthRequired`, shared `DataTable`/`SearchPanel`/`AuthWrapper`/`RegionCascader`/`FilePreviewModal`, and all CRUD pages (Login, Home, Users, Roles, Menus, Dicts, Regions+Import, Files, Logs, Jobs, Service Center + Proxy Debugger). |
| **`apps/admin-h5`** | Minimal 51-line `App.vue` smoke demo listing dicts; Vant 4 / Pinia / Vue Router / UnoCSS installed in `package.json` but unused. | Build full Vant 4 mobile admin app: UnoCSS config, mobile shell (`VanNavBar` + `VanTabbar`), Pinia `auth` store, Vue Router + auth guard, pages: Login, Home/Workbench, Profile (user/roles/safe-auth/logout), Dict browser, Region cascader browser, File upload/preview list, System & Job Monitor. |

### 1.3 Upstream `ciallo` Wave Dependencies

| `ciallo` Wave | Capabilities Unlocked for `ciallo-admin` | Status |
| :--- | :--- | :--- |
| **Wave 1 + 2** | `#ciallo.serde(rename_all="camelCase")`, Eden TS tag namespaces & `onError`/`shouldRetry`, multi-app CLI, `driver-mysql` (5.7/8.0), `migrate` MySQL support, `AuditHook`/`BlockAttackHook`/`SoftDeleteHook(ZeroOrId)` | **Completed** |
| **Wave 3** | `TokenSessionManager`/`TokenSessionBundle`, `require_permission`/`require_any_permission`/`require_safe_once`, CORS `allow_localhost_any_port` + 403 preflight, `AeadKeyRing`, `concurrency_limit_guard`, `repeat_submit_guard`, Unicode masking, `.env` loader | **In Progress (parallel swarm)** |
| **Wave 4** | `RedisLock` + `RedisKvStore` (`ciallo-redis`), `CronExpr::parse_with_seconds` / `next_run_ms` / `next_n_runs_ms`, resident `CronRunner` (`@runtime.Lifecycle`) | **In Progress (parallel swarm)** |
| **Wave 5** | `S3BlobStore` + `BlobRegistry` + streaming `put_stream`/`get_stream`/`get_range` + `Range` 206/416, streaming `HttpClient` + `filter_hop_by_hop_headers` + `WeightedCache` + `InflateStreamDecoder` | **Planned** (admin slices can build against `BlobStore`/`HttpClient` traits now and wire streaming upgrades cleanly) |

---

## 2. Database Architecture & MySQL 5.7/8.0 Migration Plan

### 2.1 Core Schema Conventions (`ciallo-orm` + `ciallo-migrate`)

1. **Primary Keys**: Application-generated 64-bit Snowflake IDs (`@id.SnowflakeGenerator`, `BIGINT NOT NULL PRIMARY KEY`) for all business entities and append-only logs. Eliminates MySQL 5.7 lack of `INSERT ... RETURNING` and keeps JS/TS IDs lossless as `Int64String`.
2. **Audit Columns (aligned with `enterprise_hooks()`)**:
   - Mutable business tables carry:
     - `created_at BIGINT NOT NULL DEFAULT 0` (UTC epoch milliseconds — filled by `AuditHook(Millis)`)
     - `updated_at BIGINT NOT NULL DEFAULT 0` (UTC epoch milliseconds — filled by `AuditHook(Millis)`)
     - `created_by VARCHAR(64) NULL` (filled from `QueryContext.actor_id`, formatted as string user ID or actor label)
     - `updated_by VARCHAR(64) NULL`
   - Append-only log/association tables carry explicit event/creation millisecond timestamps (`occurred_at`, `created_at`) and bypass `SoftDeleteHook` via `QueryContext(skip_soft_delete=true)` (no `deleted` column).
3. **Soft Delete (`SoftDeleteHook(ZeroOrId(id_col="id"))`)**:
   - Mutable entity tables include `deleted BIGINT NOT NULL DEFAULT 0`.
   - Active rows have `deleted = 0`; soft-deleted rows have `deleted = id`.
   - Reusable unique business keys use composite unique indexes `(biz_key, deleted)` (e.g., `uk_sys_user_name_deleted (user_name, deleted)`, `uk_sys_role_code_deleted (role_code, deleted)`).
   - Permanent historical codes (`sys_dict_type.code`, `sys_dict_item(type_id, item_value)`, `sys_region.code`, `sc_service.service_code`, `sc_endpoint(service_id, interface_code)`, `sys_job.job_code`) keep unique indexes **without** `deleted`, matching `demo-starter`'s permanent-code invariant so historical references are never hijacked.
4. **Terminology Alignment (`demo-starter` → `ciallo-admin`)**:
   - `demo-starter`'s `sys_group` / `sys_user_group` / `sys_group_menu` map 1:1 to **`sys_role` / `sys_user_role` / `sys_role_menu`** in `ciallo-admin` (retaining `parent_id` display-only role tree, `data_scope`, and non-inheriting direct permissions).
   - `demo-starter`'s `sys_operate_log` / `sys_behavior_log` map 1:1 to **`sys_op_log`** / **`sys_action_log`** (plus **`sys_login_log`**).
   - `demo-starter`'s Flowable BPMN (`ACT_*` / `wf_*`) tables are **explicitly excluded** per `ciallo` Non-Goals.
5. **Dual-Dialect Migrations (`ciallo-migrate`)**:
   - Maintain canonical SQL migration files under `packages/server-common/migrations/`:
     - `mysql/0001_init.sql` (MySQL 5.7.26 / 8.0+ DDL — every table specifies `ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 ... ROW_FORMAT=DYNAMIC`)
     - `sqlite/0001_init.sql` (SQLite equivalent for fast unit/integration tests and zero-setup local dev)
     - `seeds/0001_seed.sql` (ANSI-compatible idempotent seed SQL or dialect-dispatched `SeedFile` using `INSERT IGNORE` / `ON CONFLICT DO NOTHING`)
   - Embedded into MoonBit via `ciallo-gen migrations` (configured in `ciallo.config.json`), executed once at `admin-server` startup via `@migrate.apply_migrations(handle.driver, migrations)` (protected by MySQL `GET_LOCK` advisory lock in `ciallo-migrate`) and `@migrate.run_seeds(handle.driver, seeds)`.
   - `job-server` connects to the **same database** (`DB_URL`) and does **not** run DDL migrations (only `admin-server` owns schema evolution).

### 2.2 Complete MySQL 5.7.26+ DDL (`0001_init.sql`)

#### Domain 1: RBAC & Authentication (6 tables)

```sql
CREATE TABLE IF NOT EXISTS `sys_user` (
  `id` BIGINT NOT NULL PRIMARY KEY,
  `user_name` VARCHAR(64) NOT NULL,
  `password_hash` VARCHAR(255) NOT NULL,
  `nick_name` VARCHAR(64) NOT NULL,
  `avatar` VARCHAR(512) NULL,
  `phone` VARCHAR(20) NULL,
  `email` VARCHAR(128) NULL,
  `gender` TINYINT NOT NULL DEFAULT 0 COMMENT '0-unknown, 1-male, 2-female',
  `status` TINYINT NOT NULL DEFAULT 1 COMMENT '1-enabled, 0-disabled',
  `is_admin` TINYINT NOT NULL DEFAULT 0 COMMENT '1-super admin, 0-normal',
  `dept_id` BIGINT NULL,
  `last_login_at` BIGINT NULL,
  `last_login_ip` VARCHAR(64) NULL,
  `remark` VARCHAR(500) NULL,
  `deleted` BIGINT NOT NULL DEFAULT 0,
  `created_at` BIGINT NOT NULL DEFAULT 0,
  `updated_at` BIGINT NOT NULL DEFAULT 0,
  `created_by` VARCHAR(64) NULL,
  `updated_by` VARCHAR(64) NULL,
  UNIQUE KEY `uk_sys_user_name_deleted` (`user_name`, `deleted`),
  KEY `idx_sys_user_dept` (`dept_id`, `deleted`),
  KEY `idx_sys_user_phone` (`phone`),
  KEY `idx_sys_user_status` (`status`, `deleted`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci ROW_FORMAT=DYNAMIC;

CREATE TABLE IF NOT EXISTS `sys_role` (
  `id` BIGINT NOT NULL PRIMARY KEY,
  `parent_id` BIGINT NOT NULL DEFAULT 0 COMMENT 'Display-only hierarchy; no permission inheritance',
  `role_code` VARCHAR(64) NOT NULL,
  `role_name` VARCHAR(64) NOT NULL,
  `sort_order` INT NOT NULL DEFAULT 0,
  `status` TINYINT NOT NULL DEFAULT 1,
  `data_scope` TINYINT NOT NULL DEFAULT 1 COMMENT '1-all, 2-dept+sub, 3-dept, 4-self, 5-custom',
  `remark` VARCHAR(500) NULL,
  `deleted` BIGINT NOT NULL DEFAULT 0,
  `created_at` BIGINT NOT NULL DEFAULT 0,
  `updated_at` BIGINT NOT NULL DEFAULT 0,
  `created_by` VARCHAR(64) NULL,
  `updated_by` VARCHAR(64) NULL,
  UNIQUE KEY `uk_sys_role_code_deleted` (`role_code`, `deleted`),
  KEY `idx_sys_role_parent_deleted` (`parent_id`, `deleted`),
  KEY `idx_sys_role_sort` (`sort_order`, `id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci ROW_FORMAT=DYNAMIC;

CREATE TABLE IF NOT EXISTS `sys_user_role` (
  `id` BIGINT NOT NULL PRIMARY KEY,
  `user_id` BIGINT NOT NULL,
  `role_id` BIGINT NOT NULL,
  `created_at` BIGINT NOT NULL DEFAULT 0,
  UNIQUE KEY `uk_sys_user_role` (`user_id`, `role_id`),
  KEY `idx_sys_role_user` (`role_id`, `user_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci ROW_FORMAT=DYNAMIC;

CREATE TABLE IF NOT EXISTS `sys_menu` (
  `id` BIGINT NOT NULL PRIMARY KEY,
  `parent_id` BIGINT NOT NULL DEFAULT 0,
  `menu_type` VARCHAR(16) NOT NULL COMMENT 'DIR | MENU | BUTTON',
  `menu_name` VARCHAR(64) NOT NULL,
  `route_path` VARCHAR(255) NULL,
  `permission_code` VARCHAR(128) NULL,
  `icon` VARCHAR(64) NULL,
  `sort_order` INT NOT NULL DEFAULT 0,
  `status` TINYINT NOT NULL DEFAULT 1,
  `visible` TINYINT NOT NULL DEFAULT 1,
  `keep_alive` TINYINT NOT NULL DEFAULT 0,
  `is_external` TINYINT NOT NULL DEFAULT 0,
  `external_url` VARCHAR(512) NULL,
  `remark` VARCHAR(500) NULL,
  `deleted` BIGINT NOT NULL DEFAULT 0,
  `created_at` BIGINT NOT NULL DEFAULT 0,
  `updated_at` BIGINT NOT NULL DEFAULT 0,
  `created_by` VARCHAR(64) NULL,
  `updated_by` VARCHAR(64) NULL,
  KEY `idx_sys_menu_parent_sort` (`parent_id`, `deleted`, `sort_order`, `id`),
  KEY `idx_sys_menu_perm` (`permission_code`, `deleted`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci ROW_FORMAT=DYNAMIC;

CREATE TABLE IF NOT EXISTS `sys_role_menu` (
  `id` BIGINT NOT NULL PRIMARY KEY,
  `role_id` BIGINT NOT NULL,
  `menu_id` BIGINT NOT NULL,
  `created_at` BIGINT NOT NULL DEFAULT 0,
  UNIQUE KEY `uk_sys_role_menu` (`role_id`, `menu_id`),
  KEY `idx_sys_menu_role` (`menu_id`, `role_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci ROW_FORMAT=DYNAMIC;

CREATE TABLE IF NOT EXISTS `sys_rbac_revision` (
  `id` INT NOT NULL PRIMARY KEY,
  `revision` BIGINT NOT NULL DEFAULT 0
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
```

#### Domain 2: Dictionaries (3 tables)

```sql
CREATE TABLE IF NOT EXISTS `sys_dict_type_tree_lock` (
  `id` INT NOT NULL PRIMARY KEY
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin;

CREATE TABLE IF NOT EXISTS `sys_dict_type` (
  `id` BIGINT NOT NULL PRIMARY KEY,
  `parent_id` BIGINT NOT NULL DEFAULT 0 COMMENT 'Classification tree only; no status cascade',
  `code` VARCHAR(64) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  `name` VARCHAR(128) NOT NULL,
  `structure` VARCHAR(8) CHARACTER SET ascii NOT NULL COMMENT 'FLAT | TREE',
  `status` TINYINT NOT NULL DEFAULT 0,
  `sort_order` INT NOT NULL DEFAULT 0,
  `remark` VARCHAR(500) NULL,
  `version` BIGINT NOT NULL DEFAULT 1,
  `deleted` BIGINT NOT NULL DEFAULT 0,
  `created_at` BIGINT NOT NULL DEFAULT 0,
  `updated_at` BIGINT NOT NULL DEFAULT 0,
  `created_by` VARCHAR(64) NULL,
  `updated_by` VARCHAR(64) NULL,
  UNIQUE KEY `uk_sys_dict_type_code` (`code`),
  KEY `idx_sys_dict_type_page` (`deleted`, `sort_order`, `id`),
  KEY `idx_sys_dict_type_parent` (`parent_id`, `deleted`, `sort_order`, `id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin ROW_FORMAT=DYNAMIC;

CREATE TABLE IF NOT EXISTS `sys_dict_item` (
  `id` BIGINT NOT NULL PRIMARY KEY,
  `type_id` BIGINT NOT NULL,
  `parent_id` BIGINT NOT NULL DEFAULT 0,
  `item_value` VARCHAR(128) COLLATE utf8mb4_bin NOT NULL,
  `label` VARCHAR(128) NOT NULL,
  `status` TINYINT NOT NULL DEFAULT 0,
  `sort_order` INT NOT NULL DEFAULT 0,
  `remark` VARCHAR(500) NULL,
  `version` BIGINT NOT NULL DEFAULT 1,
  `deleted` BIGINT NOT NULL DEFAULT 0,
  `created_at` BIGINT NOT NULL DEFAULT 0,
  `updated_at` BIGINT NOT NULL DEFAULT 0,
  `created_by` VARCHAR(64) NULL,
  `updated_by` VARCHAR(64) NULL,
  UNIQUE KEY `uk_sys_dict_item_code` (`type_id`, `item_value`),
  KEY `idx_sys_dict_item_page` (`type_id`, `parent_id`, `deleted`, `sort_order`, `id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin ROW_FORMAT=DYNAMIC;
```

#### Domain 3: Administrative Regions, Closure & Async Import Staging (9 tables)

```sql
CREATE TABLE IF NOT EXISTS `sys_region` (
  `id` BIGINT NOT NULL PRIMARY KEY,
  `parent_id` BIGINT NOT NULL DEFAULT 0,
  `code` VARCHAR(12) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  `name` VARCHAR(128) NOT NULL,
  `level` INT NOT NULL COMMENT '1-province, 2-city, 3-county, 4-town, 5-village',
  `status` TINYINT NOT NULL DEFAULT 0,
  `sort_order` INT NOT NULL DEFAULT 0,
  `remark` VARCHAR(500) NULL,
  `version` BIGINT NOT NULL DEFAULT 1,
  `deleted` BIGINT NOT NULL DEFAULT 0,
  `created_at` BIGINT NOT NULL DEFAULT 0,
  `updated_at` BIGINT NOT NULL DEFAULT 0,
  `created_by` VARCHAR(64) NULL,
  `updated_by` VARCHAR(64) NULL,
  UNIQUE KEY `uk_sys_region_code` (`code`),
  KEY `idx_sys_region_page` (`parent_id`, `deleted`, `sort_order`, `id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin ROW_FORMAT=DYNAMIC;

CREATE TABLE IF NOT EXISTS `sys_region_closure` (
  `ancestor_id` BIGINT NOT NULL,
  `descendant_id` BIGINT NOT NULL,
  `depth` INT NOT NULL COMMENT '0-self, 1-child, >1-descendant',
  PRIMARY KEY (`ancestor_id`, `descendant_id`),
  KEY `idx_sys_region_ancestor` (`descendant_id`, `depth`, `ancestor_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin;

CREATE TABLE IF NOT EXISTS `sys_region_revision` (
  `id` INT NOT NULL PRIMARY KEY,
  `revision` BIGINT NOT NULL DEFAULT 1
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin;

CREATE TABLE IF NOT EXISTS `sys_region_import_job` (
  `id` BIGINT NOT NULL PRIMARY KEY,
  `owner_id` BIGINT NOT NULL,
  `confirmed_by` BIGINT NULL,
  `state` VARCHAR(32) NOT NULL COMMENT 'UPLOADED|PARSING|PREVIEW_READY|APPLYING|SUCCESS|FAILED|CANCELLED',
  `format` VARCHAR(8) NOT NULL COMMENT 'CSV | XLSX',
  `storage_id` VARCHAR(64) NULL,
  `object_id` VARCHAR(512) NULL,
  `sha256` CHAR(64) CHARACTER SET ascii COLLATE ascii_bin NULL,
  `base_revision` BIGINT NULL,
  `preview_version` BIGINT NOT NULL DEFAULT 0,
  `lease_owner` VARCHAR(64) NULL,
  `lease_until_ms` BIGINT NOT NULL DEFAULT 0,
  `execution_token` BIGINT NOT NULL DEFAULT 0,
  `stage_id` BIGINT NOT NULL DEFAULT 0,
  `cancel_requested` TINYINT NOT NULL DEFAULT 0,
  `retryable` TINYINT NOT NULL DEFAULT 0,
  `processed` BIGINT NOT NULL DEFAULT 0,
  `created_count` BIGINT NOT NULL DEFAULT 0,
  `updated_count` BIGINT NOT NULL DEFAULT 0,
  `skipped_count` BIGINT NOT NULL DEFAULT 0,
  `error_count` BIGINT NOT NULL DEFAULT 0,
  `failure_code` VARCHAR(64) NULL,
  `created_at` BIGINT NOT NULL DEFAULT 0,
  `updated_at` BIGINT NOT NULL DEFAULT 0,
  `cleaned` TINYINT NOT NULL DEFAULT 0,
  KEY `idx_region_import_queue` (`state`, `lease_until_ms`, `created_at`),
  KEY `idx_region_import_owner` (`owner_id`, `created_at`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin ROW_FORMAT=DYNAMIC;

CREATE TABLE IF NOT EXISTS `sys_region_import_generation` (
  `id` BIGINT NOT NULL PRIMARY KEY,
  `job_id` BIGINT NOT NULL,
  `created_at` BIGINT NOT NULL DEFAULT 0,
  KEY `idx_region_gen_job` (`job_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin;

CREATE TABLE IF NOT EXISTS `sys_region_import_input` (
  `job_id` BIGINT NOT NULL,
  `row_no` BIGINT NOT NULL,
  `node_id` BIGINT NOT NULL,
  `code` VARCHAR(12) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  `name` VARCHAR(128) NOT NULL,
  `level` INT NOT NULL,
  `parent_code` VARCHAR(12) CHARACTER SET ascii COLLATE ascii_bin NULL,
  `status` TINYINT NOT NULL,
  `sort_order` INT NOT NULL,
  `remark` VARCHAR(500) NULL,
  PRIMARY KEY (`job_id`, `code`),
  UNIQUE KEY `uk_region_input_row` (`job_id`, `row_no`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin ROW_FORMAT=DYNAMIC;

CREATE TABLE IF NOT EXISTS `sys_region_import_row` (
  `job_id` BIGINT NOT NULL,
  `node_id` BIGINT NOT NULL,
  `code` VARCHAR(12) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  `name` VARCHAR(128) NOT NULL,
  `level` INT NOT NULL,
  `parent_id` BIGINT NOT NULL,
  `parent_code` VARCHAR(12) CHARACTER SET ascii COLLATE ascii_bin NULL,
  `status` TINYINT NOT NULL,
  `sort_order` INT NOT NULL,
  `remark` VARCHAR(500) NULL,
  `before_name` VARCHAR(128) NULL,
  `before_parent_id` BIGINT NULL,
  `before_status` TINYINT NULL,
  `before_sort_order` INT NULL,
  `before_remark` VARCHAR(500) NULL,
  `before_effective` TINYINT NOT NULL DEFAULT 0,
  `after_effective` TINYINT NOT NULL DEFAULT 0,
  `version` BIGINT NOT NULL,
  `action` VARCHAR(16) NOT NULL COMMENT 'CREATE | UPDATE | UNCHANGED',
  `moved` TINYINT NOT NULL DEFAULT 0,
  `status_changed` TINYINT NOT NULL DEFAULT 0,
  PRIMARY KEY (`job_id`, `node_id`),
  UNIQUE KEY `uk_region_proj_code` (`job_id`, `code`),
  KEY `idx_region_proj_parent` (`job_id`, `parent_id`),
  KEY `idx_region_proj_action` (`job_id`, `action`, `node_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin ROW_FORMAT=DYNAMIC;

CREATE TABLE IF NOT EXISTS `sys_region_import_closure` (
  `job_id` BIGINT NOT NULL,
  `ancestor_id` BIGINT NOT NULL,
  `descendant_id` BIGINT NOT NULL,
  `depth` INT NOT NULL,
  PRIMARY KEY (`job_id`, `ancestor_id`, `descendant_id`),
  KEY `idx_region_import_ancestor` (`job_id`, `descendant_id`, `depth`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin;

CREATE TABLE IF NOT EXISTS `sys_region_import_error` (
  `job_id` BIGINT NOT NULL,
  `row_no` BIGINT NOT NULL,
  `message` VARCHAR(256) NOT NULL,
  PRIMARY KEY (`job_id`, `row_no`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin;
```

#### Domain 4: Unified File Storage & Storage Instances (2 tables)

```sql
CREATE TABLE IF NOT EXISTS `sys_storage_instance` (
  `id` BIGINT NOT NULL PRIMARY KEY,
  `storage_id` VARCHAR(64) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  `storage_name` VARCHAR(128) NOT NULL,
  `provider` VARCHAR(16) CHARACTER SET ascii NOT NULL COMMENT 'LOCAL | S3 | MEMORY',
  `is_default` TINYINT NOT NULL DEFAULT 0,
  `status` TINYINT NOT NULL DEFAULT 1,
  `config_json` LONGTEXT NOT NULL COMMENT 'Non-secret JSON: rootDir / endpoint / region / bucket / pathStyle / maxBytes',
  `secrets_ciphertext` LONGTEXT NULL COMMENT 'AeadKeyRing encrypted secretAccessKey envelope',
  `remark` VARCHAR(500) NULL,
  `deleted` BIGINT NOT NULL DEFAULT 0,
  `created_at` BIGINT NOT NULL DEFAULT 0,
  `updated_at` BIGINT NOT NULL DEFAULT 0,
  `created_by` VARCHAR(64) NULL,
  `updated_by` VARCHAR(64) NULL,
  UNIQUE KEY `uk_sys_storage_id_deleted` (`storage_id`, `deleted`),
  KEY `idx_sys_storage_default` (`is_default`, `status`, `deleted`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci ROW_FORMAT=DYNAMIC;

CREATE TABLE IF NOT EXISTS `sys_file` (
  `id` BIGINT NOT NULL PRIMARY KEY,
  `storage_id` VARCHAR(64) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  `object_id` VARCHAR(512) NOT NULL,
  `original_filename` VARCHAR(512) NOT NULL,
  `size` BIGINT NOT NULL,
  `content_type` VARCHAR(255) NOT NULL,
  `sha256` CHAR(64) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  `deleted` BIGINT NOT NULL DEFAULT 0,
  `created_at` BIGINT NOT NULL DEFAULT 0,
  `updated_at` BIGINT NOT NULL DEFAULT 0,
  `created_by` VARCHAR(64) NULL,
  `updated_by` VARCHAR(64) NULL,
  KEY `idx_sys_file_created` (`deleted`, `created_at`, `id`),
  KEY `idx_sys_file_storage` (`storage_id`, `deleted`),
  KEY `idx_sys_file_sha256` (`sha256`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci ROW_FORMAT=DYNAMIC;
```

#### Domain 5: Log Center — Operation, Login & Action Logs (3 append-only tables)

```sql
CREATE TABLE IF NOT EXISTS `sys_op_log` (
  `id` BIGINT NOT NULL PRIMARY KEY,
  `operate_at` BIGINT NOT NULL,
  `application_name` VARCHAR(64) NOT NULL,
  `operator_id` BIGINT NULL,
  `operator_name` VARCHAR(64) NULL,
  `operator_nickname` VARCHAR(64) NULL,
  `module` VARCHAR(64) NOT NULL,
  `title` VARCHAR(128) NOT NULL,
  `op_type` VARCHAR(32) NOT NULL COMMENT 'CREATE|UPDATE|DELETE|CHANGE_STATUS|RESET_PASSWORD|GRANT|TRIGGER|OTHER',
  `target_id` VARCHAR(128) NULL,
  `request_method` VARCHAR(16) NULL,
  `request_path` VARCHAR(512) NULL,
  `client_ip` VARCHAR(64) NULL,
  `client_app` VARCHAR(32) NULL,
  `user_agent` VARCHAR(512) NULL,
  `trace_id` VARCHAR(128) NULL,
  `operation_id` VARCHAR(64) NULL,
  `page_path` VARCHAR(512) NULL,
  `ui_action_code` VARCHAR(64) NULL,
  `duration_ms` BIGINT NOT NULL DEFAULT 0,
  `status` VARCHAR(16) NOT NULL COMMENT 'SUCCESS | FAILURE',
  `request_params` MEDIUMTEXT NULL COMMENT 'Masked bounded JSON snapshot',
  `error_code` VARCHAR(64) NULL,
  `error_summary` VARCHAR(256) NULL,
  `capture_failed` TINYINT NOT NULL DEFAULT 0,
  KEY `idx_op_log_time` (`operate_at`, `id`),
  KEY `idx_op_log_operator` (`operator_id`, `operate_at`),
  KEY `idx_op_log_module` (`module`, `op_type`, `operate_at`),
  KEY `idx_op_log_trace` (`trace_id`),
  KEY `idx_op_log_status` (`status`, `operate_at`),
  KEY `idx_op_log_operation` (`operation_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci ROW_FORMAT=DYNAMIC;

CREATE TABLE IF NOT EXISTS `sys_login_log` (
  `id` BIGINT NOT NULL PRIMARY KEY,
  `login_at` BIGINT NOT NULL,
  `application_name` VARCHAR(64) NOT NULL,
  `operator_id` BIGINT NULL,
  `operator_name` VARCHAR(64) NULL,
  `operator_nickname` VARCHAR(64) NULL,
  `attempted_username` VARCHAR(64) NULL,
  `login_method` VARCHAR(32) NOT NULL COMMENT 'PASSWORD | SAFE_AUTH | LOGOUT',
  `status` VARCHAR(16) NOT NULL COMMENT 'SUCCESS | FAILURE',
  `failure_reason` VARCHAR(64) NULL,
  `error_code` VARCHAR(64) NULL,
  `duration_ms` BIGINT NOT NULL DEFAULT 0,
  `client_ip` VARCHAR(64) NULL,
  `client_app` VARCHAR(32) NULL,
  `user_agent` VARCHAR(512) NULL,
  `trace_id` VARCHAR(128) NULL,
  KEY `idx_login_log_time` (`login_at`, `id`),
  KEY `idx_login_log_operator` (`operator_id`, `login_at`),
  KEY `idx_login_log_account` (`attempted_username`, `login_at`),
  KEY `idx_login_log_status` (`status`, `login_at`),
  KEY `idx_login_log_trace` (`trace_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci ROW_FORMAT=DYNAMIC;

CREATE TABLE IF NOT EXISTS `sys_action_log` (
  `id` BIGINT NOT NULL PRIMARY KEY,
  `application_name` VARCHAR(64) NOT NULL,
  `operator_id` BIGINT NOT NULL,
  `operator_name` VARCHAR(64) NULL,
  `operator_nickname` VARCHAR(64) NULL,
  `event_id` VARCHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  `occurred_at` BIGINT NOT NULL,
  `received_at` BIGINT NOT NULL,
  `event_type` VARCHAR(32) NOT NULL COMMENT 'PAGE_VIEW | COPY | PRINT | EXPORT | CLICK',
  `action_code` VARCHAR(64) NOT NULL,
  `action_name` VARCHAR(128) NOT NULL,
  `target_id` VARCHAR(128) NULL,
  `page_path` VARCHAR(512) NULL,
  `page_name` VARCHAR(128) NULL,
  `result` VARCHAR(16) NOT NULL COMMENT 'TRIGGERED | SUCCESS | FAILURE',
  `detail_json` TEXT NULL,
  `failure_reason` VARCHAR(64) NULL,
  `client_ip` VARCHAR(64) NULL,
  `client_app` VARCHAR(32) NULL,
  `trace_id` VARCHAR(128) NULL,
  `operation_id` VARCHAR(64) NULL,
  UNIQUE KEY `uk_action_log_event` (`operator_id`, `event_id`),
  KEY `idx_action_log_time` (`received_at`, `id`),
  KEY `idx_action_log_operator` (`operator_id`, `received_at`),
  KEY `idx_action_log_type` (`event_type`, `received_at`),
  KEY `idx_action_log_trace` (`trace_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci ROW_FORMAT=DYNAMIC;
```

> **Note on `JSON` columns**: We store `detail_json` / `config_json` / `*_json` as `TEXT` / `LONGTEXT` rather than MySQL `JSON` so SQLite and MySQL 5.7.26 share 100% identical parameterized binding & zero MySQL 5.7 `JSON` edge cases.

#### Domain 6: Scheduled Jobs & Distributed DB Lease (3 tables)

```sql
CREATE TABLE IF NOT EXISTS `sys_job` (
  `id` BIGINT NOT NULL PRIMARY KEY,
  `job_code` VARCHAR(64) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  `job_name` VARCHAR(128) NOT NULL,
  `job_group` VARCHAR(64) NOT NULL DEFAULT 'DEFAULT',
  `handler_key` VARCHAR(128) CHARACTER SET ascii NOT NULL,
  `cron_expr` VARCHAR(64) CHARACTER SET ascii NOT NULL,
  `tz_offset_mins` INT NOT NULL DEFAULT 480 COMMENT 'Default UTC+8',
  `payload_json` TEXT NULL,
  `disallow_concurrent` TINYINT NOT NULL DEFAULT 1,
  `timeout_ms` INT NOT NULL DEFAULT 60000,
  `status` TINYINT NOT NULL DEFAULT 1 COMMENT '1-enabled, 0-paused',
  `remark` VARCHAR(500) NULL,
  `version` BIGINT NOT NULL DEFAULT 1,
  `deleted` BIGINT NOT NULL DEFAULT 0,
  `created_at` BIGINT NOT NULL DEFAULT 0,
  `updated_at` BIGINT NOT NULL DEFAULT 0,
  `created_by` VARCHAR(64) NULL,
  `updated_by` VARCHAR(64) NULL,
  UNIQUE KEY `uk_sys_job_code` (`job_code`),
  KEY `idx_sys_job_status` (`status`, `deleted`, `id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci ROW_FORMAT=DYNAMIC;

CREATE TABLE IF NOT EXISTS `sys_job_log` (
  `id` BIGINT NOT NULL PRIMARY KEY,
  `job_id` BIGINT NOT NULL,
  `job_code` VARCHAR(64) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  `job_name` VARCHAR(128) NOT NULL,
  `handler_key` VARCHAR(128) CHARACTER SET ascii NOT NULL,
  `trigger_type` VARCHAR(16) CHARACTER SET ascii NOT NULL COMMENT 'CRON | MANUAL',
  `trace_id` VARCHAR(128) NULL,
  `node_id` VARCHAR(128) NOT NULL,
  `status` VARCHAR(16) CHARACTER SET ascii NOT NULL COMMENT 'RUNNING | SUCCESS | FAILURE | SKIPPED',
  `started_at` BIGINT NOT NULL,
  `finished_at` BIGINT NULL,
  `duration_ms` BIGINT NOT NULL DEFAULT 0,
  `message` VARCHAR(500) NULL,
  `error_detail` MEDIUMTEXT NULL,
  KEY `idx_sys_job_log_job` (`job_id`, `started_at`, `id`),
  KEY `idx_sys_job_log_time` (`started_at`, `id`),
  KEY `idx_sys_job_log_status` (`status`, `started_at`),
  KEY `idx_sys_job_log_trace` (`trace_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci ROW_FORMAT=DYNAMIC;

CREATE TABLE IF NOT EXISTS `sys_job_lease` (
  `lock_key` VARCHAR(128) CHARACTER SET ascii COLLATE ascii_bin NOT NULL PRIMARY KEY,
  `lease_owner` VARCHAR(128) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  `lease_until_ms` BIGINT NOT NULL,
  `updated_at` BIGINT NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin;
```

#### Domain 7: Service Center / Dynamic HTTP Proxy (5 tables)

```sql
CREATE TABLE IF NOT EXISTS `sc_service` (
  `id` BIGINT NOT NULL PRIMARY KEY,
  `revision` BIGINT NOT NULL DEFAULT 1,
  `status` TINYINT NOT NULL DEFAULT 0,
  `deleted` BIGINT NOT NULL DEFAULT 0,
  `created_at` BIGINT NOT NULL DEFAULT 0,
  `updated_at` BIGINT NOT NULL DEFAULT 0,
  `created_by` VARCHAR(64) NULL,
  `updated_by` VARCHAR(64) NULL,
  `service_code` VARCHAR(64) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  `service_name` VARCHAR(128) NOT NULL,
  `service_type` VARCHAR(16) CHARACTER SET ascii NOT NULL COMMENT 'BUSINESS | AUTH',
  `base_url` VARCHAR(1024) NOT NULL,
  `description` VARCHAR(1000) NULL,
  `auth_service_id` BIGINT NULL,
  `transform_mode` VARCHAR(16) CHARACTER SET ascii NOT NULL DEFAULT 'NONE',
  `structure_id` BIGINT NULL,
  `transformer_key` VARCHAR(128) CHARACTER SET ascii NULL,
  `auth_config_json` LONGTEXT NULL,
  `transport_json` LONGTEXT NOT NULL,
  `secrets_ciphertext` LONGTEXT NULL COMMENT 'AeadKeyRing encrypted secret slots map',
  UNIQUE KEY `uk_sc_service_code` (`service_code`),
  KEY `idx_sc_service_auth` (`auth_service_id`, `deleted`),
  KEY `idx_sc_service_structure` (`structure_id`, `deleted`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin ROW_FORMAT=DYNAMIC;

CREATE TABLE IF NOT EXISTS `sc_endpoint` (
  `id` BIGINT NOT NULL PRIMARY KEY,
  `revision` BIGINT NOT NULL DEFAULT 1,
  `status` TINYINT NOT NULL DEFAULT 0,
  `deleted` BIGINT NOT NULL DEFAULT 0,
  `created_at` BIGINT NOT NULL DEFAULT 0,
  `updated_at` BIGINT NOT NULL DEFAULT 0,
  `created_by` VARCHAR(64) NULL,
  `updated_by` VARCHAR(64) NULL,
  `service_id` BIGINT NOT NULL,
  `interface_code` VARCHAR(64) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  `interface_name` VARCHAR(128) NOT NULL,
  `http_method` VARCHAR(8) CHARACTER SET ascii NOT NULL,
  `route_path` VARCHAR(160) COLLATE utf8mb4_bin NOT NULL,
  `upstream_path` VARCHAR(1024) NOT NULL,
  `description` VARCHAR(2000) NULL,
  `request_body_type` VARCHAR(16) CHARACTER SET ascii NOT NULL DEFAULT 'NONE',
  `response_mode` VARCHAR(16) CHARACTER SET ascii NOT NULL DEFAULT 'STANDARD',
  `target_service_id` BIGINT NULL,
  `structure_id` BIGINT NULL,
  `preset_params_json` LONGTEXT NOT NULL,
  `preset_headers_json` LONGTEXT NOT NULL,
  `allowed_headers_json` LONGTEXT NOT NULL,
  `cache_policy_json` LONGTEXT NOT NULL,
  `transport_override_json` LONGTEXT NOT NULL,
  `allowed_applications_json` LONGTEXT NOT NULL,
  `access_policies_json` LONGTEXT NOT NULL,
  `context_bindings_json` LONGTEXT NOT NULL,
  `invoke_permission` VARCHAR(128) CHARACTER SET ascii NOT NULL,
  `secrets_ciphertext` LONGTEXT NULL,
  UNIQUE KEY `uk_sc_endpoint_code` (`service_id`, `interface_code`),
  UNIQUE KEY `uk_sc_endpoint_path` (`service_id`, `http_method`, `route_path`, `deleted`),
  KEY `idx_sc_endpoint_target` (`target_service_id`, `deleted`),
  KEY `idx_sc_endpoint_structure` (`structure_id`, `deleted`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin ROW_FORMAT=DYNAMIC;

CREATE TABLE IF NOT EXISTS `sc_structure` (
  `id` BIGINT NOT NULL PRIMARY KEY,
  `revision` BIGINT NOT NULL DEFAULT 1,
  `status` TINYINT NOT NULL DEFAULT 0,
  `deleted` BIGINT NOT NULL DEFAULT 0,
  `created_at` BIGINT NOT NULL DEFAULT 0,
  `updated_at` BIGINT NOT NULL DEFAULT 0,
  `created_by` VARCHAR(64) NULL,
  `updated_by` VARCHAR(64) NULL,
  `title` VARCHAR(128) NOT NULL,
  `description` VARCHAR(1000) NULL,
  `request_mapping_json` LONGTEXT NOT NULL,
  `result_kind` VARCHAR(8) CHARACTER SET ascii NOT NULL DEFAULT 'SINGLE',
  `status_pointer` VARCHAR(512) NULL,
  `success_values_json` LONGTEXT NULL,
  `message_pointer` VARCHAR(512) NULL,
  `data_pointer` VARCHAR(512) NOT NULL DEFAULT '',
  `total_pointer` VARCHAR(512) NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin ROW_FORMAT=DYNAMIC;

CREATE TABLE IF NOT EXISTS `sc_config_revision` (
  `id` INT NOT NULL PRIMARY KEY,
  `schema_version` INT NOT NULL DEFAULT 1,
  `revision` BIGINT NOT NULL DEFAULT 0
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin;

CREATE TABLE IF NOT EXISTS `sc_auth_credential` (
  `auth_service_id` BIGINT NOT NULL PRIMARY KEY,
  `auth_revision` BIGINT NOT NULL,
  `generation` BIGINT NOT NULL DEFAULT 0,
  `token_ciphertext` LONGTEXT NULL,
  `expires_at_ms` BIGINT NULL,
  `refresh_at_ms` BIGINT NULL,
  `lease_owner` VARCHAR(64) CHARACTER SET ascii COLLATE ascii_bin NULL,
  `lease_until_ms` BIGINT NULL,
  `retry_after_ms` BIGINT NULL,
  `updated_at_ms` BIGINT NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin ROW_FORMAT=DYNAMIC;
```

### 2.3 Idempotent Seed Plan (`0001_seed.sql` / programmatic seed)

1. Singleton control rows: `sys_rbac_revision (1, 0)`, `sys_dict_type_tree_lock (1)`, `sys_region_revision (1, 1)`, `sc_config_revision (1, 1, 0)`.
2. Built-in Super Admin: `sys_user` (`id=1`, `user_name='admin'`, Argon2id hash of configurable `ADMIN_INIT_PASSWORD` defaulting to `admin123` in dev, `is_admin=1`, `status=1`).
3. Core Roles (`sys_role`): `1=ROLE_SUPER_ADMIN`, `2=ROLE_DEPT_ADMIN`, `3=ROLE_OPERATOR`; `sys_user_role (1, 1, 1)`.
4. Full `sys_menu` tree + button permission points (Home `100`, System dir `500` → User `510`, Role `520`, Menu `530`, Dict `550`, Region `570`, File `580`, Log Center `590` [Login `591`, Operation `592`, Action `593`], Job Scheduler `600`, Service Center `700` [Services `710`, Endpoints `720`, Structures `730`, Proxy Debug `740`]) and `sys_role_menu` grant to `role_id=1`.
5. Starter Dictionaries (`sys_dict_type` + `sys_dict_item`): `sys_user_status` (`1=Normal`, `0=Disabled`), `sys_gender` (`0=Unknown`, `1=Male`, `2=Female`), `sys_job_status` (`1=Enabled`, `0=Paused`).
6. Default storage instance (`sys_storage_instance`): `storage_id='local-default'`, `provider='LOCAL'`, `is_default=1`, `config_json='{"rootDir":"./data/uploads","maxBytes":52428800}'`.
7. Default scheduled jobs (`sys_job`): `audit_log_archive` (`0 2 * * *`), `session_cleanup` (`*/15 * * * *`), `region_import_gc` (`0 3 * * *`).

---

## 3. REST API Contract & Eden TypeScript Namespace Design

### 3.1 Wire Protocol & Guard Rules

- **Base Prefix**: `/api/v1` (mounted in `apps/admin-server/app.mbt`; Actuator `/healthz`, `/readyz`, `/metrics` and OpenAPI `/openapi.json`, `/docs` sit at root).
- **Serialization**: Every MoonBit DTO struct uses `snake_case` fields with `#ciallo.schema` + `#ciallo.serde(rename_all="camelCase")` (strictly no `#derive(ToJson, FromJson)`). `Int64` fields serialize as JSON strings (`Int64String`); `#ciallo.sensitive` fields are stripped from responses.
- **Error Envelope**: Native RFC 9457 `ProblemDetails` (`type`, `title`, `status`, `detail`, `code`, `trace_id`, `errors?`).
  - `401` (`UNAUTHORIZED`): missing/invalid/expired session token.
  - `403` (`FORBIDDEN`): missing permission code.
  - `403` (`SAFE_AUTH_REQUIRED`): high-risk operation requires secondary password confirmation via `POST /api/v1/auth/open-safe`; triggers `createAdminApiClient` `shouldRetry` single-replay flow.
  - `409` (`CONFLICT` / `VERSION_CONFLICT` / `REFERENCE_EXISTS`): duplicate code, stale optimistic `version`/`revision`, or non-empty children/references on delete.
  - `422` (`PROXY_CONTEXT_MISSING` / `PROXY_CONTEXT_INVALID`): outbound proxy caller context validation failure.
  - `503` (`SERVICE_UNAVAILABLE`): `concurrency_limit_guard` overload or disabled proxy dependency.
- **Guard Pipeline Order**:
  1. `mount_cors` (`allow_localhost_any_port=true` in dev, `reject_disallowed_preflight=true`, expose `X-Trace-Id`, `Content-Disposition`, `Content-Range`, `Accept-Ranges`, `ETag`, `X-Proxy-*`)
  2. `concurrency_limit_guard` (exempt `/healthz`, `/readyz`, `OPTIONS`)
  3. `TokenSessionBundle` (extracts `Authorization: Bearer <token>` or fallback `satoken` header; attaches `TokenSessionRecord` + live permission loader backed by `sys_rbac_revision`)
  4. Route-level `require_permission("...")` / `require_safe_once(scope~)` / `repeat_submit_guard`
  5. Best-effort async `OpLogRecorder` on mutating endpoints (captures masked JSON params, `trace_id`, `operation_id`, `duration_ms`, actor snapshot).
- **Dual-Mode Session / Repeat-Submit / Distributed Lock Store (`@common.open_runtime_stores`)**:
  - **Redis Mode** (when `REDIS_URL` is configured, e.g. `redis://127.0.0.1:6379`, **Redis 3.0+ RESP2** compatible with zero Redis 6+ commands): mounts `@redis_plugin.RedisKvStore` (backing `TokenSessionManager` & `repeat_submit_guard`) and `@redis_client.RedisLock` (`SET NX PX` + Lua `EVALSHA`/`EVAL` atomic release & `extend_ttl`).
  - **Standalone In-Memory Mode** (when `REDIS_URL` is unset/empty): mounts `@runtime.MemoryKv` (backing `TokenSessionManager` & `repeat_submit_guard`) and `DistributedLock` backed by SQL `sys_job_lease` (when `db_driver` is passed) or in-process `MemoryKv` lock fallback (zero external Redis dependency required for single-node or local dev).

### 3.2 OpenAPI Tags & Endpoint Matrix (`client.<tag>.<op>`)

> **Eden Naming Rule**: `ciallo-gen eden --target ts --with-runtime` converts tag `kebab-case` to `camelCase` namespace (`system-user` → `client.systemUser`) and strips matching `operation_id` prefix (`system_user_page` → `.page`). All `operation_id`s below strictly follow `<tag_snake>_<method>` so generated namespaces are clean and collision-free.

#### Tag `system-info` (`client.systemInfo.*`)
| Method & Path | `operation_id` | Auth / Perm | Request | Response |
| :--- | :--- | :--- | :--- | :--- |
| `GET /api/v1/system/info` | `system_info_get` | Public | — | `SystemInfoResp` |

#### Tag `auth` (`client.auth.*`)
| Method & Path | `operation_id` | Auth / Perm | Request | Response |
| :--- | :--- | :--- | :--- | :--- |
| `POST /api/v1/auth/login` | `auth_login` | Public | `LoginReq` (`user_name`, `password`) | `LoginResp` (`token`, `token_type`, `expires_at`, `user_info`) |
| `POST /api/v1/auth/logout` | `auth_logout` | Login | — | `204` |
| `POST /api/v1/auth/open-safe` | `auth_open_safe` | Login | `OpenSafeReq` (`password`, `scope?`) | `204` |
| `GET /api/v1/auth/current-user` | `auth_current_user` | Login | — | `CurrentUserResp` (`user_info`, `roles`, `permissions`, `is_super_admin`, `revision`, `nav_menus`) |
| `GET /api/v1/auth/nav-menus` | `auth_nav_menus` | Login | — | `Array[NavMenuItem]` |

#### Tag `system-user` (`client.systemUser.*`)
| Method & Path | `operation_id` | Auth / Perm / Safe | Request | Response |
| :--- | :--- | :--- | :--- | :--- |
| `GET /api/v1/system/users` | `system_user_page` | `system:user:query` | Query `UserPageQuery` (`page_num`, `page_size`, `keyword`, `status`, `dept_id`) | `PageResult[UserItem]` |
| `GET /api/v1/system/users/:id` | `system_user_get` | `system:user:query` | Path `id` | `UserDetailResp` (includes `role_ids`) |
| `POST /api/v1/system/users` | `system_user_create` | `system:user:create` | `CreateUserReq` | `201` `UserItem` |
| `PUT /api/v1/system/users/:id` | `system_user_update` | `system:user:update` (+ `changeStatus`/`assignRole` if modified) | `UpdateUserReq` | `UserItem` |
| `DELETE /api/v1/system/users/:id` | `system_user_delete` | `system:user:delete` + **SafeAuth** | Path `id` (blocks super-admin & self) | `204` |
| `PUT /api/v1/system/users/:id/status` | `system_user_change_status` | `system:user:changeStatus` + **SafeAuth** | `ChangeStatusReq` (`status`) (revokes sessions on disable) | `204` |
| `PUT /api/v1/system/users/:id/reset-password` | `system_user_reset_password` | `system:user:resetPwd` + **SafeAuth** | `ResetPasswordReq` (`new_password`) (revokes sessions) | `204` |
| `PUT /api/v1/system/users/:id/roles` | `system_user_assign_roles` | `system:user:assignRole` | `AssignRolesReq` (`role_ids`) | `204` |

#### Tag `system-role` (`client.systemRole.*`)
| Method & Path | `operation_id` | Auth / Perm | Request | Response |
| :--- | :--- | :--- | :--- | :--- |
| `GET /api/v1/system/roles/tree` | `system_role_tree` | `system:role:query` | Query `RoleFilterQuery` (`keyword`, `status`) | `Array[RoleTreeItem]` (includes `parent_id`, `user_count`, `children`) |
| `GET /api/v1/system/roles` | `system_role_page` | `system:role:query` | Query `RolePageQuery` | `PageResult[RoleItem]` |
| `GET /api/v1/system/roles/list` | `system_role_list` | `system:role:query` | — | `Array[RoleItem]` |
| `GET /api/v1/system/roles/:id` | `system_role_get` | `system:role:query` | Path `id` | `RoleItem` |
| `POST /api/v1/system/roles` | `system_role_create` | `system:role:create` | `CreateRoleReq` | `201` `RoleItem` |
| `PUT /api/v1/system/roles/:id` | `system_role_update` | `system:role:update` | `UpdateRoleReq` (cycle check on `parent_id`) | `RoleItem` |
| `DELETE /api/v1/system/roles/:id` | `system_role_delete` | `system:role:delete` | Path `id` (rejects if child roles exist) | `204` |
| `GET /api/v1/system/roles/:id/menu-ids` | `system_role_menu_ids` | `system:role:assignMenus` | Path `id` | `Array[Int64]` |
| `PUT /api/v1/system/roles/:id/menus` | `system_role_assign_menus` | `system:role:assignMenus` | `AssignMenusReq` (`menu_ids`) | `204` |
| `POST /api/v1/system/roles/:id/users` | `system_role_add_users` | `system:role:assignUsers` | `BatchUserIdsReq` (`user_ids`) | `204` |
| `DELETE /api/v1/system/roles/:id/users/:user_id` | `system_role_remove_user` | `system:role:assignUsers` | Path `id`, `user_id` | `204` |

#### Tag `system-menu` (`client.systemMenu.*`) & `system-authz` (`client.systemAuthz.*`)
| Method & Path | `operation_id` | Auth / Perm | Request | Response |
| :--- | :--- | :--- | :--- | :--- |
| `GET /api/v1/system/menus/tree` | `system_menu_tree` | `system:menu:query` | Query `MenuFilterQuery` (`keyword`, `status`) | `Array[MenuTreeItem]` |
| `GET /api/v1/system/menus/select-tree` | `system_menu_select_tree` | `system:menu:query` | — | `Array[MenuSelectNode]` |
| `GET /api/v1/system/menus/:id` | `system_menu_get` | `system:menu:query` | Path `id` | `MenuItem` |
| `POST /api/v1/system/menus` | `system_menu_create` | `system:menu:create` | `CreateMenuReq` | `201` `MenuItem` |
| `PUT /api/v1/system/menus/:id` | `system_menu_update` | `system:menu:update` | `UpdateMenuReq` | `MenuItem` |
| `DELETE /api/v1/system/menus/:id` | `system_menu_delete` | `system:menu:delete` | Path `id` (rejects if child nodes exist) | `204` |
| `GET /api/v1/system/authorization/menus` | `system_authz_menus` | `system:role:assignMenus` | — | `Array[MenuTreeItem]` |
| `GET /api/v1/system/authorization/roles` | `system_authz_roles` | `system:user:assignRole` | — | `Array[RoleItem]` |
| `GET /api/v1/system/authorization/users` | `system_authz_users` | `system:role:assignUsers` | Query `AuthzUserPageQuery` (`page_num`, `page_size`, `keyword`, `role_id`) | `PageResult[UserItem]` |

#### Tag `system-dict-type` (`client.systemDictType.*`), `system-dict-item` (`client.systemDictItem.*`) & `lookup` (`client.lookup.*`)
| Method & Path | `operation_id` | Auth / Perm | Request | Response |
| :--- | :--- | :--- | :--- | :--- |
| `GET /api/v1/system/dict-types/list` | `system_dict_type_list` | `system:dict-type:query` | — | `Array[DictTypeItem]` |
| `GET /api/v1/system/dict-types` | `system_dict_type_page` | `system:dict-type:query` | Query `DictTypePageQuery` | `PageResult[DictTypeItem]` |
| `GET /api/v1/system/dict-types/:id` | `system_dict_type_get` | `system:dict-type:query` | Path `id` | `DictTypeItem` |
| `POST /api/v1/system/dict-types` | `system_dict_type_create` | `system:dict-type:create` | `CreateDictTypeReq` | `201` `DictTypeItem` |
| `PUT /api/v1/system/dict-types/:id` | `system_dict_type_update` | `system:dict-type:update` | `UpdateDictTypeReq` (optimistic `version`) | `DictTypeItem` |
| `PUT /api/v1/system/dict-types/:id/status` | `system_dict_type_change_status` | `system:dict-type:changeStatus` | `VersionedStatusReq` (`version`, `status`) | `DictTypeItem` |
| `DELETE /api/v1/system/dict-types/:id` | `system_dict_type_delete` | `system:dict-type:delete` | Query `version` | `204` |
| `GET /api/v1/system/dict-types/:type_id/items/list` | `system_dict_item_list` | `system:dict-item:query` | Path `type_id` | `Array[DictItemResp]` |
| `GET /api/v1/system/dict-types/:type_id/items` | `system_dict_item_page` | `system:dict-item:query` | Query `DictItemPageQuery` (`parent_id`, `keyword`, `status`) | `PageResult[DictItemResp]` |
| `GET /api/v1/system/dict-types/:type_id/items/:id` | `system_dict_item_get` | `system:dict-item:query` | Path `type_id`, `id` | `DictItemResp` |
| `POST /api/v1/system/dict-types/:type_id/items` | `system_dict_item_create` | `system:dict-item:create` | `CreateDictItemReq` | `201` `DictItemResp` |
| `PUT /api/v1/system/dict-types/:type_id/items/:id` | `system_dict_item_update` | `system:dict-item:update` | `UpdateDictItemReq` | `DictItemResp` |
| `PUT /api/v1/system/dict-types/:type_id/items/:id/status` | `system_dict_item_change_status` | `system:dict-item:changeStatus` | `VersionedStatusReq` | `DictItemResp` |
| `PUT /api/v1/system/dict-types/:type_id/items/:id/parent` | `system_dict_item_move` | `system:dict-item:move` | `MoveParentReq` (`version`, `parent_id`) | `DictItemResp` |
| `GET /api/v1/system/dict-types/:type_id/items/:id/ancestors` | `system_dict_item_ancestors` | `system:dict-item:query` | Path `type_id`, `id` | `Array[DictItemResp]` |
| `DELETE /api/v1/system/dict-types/:type_id/items/:id` | `system_dict_item_delete` | `system:dict-item:delete` | Query `version` | `204` |
| `GET /api/v1/lookup/dictionaries/:type_id` | `lookup_dict_by_id_page` | Login | Query `LookupPageQuery` | `PageResult[DictLookupItem]` |
| `GET /api/v1/lookup/dictionaries/by-code/:code` | `lookup_dict_by_code_page` | Login | Query `LookupPageQuery` | `PageResult[DictLookupItem]` |
| `POST /api/v1/lookup/dictionaries/:type_id/resolve` | `lookup_dict_resolve` | Login | `BatchIdsReq` (1..100 IDs) | `Array[DictLookupItem]` |
| `GET /api/v1/lookup/regions` | `lookup_region_page` | Login | Query `LookupPageQuery` | `PageResult[RegionLookupItem]` |
| `POST /api/v1/lookup/regions/resolve` | `lookup_region_resolve` | Login | `BatchIdsReq` (1..100 IDs) | `Array[RegionLookupItem]` |

#### Tag `system-region` (`client.systemRegion.*`) & `system-region-import` (`client.systemRegionImport.*`)
| Method & Path | `operation_id` | Auth / Perm | Request | Response |
| :--- | :--- | :--- | :--- | :--- |
| `GET /api/v1/system/regions/children` | `system_region_children` | `system:region:query` | Query `RegionChildrenQuery` (`parent_id?`, `keyword?`, `status?`) | `Array[RegionItem]` (includes `has_children`, `effective`) |
| `GET /api/v1/system/regions` | `system_region_page` | `system:region:query` | Query `RegionPageQuery` (`parent_id`, `ancestor_id`, `keyword`, `status`) | `PageResult[RegionItem]` |
| `GET /api/v1/system/regions/:id` | `system_region_get` | `system:region:query` | Path `id` | `RegionItem` |
| `POST /api/v1/system/regions` | `system_region_create` | `system:region:create` | `CreateRegionReq` | `201` `RegionItem` |
| `PUT /api/v1/system/regions/:id` | `system_region_update` | `system:region:update` | `UpdateRegionReq` | `RegionItem` |
| `PUT /api/v1/system/regions/:id/status` | `system_region_change_status` | `system:region:changeStatus` | `VersionedStatusReq` | `RegionItem` |
| `PUT /api/v1/system/regions/:id/parent` | `system_region_move` | `system:region:move` | `MoveParentReq` (recomputes `sys_region_closure`) | `RegionItem` |
| `GET /api/v1/system/regions/:id/ancestors` | `system_region_ancestors` | `system:region:query` | Path `id` | `Array[RegionItem]` |
| `DELETE /api/v1/system/regions/:id` | `system_region_delete` | `system:region:delete` | Query `version` | `204` |
| `POST /api/v1/system/regions/imports` | `system_region_import_upload` | `system:region:import` | `multipart/form-data` (`file`) | `201` `RegionImportJobView` |
| `GET /api/v1/system/regions/imports/:id` | `system_region_import_get` | `system:region:import` | Path `id` (owner or super-admin) | `RegionImportJobView` |
| `GET /api/v1/system/regions/imports/:id/diff` | `system_region_import_diff_page` | `system:region:import` | Query `PageQuery` | `PageResult[RegionImportDiffRow]` |
| `GET /api/v1/system/regions/imports/:id/errors` | `system_region_import_errors_page` | `system:region:import` | Query `PageQuery` | `PageResult[RegionImportErrorRow]` |
| `POST /api/v1/system/regions/imports/:id/confirm` | `system_region_import_confirm` | `system:region:import` (+ diff perms) | `ConfirmRegionImportReq` (`preview_version`) | `RegionImportJobView` |
| `POST /api/v1/system/regions/imports/:id/revalidate` | `system_region_import_revalidate` | `system:region:import` | — | `RegionImportJobView` |
| `POST /api/v1/system/regions/imports/:id/retry` | `system_region_import_retry` | `system:region:import` | — | `RegionImportJobView` |
| `POST /api/v1/system/regions/imports/:id/cancel` | `system_region_import_cancel` | `system:region:import` | — | `RegionImportJobView` |
| `GET /api/v1/system/regions/imports/template.csv` | `system_region_import_template_csv` | `system:region:import` | — | Binary CSV download |

#### Tag `system-file` (`client.systemFile.*`)
| Method & Path | `operation_id` | Auth / Perm | Request | Response |
| :--- | :--- | :--- | :--- | :--- |
| `POST /api/v1/system/files/upload` | `system_file_upload` | Login (`system:file:upload` optional) | `multipart/form-data` (`file`, optional `storageId`) | `201` `FileInfoResp` |
| `GET /api/v1/system/files` | `system_file_page` | `system:file:query` | Query `FilePageQuery` (`page_num`, `page_size`, `keyword`, `storage_id`) | `PageResult[FileInfoResp]` |
| `GET /api/v1/system/files/:id` | `system_file_get` | Login | Path `id` | `FileInfoResp` |
| `POST /api/v1/system/files/batch` | `system_file_batch` | Login | `BatchIdsReq` | `Array[FileInfoResp]` |
| `DELETE /api/v1/system/files/:id` | `system_file_delete` | `system:file:delete` | Path `id` | `204` |
| `GET /api/v1/system/files/:id/preview` | `system_file_preview` | Login | Header `Range` / `If-None-Match` | Binary (`200`/`206`/`304`/`416`, `inline` for safe MIME + `nosniff`) |
| `GET /api/v1/system/files/:id/download` | `system_file_download` | Login | Header `Range` | Binary (`attachment`) |
| `GET /api/v1/system/files/storages` | `system_file_list_storages` | `system:file:storage:query` | — | `Array[StorageInstanceResp]` (never returns secret values) |
| `POST /api/v1/system/files/storages` | `system_file_upsert_storage` | `system:file:storage:manage` + **SafeAuth** | `UpsertStorageReq` | `StorageInstanceResp` |
| `PUT /api/v1/system/files/storages/:storage_id/default` | `system_file_set_default_storage` | `system:file:storage:manage` | Path `storage_id` | `204` |

#### Tag `system-log` (`client.systemLog.*`)
| Method & Path | `operation_id` | Auth / Perm | Request | Response |
| :--- | :--- | :--- | :--- | :--- |
| `GET /api/v1/system/logs/operations` | `system_log_op_page` | `system:operateLog:query` | Query `OpLogPageQuery` (`operator_name`, `module`, `op_type`, `status`, `trace_id`, `start_at`, `end_at`) | `PageResult[OpLogSummary]` (omits `request_params`) |
| `GET /api/v1/system/logs/operations/:id` | `system_log_op_get` | `system:operateLog:query` | Path `id` | `OpLogDetail` (includes masked `request_params`) |
| `GET /api/v1/system/logs/logins` | `system_log_login_page` | `system:loginLog:query` | Query `LoginLogPageQuery` | `PageResult[LoginLogItem]` |
| `GET /api/v1/system/logs/logins/:id` | `system_log_login_get` | `system:loginLog:query` | Path `id` | `LoginLogItem` |
| `POST /api/v1/system/logs/actions/events` | `system_log_action_events` | Login | `ActionEventBatchReq` (1..50 events) | `202` `ActionEventAckResp` |
| `GET /api/v1/system/logs/actions` | `system_log_action_page` | `system:behaviorLog:query` | Query `ActionLogPageQuery` | `PageResult[ActionLogSummary]` |
| `GET /api/v1/system/logs/actions/:id` | `system_log_action_get` | `system:behaviorLog:query` | Path `id` | `ActionLogDetail` |

#### Tag `system-job` (`client.systemJob.*`)
| Method & Path | `operation_id` | Auth / Perm | Request | Response |
| :--- | :--- | :--- | :--- | :--- |
| `GET /api/v1/system/jobs` | `system_job_page` | `system:job:query` | Query `JobPageQuery` | `PageResult[SysJobItem]` |
| `GET /api/v1/system/jobs/:id` | `system_job_get` | `system:job:query` | Path `id` | `SysJobItem` |
| `POST /api/v1/system/jobs` | `system_job_create` | `system:job:create` | `CreateJobReq` (validates 5/6-field cron) | `201` `SysJobItem` |
| `PUT /api/v1/system/jobs/:id` | `system_job_update` | `system:job:update` | `UpdateJobReq` | `SysJobItem` |
| `PUT /api/v1/system/jobs/:id/status` | `system_job_change_status` | `system:job:changeStatus` | `VersionedStatusReq` | `SysJobItem` |
| `DELETE /api/v1/system/jobs/:id` | `system_job_delete` | `system:job:delete` | Query `version` | `204` |
| `POST /api/v1/system/jobs/:id/trigger` | `system_job_trigger` | `system:job:trigger` | — (forwards to `job-server` internal trigger or runs inline) | `TriggerJobResp` (`trace_id`, `accepted`) |
| `POST /api/v1/system/jobs/cron-preview` | `system_job_preview_cron` | `system:job:query` | `CronPreviewReq` (`cron_expr`, `tz_offset_mins?`, `count?`) | `CronPreviewResp` (`valid`, `next_runs_ms`) |
| `GET /api/v1/system/jobs/logs` | `system_job_log_page` | `system:job:query` | Query `JobLogPageQuery` (`job_id`, `status`, `trace_id`) | `PageResult[SysJobLogItem]` |
| `GET /api/v1/system/jobs/logs/:id` | `system_job_log_get` | `system:job:query` | Path `id` | `SysJobLogItem` |

#### Tag `service-center` (`client.serviceCenter.*`) + Runtime Proxy Gateway
| Method & Path | `operation_id` | Auth / Perm | Request | Response |
| :--- | :--- | :--- | :--- | :--- |
| `GET /api/v1/service-center/services` | `service_center_service_page` | `service-center:service:query` | Query `ProxyServicePageQuery` | `PageResult[ProxyServiceItem]` (`secret_slots` only, never ciphertext) |
| `GET /api/v1/service-center/services/list` | `service_center_service_list` | `service-center:service:query` | Query `status`, `service_type` | `Array[ProxyServiceOption]` |
| `GET /api/v1/service-center/services/:id` | `service_center_service_get` | `service-center:service:query` | Path `id` | `ProxyServiceDetail` |
| `POST /api/v1/service-center/services` | `service_center_service_create` | `service-center:service:create` | `CreateProxyServiceReq` (`secrets?: { set, remove }`) | `201` `ProxyServiceDetail` |
| `PUT /api/v1/service-center/services/:id` | `service_center_service_update` | `service-center:service:update` | `UpdateProxyServiceReq` (checks `revision`) | `ProxyServiceDetail` |
| `PUT /api/v1/service-center/services/:id/status` | `service_center_service_change_status` | `service-center:service:changeStatus` | `RevisionStatusReq` | `ProxyServiceDetail` |
| `DELETE /api/v1/service-center/services/:id` | `service_center_service_delete` | `service-center:service:delete` | Query `revision` (checks endpoint references) | `204` |
| `GET /api/v1/service-center/endpoints` | `service_center_endpoint_page` | `service-center:interface:query` | Query `ProxyEndpointPageQuery` | `PageResult[ProxyEndpointItem]` |
| `GET /api/v1/service-center/endpoints/list` | `service_center_endpoint_list` | `service-center:interface:query` | Query `service_id`, `status` | `Array[ProxyEndpointOption]` |
| `GET /api/v1/service-center/endpoints/:id` | `service_center_endpoint_get` | `service-center:interface:query` | Path `id` | `ProxyEndpointDetail` |
| `POST /api/v1/service-center/endpoints` | `service_center_endpoint_create` | `service-center:interface:create` | `CreateProxyEndpointReq` | `201` `ProxyEndpointDetail` |
| `PUT /api/v1/service-center/endpoints/:id` | `service_center_endpoint_update` | `service-center:interface:update` | `UpdateProxyEndpointReq` | `ProxyEndpointDetail` |
| `PUT /api/v1/service-center/endpoints/:id/status` | `service_center_endpoint_change_status` | `service-center:interface:changeStatus` | `RevisionStatusReq` | `ProxyEndpointDetail` |
| `DELETE /api/v1/service-center/endpoints/:id` | `service_center_endpoint_delete` | `service-center:interface:delete` | Query `revision` | `204` |
| `GET /api/v1/service-center/endpoints/:id/debug-context` | `service_center_endpoint_debug_context` | `service-center:interface:query` + `service-center:proxy:debug` | Path `id` | `ProxyDebugContextResp` |
| `GET /api/v1/service-center/structures` | `service_center_structure_page` | `service-center:structure:query` | Query `PageQuery` | `PageResult[ProxyStructureItem]` |
| `GET /api/v1/service-center/structures/list` | `service_center_structure_list` | `service-center:structure:query` | Query `status` | `Array[ProxyStructureOption]` |
| `GET /api/v1/service-center/structures/:id` | `service_center_structure_get` | `service-center:structure:query` | Path `id` | `ProxyStructureDetail` |
| `POST /api/v1/service-center/structures` | `service_center_structure_create` | `service-center:structure:create` | `CreateProxyStructureReq` | `201` `ProxyStructureDetail` |
| `PUT /api/v1/service-center/structures/:id` | `service_center_structure_update` | `service-center:structure:update` | `UpdateProxyStructureReq` | `ProxyStructureDetail` |
| `PUT /api/v1/service-center/structures/:id/status` | `service_center_structure_change_status` | `service-center:structure:changeStatus` | `RevisionStatusReq` | `ProxyStructureDetail` |
| `DELETE /api/v1/service-center/structures/:id` | `service_center_structure_delete` | `service-center:structure:delete` | Query `revision` | `204` |
| `ANY /api/v1/service-proxy/:service_code/by-key/:interface_code` | *(raw proxy)* | `service-center:proxy:invoke` + endpoint `invoke_permission` | Native body (`JSON`/`FORM`/`MULTIPART`/`BINARY`), `X-Proxy-Response-Mode: STANDARD\|RAW` | Standard extracted JSON or RAW upstream stream + `X-Proxy-Cache`/`X-Proxy-Upstream-Status` |
| `ANY /api/v1/service-proxy/:service_code/by-path/*route_path` | *(raw proxy)* | Same as above | Exact normalized `route_path` match (rejects `..`, `//`, `\`) | Same as above |
| `ANY /api/v1/service-center/debug/:service_code/by-key/:interface_code` | *(raw debug)* | `service-center:proxy:debug` + endpoint `invoke_permission` | Same as proxy (never allows header override of third-party auth) | Same + debug headers |
| `ANY /api/v1/service-center/debug/:service_code/by-path/*route_path` | *(raw debug)* | Same as above | Same as above | Same as above |

---

## 4. Frontend Architecture Plan

### 4.1 `packages/api-client` (`@ciallo-admin/api-client`)

- `src/generated/admin.client.ts`: Generated exclusively by `pnpm gen` (`ciallo-gen eden --target ts --with-runtime`), verified in CI by `pnpm gen:check`.
- `src/index.ts`: Exports `createAdminApiClient(opts)` wrapping `createCialloClient`:
  - Automatic `Authorization: Bearer <token>` injection (`getToken`).
  - Automatic empty-string query pruning (`filterQueryValue`).
  - Single-replay `shouldRetry` on `403` + `problem.code === "SAFE_AUTH_REQUIRED"` delegating to UI `onSafeAuthRequired`.
  - Global `onError` routing `401` to `onUnauthorized` and displaying `problem.detail` unless `request.meta?.silent === true`.
  - Helpers for binary/multipart endpoints that bypass JSON parsing (`uploadFile`, `fetchFileBlobUrl`, `invokeProxyRaw`).

### 4.2 `packages/web-common` (`@web/common`)

Shared Vue 3 + TypeScript utilities (UI-library agnostic — zero Naive UI / Vant imports):

```text
packages/web-common/src/
├── index.ts
├── hooks/
│   ├── usePermission.ts        # (exists) hasPermission, hasAnyPermission, isSuperAdmin
│   ├── useLoading.ts           # loading ref + startLoading / endLoading / withLoading
│   ├── useBoolean.ts           # toggle / setTrue / setFalse
│   ├── useSubmit.ts            # single-flight async submit guard
│   ├── useLatestRequest.ts     # race-condition cancellation via generation counter
│   ├── useDict.ts              # reactive dictionary loader backed by client.lookup.dictByCodePage
│   ├── useFilePreview.ts       # MIME classification (image/pdf/text/download) + objectURL lifecycle
│   └── useUploadQueue.ts       # bounded-concurrency file upload queue
└── utils/
    ├── format.ts               # (exists) formatProblemMessage, formatTimestamp + formatFileSize, formatDuration
    ├── storage.ts              # typed JSON localStorage/sessionStorage wrapper with prefix
    ├── tree.ts                 # listToTree, findTreeAncestors, filterTreeByKeyword, flattenTree
    ├── menuRoute.ts            # normalizeMenuLocation, getNavMenuKey, isRoutePermitted
    └── behaviorQueue.ts        # batched client action telemetry queue -> client.systemLog.actionEvents
```

### 4.3 `apps/admin-pc` (`@admin/pc` — Naive UI Desktop Console)

**Tech Stack**: Vue 3.5 + TypeScript 5.8 + Vite 6 + Naive UI 2.41 + Pinia 3 + Vue Router 4.5 + UnoCSS.

```text
apps/admin-pc/
├── uno.config.ts               # UnoCSS presetUno + presetIcons (tabler)
├── vite.config.ts              # @vitejs/plugin-vue + UnoCSS + /api proxy -> :8080
└── src/
    ├── main.ts                 # createApp + Pinia + Router + v-perm directive
    ├── App.vue                 # NConfigProvider + NMessage/Dialog/NotificationProvider + SafeAuthHost + RouterView
    ├── api/
    │   └── client.ts           # singleton createAdminApiClient wired to authStore, NMessage, SafeAuthModal
    ├── stores/
    │   ├── auth.ts             # token, userInfo, roles, permissions, isSuperAdmin, revision, navMenus, login/logout/initUserInfo
    │   ├── app.ts              # siderCollapsed, themeMode (light/dark), reloadFlag
    │   ├── dict.ts             # code -> DictLookupItem[] in-memory cache
    │   └── region.ts           # parentId -> RegionLookupItem[] lazy cache
    ├── router/
    │   ├── index.ts            # static routes (/login, /403, /404) + AdminLayout children
    │   ├── menu.ts             # NavMenuItem -> Naive UI MenuOption, breadcrumb chain, expanded/active keys
    │   └── guard.ts            # token check, initUserInfo(), route permission check against navMenus/permissions
    ├── layouts/
    │   └── AdminLayout.vue     # NLayout (collapsible Sider + Header breadcrumb/user dropdown + Content + Footer)
    ├── components/
    │   ├── SafePasswordModal.vue # Promise-based modal invoked by onSafeAuthRequired -> client.auth.openSafe
    │   ├── DataTable.vue       # NDataTable + server-side pagination (pageNum/pageSize/totalCount as string-safe Int)
    │   ├── SearchPanel.vue     # Collapsible filter bar with Search/Reset
    │   ├── PageHeader.vue      # Title, subtitle, action slot
    │   ├── AuthWrapper.vue     # Permission-gated slot wrapper
    │   ├── RegionCascader.vue  # Lazy-loading NCascader backed by client.lookup.regionPage
    │   └── FilePreviewModal.vue# Image / PDF / Text inline preview + download trigger
    └── views/
        ├── login/LoginView.vue
        ├── home/HomeView.vue                 # SystemInfo card, health status, quick module links
        ├── error/{ForbiddenView,NotFoundView}.vue
        └── system/
            ├── user/{UserListView,UserFormModal,AssignRoleModal,ResetPwdModal}.vue
            ├── role/{RoleTreeView,RoleFormModal,AssignMenuDrawer,RoleMembersModal}.vue
            ├── menu/{MenuTreeView,MenuFormModal}.vue
            ├── dict/{DictManageView,DictTypeModal,DictItemModal,DictItemMoveModal}.vue
            ├── region/{RegionTreeView,RegionFormModal,RegionMoveModal,RegionImportModal}.vue
            ├── file/{FileListView,StorageConfigModal}.vue
            ├── log-center/{OpLogView,LoginLogView,ActionLogView,LogDetailDrawer}.vue
            ├── job/{JobListView,JobFormModal,JobLogDrawer}.vue
            └── service-center/{ServiceListView,EndpointListView,StructureListView,ProxyDebugDrawer}.vue
```

**Key UX Parity with `demo-starter/apps/admin-pc`**:
- **Dynamic RBAC Menu & Breadcrumbs**: `authStore.navMenus` (from `GET /api/v1/auth/current-user`) builds Naive UI sidebar options and clickable breadcrumb dropdowns; hidden menus remain routable for authorized users.
- **Transparent `SafeAuth` Flow**: Clicking "Disable User", "Reset Password", "Delete User", or "Save Storage Credentials" hits `403 SAFE_AUTH_REQUIRED` → `createAdminApiClient.shouldRetry` opens `SafePasswordModal` → user enters password → `POST /api/v1/auth/open-safe` succeeds → original request replays automatically with zero manual retry.
- **Int64 Safety**: All IDs, versions, revisions, and `totalCount` are treated as strings; table pagination safely parses non-negative integers without doing arithmetic on Snowflake IDs.

### 4.4 `apps/admin-h5` (`@admin/h5` — Vant 4 Mobile Admin)

**Tech Stack**: Vue 3.5 + TypeScript 5.8 + Vite 6 + Vant 4.9 + Pinia 3 + Vue Router 4.5 + UnoCSS.

```text
apps/admin-h5/
├── uno.config.ts
├── vite.config.ts              # port 5174 + /api proxy -> :8080
└── src/
    ├── main.ts                 # Vant styles + Pinia + Router
    ├── App.vue                 # VanConfigProvider + RouterView
    ├── api/client.ts           # createAdminApiClient wired to Vant showFailToast & SafeAuth VanDialog
    ├── stores/auth.ts          # token, userInfo, roles, permissions, login/logout/initUserInfo
    ├── router/{index,guard}.ts # auth guard + tabbar routes
    ├── layouts/MobileLayout.vue# VanNavBar + scrollable main + VanTabbar (Home / Tools / Monitor / Profile)
    └── views/
        ├── LoginView.vue       # Mobile username/password login with VanForm
        ├── HomeView.vue        # Welcome banner, system dialect badge, quick grid (Dict/Region/Files/Monitor)
        ├── DictView.vue        # Searchable dict type list + popup viewing dict items (lookup API)
        ├── RegionView.vue      # Lazy VanCascader + search for administrative regions
        ├── FilesView.vue       # VanUploader + VanList + VanImagePreview / download
        ├── MonitorView.vue     # Backend SystemInfo, /healthz & /readyz, recent Job Logs & Login/Op Logs
        └── ProfileView.vue     # User avatar/badge, roles, clear cache, logout confirm dialog
```

---

## 5. `apps/job-server` Architecture Plan

`apps/job-server` is an independent scheduler runtime process sharing the same MySQL/SQLite database (`DB_URL`) as `admin-server`, with zero dependency on `admin-server` MoonBit packages.

### 5.1 Dual Entrypoints & Runtime Wiring

- **`cmd/native/main.mbt`**: Reads `JOB_PORT` (default `8082`), `DB_URL`, `REDIS_URL` (optional), `JOB_INTERNAL_TOKEN`, `JOB_NODE_ID` (defaults to hostname/UUIDv7). Opens DB via `@common.open_database(db_url)` and optional Redis via `@redis.RedisClient`, wires `CronRunner` + `DatabaseHandle` as `@runtime.Lifecycle` on `@ciallo.App`, starts `@ciallo_native.serve(...)`.
- **`cmd/node/main.mbt`**: Identical bootstrap via `read_process_env` + `@ciallo_js.serve(..., install_signal_handlers=true)` running cleanly on **Node.js 22+** and **Bun**.

### 5.2 Module Layout (`apps/job-server/`)

```text
apps/job-server/
├── app.mbt                     # build_job_app(), HTTP status & internal trigger routes, Lifecycle wiring
├── lock.mbt                    # JobLock trait: RedisJobLock (when REDIS_URL set) + DbLeaseJobLock (sys_job_lease fallback)
├── sync.mbt                    # DbJobSyncer: loads enabled sys_job rows at startup & reconciles changes every 15s
├── log_writer.mbt              # Persists on_job_start / on_job_finish (RUNNING -> SUCCESS/FAILURE/SKIPPED) into sys_job_log
├── handlers.mbt                # HandlerRegistry: audit_log_archive, session_cleanup, region_import_gc, proxy_health_probe, noop_heartbeat
├── job_server_test.mbt         # SQLite in-memory tests: CronRunner firing, lock contention, log persistence, graceful stop
└── cmd/{native,node}/main.mbt
```

### 5.3 Distributed Locking & Execution Flow

1. **Lock Acquisition (`on_acquire_lock`)**:
   - If `REDIS_URL` is configured: acquires `job:lock:<job_code>` via `@redis.RedisLock::try_acquire(ttl_ms=job.timeout_ms + 30_000)` with Lua owner-checked release.
   - Otherwise: acquires atomic DB lease in `sys_job_lease`:
     - Upsert/conditional update `WHERE lock_key = ? AND (lease_until_ms < ? OR lease_owner = ?)`; release checks `WHERE lock_key = ? AND lease_owner = ?`.
   - If lock is held by another replica, job execution is skipped (optionally logged as `SKIPPED` or debug-logged) so multi-replica `job-server` deployments never double-execute.
2. **Lifecycle & Graceful Shutdown**:
   - `CronRunner` implements `@runtime.Lifecycle`. On `SIGINT`/`SIGTERM`, `on_stop()` stops new triggers and drains in-flight job handlers up to `shutdown_drain_ms` (default 15s) using `ciallo`'s `protect_from_cancel` + non-shielded child timeout pattern, then closes DB/Redis pools cleanly.
3. **Admin Integration**:
   - `GET /api/v1/jobs` & `GET /api/v1/jobs/info` expose live loaded jobs & runtime metadata.
   - `POST /api/v1/internal/jobs/:code/trigger` (authenticated by `X-Job-Token: $JOB_INTERNAL_TOKEN`) invokes `CronRunner::trigger_now(code)` immediately when an admin clicks "Run Now" in `admin-pc`.

---

## 6. Parallel Implementation Slices & Strict File Ownership

To maximize concurrency across swarm workers with **zero merge/edit collisions**, work is partitioned into **9 disjoint slices** across 3 execution waves, separated by a single **Contract Sync Checkpoint**.

### 6.1 Ownership Matrix

| Slice ID | Worker Role | Exclusive Owned Paths (Disjoint) | Must NOT Edit | Unblocked By |
| :--- | :--- | :--- | :--- | :--- |
| **S1** | `common-schema-dev` | `packages/server-common/**` (domain DTOs, `migrations/mysql/`, `migrations/sqlite/`, `seeds/`, Snowflake/lease helpers, `db.mbt`), `ciallo.config.json` (schema & migration entries), `moon.work` | `apps/**`, `packages/api-client/**`, `packages/web-common/**` | Immediate (Wave 2 ready) |
| **S2** | `admin-rbac-dev` | `apps/admin-server/auth/**`, `apps/admin-server/rbac/**` | `apps/admin-server/app.mbt`, `openapi.json`, other slice dirs | S1 + `ciallo` Wave 3 (`kit-security`) |
| **S3** | `admin-dict-region-dev` | `apps/admin-server/dict/**`, `apps/admin-server/region/**` | `apps/admin-server/app.mbt`, `openapi.json`, other slice dirs | S1 (import streaming enhanced by Wave 5) |
| **S4** | `admin-file-log-dev` | `apps/admin-server/file/**`, `apps/admin-server/log/**` | `apps/admin-server/app.mbt`, `openapi.json`, other slice dirs | S1 (S3/Range enhanced by Wave 5) |
| **S5** | `admin-proxy-job-dev` | `apps/admin-server/service_center/**`, `apps/admin-server/job_admin/**` | `apps/admin-server/app.mbt`, `openapi.json`, other slice dirs | S1 + Wave 3 (`AeadKeyRing`) + Wave 4 (`CronExpr::next_n_runs_ms`) |
| **S6** | `job-server-dev` | `apps/job-server/**` | `apps/admin-server/**`, `packages/**` | S1 + Wave 4 (`CronRunner`, `RedisLock`) |
| **S7** | `web-shared-dev` | `packages/web-common/**`, `packages/api-client/src/index.ts` (and non-generated helpers) | `packages/api-client/src/generated/**`, `apps/**` | Immediate (can run in parallel with S1–S6!) |
| **Checkpoint** | `admin-integrator` (or Coordinator) | `apps/admin-server/app.mbt`, `apps/admin-server/moon.{mod,pkg}`, `apps/admin-server/admin_server_test.mbt`, `apps/admin-server/cmd/**`, `apps/admin-server/openapi.json`, `packages/api-client/src/generated/admin.client.ts` | Individual slice internals | S2, S3, S4, S5 complete → wires routes, runs `pnpm gen`, `pnpm test:server`, live MySQL 5.7.26 verification |
| **S8** | `admin-pc-dev` | `apps/admin-pc/**` | `apps/admin-h5/**`, `packages/**`, `apps/*-server/**` | Checkpoint (`admin.client.ts` generated) + S7 |
| **S9** | `admin-h5-dev` | `apps/admin-h5/**` | `apps/admin-pc/**`, `packages/**`, `apps/*-server/**` | Checkpoint (`admin.client.ts` generated) + S7 |

### 6.2 Module Wiring Pattern (Avoiding `app.mbt` Collisions)

Each backend slice (`S2`–`S5`) lives in its own sub-package or self-contained module folder under `apps/admin-server/<domain>/` and exposes a single pure mount function:

```moonbit
// e.g. apps/admin-server/rbac/routes.mbt
pub fn mount_rbac_routes(
  api : @ciallo.App,
  deps : AdminRuntimeDeps,
) -> Unit raise @ciallo.AppBuildError
```

- Each slice writes its own `*_test.mbt` using `@common.open_database(":memory:")` + `@migrate.apply_migrations(...)` so it passes `moon test` independently without touching `app.mbt`!
- During the **Checkpoint**, `admin-integrator` simply calls `mount_auth_routes`, `mount_rbac_routes`, `mount_dict_routes`, `mount_region_routes`, `mount_file_routes`, `mount_log_routes`, `mount_job_admin_routes`, `mount_service_center_routes` in `apps/admin-server/app.mbt`, runs `pnpm gen` to produce `openapi.json` + `packages/api-client/src/generated/admin.client.ts`, and unlocks `S8` (`admin-pc`) and `S9` (`admin-h5`) to build in parallel against 100% strict generated TypeScript types.

### 6.3 End-to-End Verification Gates

Before closing the milestone, run all gates against both SQLite and live MySQL 5.7.26 (`DB_URL=mysql://demo:123456@127.0.0.1:3306/demo?sslmode=disable`):

```bash
pnpm gen:check          # Zero drift across Schema, Migrations, OpenAPI, and Eden TS
pnpm lint:server        # moon fmt --check + moon check --deny-warn (native + js)
pnpm test:server        # Native MoonBit tests (common + admin-server + job-server)
pnpm test:server:js     # Node.js / Bun MoonBit tests
pnpm typecheck          # Strict vue-tsc across api-client, web-common, admin-pc, admin-h5
pnpm build:server       # Dual-target Native + JS bundles for admin-server & job-server
pnpm build:web          # Production Vite builds for admin-pc & admin-h5
```
