///|
/// Dual-dialect (`MySQL 5.7.26/8.0+` & `SQLite`) migration runner and idempotent seed loader.

///|
#derive(Debug, Eq)
pub(all) struct MigrateAndSeedReport {
  applied_migrations : Array[String]
  applied_seeds : Array[String]
}

///|
/// Returns the embedded migration files for the given SQL dialect.
pub fn migrations_for(
  dialect : @dialect.DialectKind,
) -> Array[@migrate.MigrationFile] {
  match dialect {
    @dialect.DialectKind::MySql => mysql_migrations()
    _ => sqlite_migrations()
  }
}

///|
fn sql_escape_literal(
  dialect : @dialect.DialectKind,
  raw : StringView,
) -> String {
  let escape_backslash = match dialect {
    @dialect.DialectKind::MySql => true
    _ => false
  }
  let sb = StringBuilder(capacity=raw.length() + 4)
  for ch in raw {
    if ch == '\'' {
      sb.write_string("''")
    } else if escape_backslash && ch == '\\' {
      sb.write_string("\\\\")
    } else {
      sb.write_char(ch)
    }
  }
  sb.to_string()
}

///|
fn insert_ignore_prefix(dialect : @dialect.DialectKind) -> String {
  match dialect {
    @dialect.DialectKind::MySql => "INSERT IGNORE INTO"
    _ => "INSERT OR IGNORE INTO"
  }
}

///|
/// Builds idempotent seed files aligned with `demo-starter`:
/// - Singleton control rows (`sys_rbac_revision`, `sys_dict_type_tree_lock`, `sys_region_revision`, `sc_config_revision`)
/// - Default super-admin (`admin`, Argon2id hash, `is_admin = 1`)
/// - Core roles (`ROLE_SUPER_ADMIN`, `ROLE_DEPT_ADMIN`, `ROLE_OPERATOR`) & admin binding
/// - Full RBAC menu & permission tree + super-admin role-menu grants
/// - Starter dictionaries (`sys_user_status`, `sys_gender`, `sys_job_status`)
/// - Default local storage instance (`local-default`) & default scheduled jobs
pub fn initial_seeds(
  dialect : @dialect.DialectKind,
  admin_password_hash~ : String,
  now_ms~ : Int64 = 0L,
) -> Array[@migrate.SeedFile] {
  let ins = insert_ignore_prefix(dialect)
  let pwd = sql_escape_literal(dialect, admin_password_hash)
  let ts = now_ms.to_string()

  let singleton_sql = "\{ins} sys_rbac_revision (id, revision) VALUES (1, 0);\n" +
    "\{ins} sys_dict_type_tree_lock (id) VALUES (1);\n" +
    "\{ins} sys_region_revision (id, revision) VALUES (1, 1);\n" +
    "\{ins} sc_config_revision (id, schema_version, revision) VALUES (1, 1, 0);\n"

  let rbac_sql = "\{ins} sys_user (id, user_name, password_hash, nick_name, avatar, phone, email, gender, status, is_admin, dept_id, remark, deleted, created_at, updated_at, created_by, updated_by) VALUES (1, 'admin', '\{pwd}', 'Super Admin', '', '13800138000', 'admin@ciallo.dev', 1, 1, 1, NULL, 'Built-in super administrator', 0, \{ts}, \{ts}, 'system-seed', 'system-seed');\n" +
    "\{ins} sys_role (id, parent_id, role_code, role_name, sort_order, status, data_scope, remark, deleted, created_at, updated_at, created_by, updated_by) VALUES (1, 0, 'ROLE_SUPER_ADMIN', 'Super Admin Role', 1, 1, 1, 'Full system access', 0, \{ts}, \{ts}, 'system-seed', 'system-seed');\n" +
    "\{ins} sys_role (id, parent_id, role_code, role_name, sort_order, status, data_scope, remark, deleted, created_at, updated_at, created_by, updated_by) VALUES (2, 0, 'ROLE_DEPT_ADMIN', 'Department Admin', 2, 1, 2, 'Department business management', 0, \{ts}, \{ts}, 'system-seed', 'system-seed');\n" +
    "\{ins} sys_role (id, parent_id, role_code, role_name, sort_order, status, data_scope, remark, deleted, created_at, updated_at, created_by, updated_by) VALUES (3, 0, 'ROLE_OPERATOR', 'Operations Role', 3, 1, 1, 'Routine operations & monitoring', 0, \{ts}, \{ts}, 'system-seed', 'system-seed');\n" +
    "\{ins} sys_user_role (id, user_id, role_id, created_at) VALUES (1, 1, 1, \{ts});\n"

  let menus : Array[
    (Int32, Int32, String, String, String, String, String, Int32, Int32),
  ] = [
    // (id, parent_id, type, name, route_path, perm_code, icon, sort_order, visible)
    (
      100, 0, "MENU", "Dashboard", "/home", "dashboard:view", "i-tabler-layout-dashboard",
      1, 1,
    ),
    (500, 0, "DIR", "System", "/system-group", "", "i-tabler-settings", 2, 1),
    // Users
    (
      510, 500, "MENU", "Users", "/system/user", "system:user:view", "i-tabler-id",
      1, 1,
    ),
    (511, 510, "BUTTON", "Query Users", "", "system:user:query", "", 1, 0),
    (512, 510, "BUTTON", "Create User", "", "system:user:create", "", 2, 0),
    (513, 510, "BUTTON", "Update User", "", "system:user:update", "", 3, 0),
    (514, 510, "BUTTON", "Delete User", "", "system:user:delete", "", 4, 0),
    (515, 510, "BUTTON", "Reset Password", "", "system:user:resetPwd", "", 5, 0),
    (
      516, 510, "BUTTON", "Change User Status", "", "system:user:changeStatus", "",
      6, 0,
    ),
    (517, 510, "BUTTON", "Assign Roles", "", "system:user:assignRole", "", 7, 0),
    // Roles
    (
      520, 500, "MENU", "Roles", "/system/role", "system:role:view", "i-tabler-users-group",
      2, 1,
    ),
    (521, 520, "BUTTON", "Query Roles", "", "system:role:query", "", 1, 0),
    (522, 520, "BUTTON", "Create Role", "", "system:role:create", "", 2, 0),
    (523, 520, "BUTTON", "Update Role", "", "system:role:update", "", 3, 0),
    (524, 520, "BUTTON", "Delete Role", "", "system:role:delete", "", 4, 0),
    (
      525, 520, "BUTTON", "Assign Role Menus", "", "system:role:assignMenus", "",
      5, 0,
    ),
    (
      526, 520, "BUTTON", "Assign Role Users", "", "system:role:assignUsers", "",
      6, 0,
    ),
    // Menus
    (
      530, 500, "MENU", "Menus", "/system/menu", "system:menu:view", "i-tabler-menu-2",
      3, 1,
    ),
    (531, 530, "BUTTON", "Query Menus", "", "system:menu:query", "", 1, 0),
    (532, 530, "BUTTON", "Create Menu", "", "system:menu:create", "", 2, 0),
    (533, 530, "BUTTON", "Update Menu", "", "system:menu:update", "", 3, 0),
    (534, 530, "BUTTON", "Delete Menu", "", "system:menu:delete", "", 4, 0),
    // Dicts
    (
      550, 500, "MENU", "Dictionaries", "/system/dict", "system:dict-type:query",
      "i-tabler-book", 4, 1,
    ),
    (
      551, 550, "BUTTON", "Query Dict Types", "", "system:dict-type:query", "", 1,
      0,
    ),
    (
      552, 550, "BUTTON", "Create Dict Type", "", "system:dict-type:create", "",
      2, 0,
    ),
    (
      553, 550, "BUTTON", "Update Dict Type", "", "system:dict-type:update", "",
      3, 0,
    ),
    (
      554, 550, "BUTTON", "Delete Dict Type", "", "system:dict-type:delete", "",
      4, 0,
    ),
    (
      555, 550, "BUTTON", "Change Dict Type Status", "", "system:dict-type:changeStatus",
      "", 5, 0,
    ),
    (
      556, 550, "BUTTON", "Query Dict Items", "", "system:dict-item:query", "", 6,
      0,
    ),
    (
      557, 550, "BUTTON", "Create Dict Item", "", "system:dict-item:create", "",
      7, 0,
    ),
    (
      558, 550, "BUTTON", "Update Dict Item", "", "system:dict-item:update", "",
      8, 0,
    ),
    (
      559, 550, "BUTTON", "Delete Dict Item", "", "system:dict-item:delete", "",
      9, 0,
    ),
    (
      560, 550, "BUTTON", "Change Dict Item Status", "", "system:dict-item:changeStatus",
      "", 10, 0,
    ),
    (
      561, 550, "BUTTON", "Move Dict Item", "", "system:dict-item:move", "", 11,
      0,
    ),
    // Regions
    (
      570, 500, "MENU", "Regions", "/system/region", "system:region:query", "i-tabler-map-pin",
      5, 1,
    ),
    (571, 570, "BUTTON", "Query Regions", "", "system:region:query", "", 1, 0),
    (572, 570, "BUTTON", "Create Region", "", "system:region:create", "", 2, 0),
    (573, 570, "BUTTON", "Update Region", "", "system:region:update", "", 3, 0),
    (574, 570, "BUTTON", "Delete Region", "", "system:region:delete", "", 4, 0),
    (
      575, 570, "BUTTON", "Change Region Status", "", "system:region:changeStatus",
      "", 5, 0,
    ),
    (576, 570, "BUTTON", "Move Region", "", "system:region:move", "", 6, 0),
    (577, 570, "BUTTON", "Import Regions", "", "system:region:import", "", 7, 0),
    // Files & Storage
    (
      580, 500, "MENU", "Files", "/system/file", "system:file:query", "i-tabler-files",
      6, 1,
    ),
    (581, 580, "BUTTON", "Query Files", "", "system:file:query", "", 1, 0),
    (582, 580, "BUTTON", "Upload File", "", "system:file:upload", "", 2, 0),
    (583, 580, "BUTTON", "Delete File", "", "system:file:delete", "", 3, 0),
    (
      584, 580, "BUTTON", "Query Storage Instances", "", "system:file:storage:query",
      "", 4, 0,
    ),
    (
      585, 580, "BUTTON", "Manage Storage Instances", "", "system:file:storage:manage",
      "", 5, 0,
    ),
    // Log Center
    (
      590, 500, "DIR", "Log Center", "/system/log-center", "", "i-tabler-history",
      7, 1,
    ),
    (
      591, 590, "MENU", "Login Logs", "/system/log-center/login", "system:loginLog:query",
      "i-tabler-login", 1, 1,
    ),
    (
      592, 590, "MENU", "Operation Logs", "/system/log-center/operation", "system:operateLog:query",
      "i-tabler-list-details", 2, 1,
    ),
    (
      593, 590, "MENU", "Action Logs", "/system/log-center/action", "system:behaviorLog:query",
      "i-tabler-click", 3, 1,
    ),
    // Scheduled Jobs
    (
      600, 500, "MENU", "Scheduled Jobs", "/system/job", "system:job:query", "i-tabler-clock-play",
      8, 1,
    ),
    (601, 600, "BUTTON", "Query Jobs", "", "system:job:query", "", 1, 0),
    (602, 600, "BUTTON", "Create Job", "", "system:job:create", "", 2, 0),
    (603, 600, "BUTTON", "Update Job", "", "system:job:update", "", 3, 0),
    (604, 600, "BUTTON", "Delete Job", "", "system:job:delete", "", 4, 0),
    (
      605, 600, "BUTTON", "Change Job Status", "", "system:job:changeStatus", "",
      5, 0,
    ),
    (606, 600, "BUTTON", "Trigger Job", "", "system:job:trigger", "", 6, 0),
    // Service Center (HTTP Proxy)
    (
      700, 0, "DIR", "Service Center", "/service-center", "", "i-tabler-api", 3,
      1,
    ),
    (
      710, 700, "MENU", "Proxy Services", "/service-center/services", "service-center:service:query",
      "i-tabler-server", 1, 1,
    ),
    (
      711, 710, "BUTTON", "Create Service", "", "service-center:service:create",
      "", 1, 0,
    ),
    (
      712, 710, "BUTTON", "Update Service", "", "service-center:service:update",
      "", 2, 0,
    ),
    (
      713, 710, "BUTTON", "Change Service Status", "", "service-center:service:changeStatus",
      "", 3, 0,
    ),
    (
      714, 710, "BUTTON", "Delete Service", "", "service-center:service:delete",
      "", 4, 0,
    ),
    (
      720, 700, "MENU", "Proxy Endpoints", "/service-center/endpoints", "service-center:interface:query",
      "i-tabler-route", 2, 1,
    ),
    (
      721, 720, "BUTTON", "Create Endpoint", "", "service-center:interface:create",
      "", 1, 0,
    ),
    (
      722, 720, "BUTTON", "Update Endpoint", "", "service-center:interface:update",
      "", 2, 0,
    ),
    (
      723, 720, "BUTTON", "Change Endpoint Status", "", "service-center:interface:changeStatus",
      "", 3, 0,
    ),
    (
      724, 720, "BUTTON", "Delete Endpoint", "", "service-center:interface:delete",
      "", 4, 0,
    ),
    (
      725, 720, "BUTTON", "Invoke Proxy", "", "service-center:proxy:invoke", "",
      5, 0,
    ),
    (
      726, 720, "BUTTON", "Debug Proxy", "", "service-center:proxy:debug", "", 6,
      0,
    ),
    (
      730, 700, "MENU", "Transform Structures", "/service-center/structures", "service-center:structure:query",
      "i-tabler-braces", 3, 1,
    ),
    (
      731, 730, "BUTTON", "Create Structure", "", "service-center:structure:create",
      "", 1, 0,
    ),
    (
      732, 730, "BUTTON", "Update Structure", "", "service-center:structure:update",
      "", 2, 0,
    ),
    (
      733, 730, "BUTTON", "Change Structure Status", "", "service-center:structure:changeStatus",
      "", 3, 0,
    ),
    (
      734, 730, "BUTTON", "Delete Structure", "", "service-center:structure:delete",
      "", 4, 0,
    ),
  ]

  let menu_sb = StringBuilder(capacity=4096)
  for m in menus {
    let (id, pid, mtype, name, path, perm, icon, sort_ord, vis) = m
    let path_sql = if path.is_empty() { "NULL" } else { "'\{path}'" }
    let perm_sql = if perm.is_empty() { "NULL" } else { "'\{perm}'" }
    let icon_sql = if icon.is_empty() { "NULL" } else { "'\{icon}'" }
    menu_sb.write_string(
      "\{ins} sys_menu (id, parent_id, menu_type, menu_name, route_path, permission_code, icon, sort_order, status, visible, keep_alive, is_external, deleted, created_at, updated_at, created_by, updated_by) VALUES (\{id}, \{pid}, '\{mtype}', '\{name}', \{path_sql}, \{perm_sql}, \{icon_sql}, \{sort_ord}, 1, \{vis}, 0, 0, 0, \{ts}, \{ts}, 'system-seed', 'system-seed');\n",
    )
    menu_sb.write_string(
      "\{ins} sys_role_menu (id, role_id, menu_id, created_at) VALUES (\{id}, 1, \{id}, \{ts});\n",
    )
  }

  let dict_sql = "\{ins} sys_dict_type (id, parent_id, code, name, structure, status, sort_order, remark, version, deleted, created_at, updated_at, created_by, updated_by) VALUES (1, 0, 'sys_user_status', 'User Status', 'FLAT', 1, 1, 'System account status', 1, 0, \{ts}, \{ts}, 'system-seed', 'system-seed');\n" +
    "\{ins} sys_dict_type (id, parent_id, code, name, structure, status, sort_order, remark, version, deleted, created_at, updated_at, created_by, updated_by) VALUES (2, 0, 'sys_gender', 'User Gender', 'FLAT', 1, 2, 'User gender enumeration', 1, 0, \{ts}, \{ts}, 'system-seed', 'system-seed');\n" +
    "\{ins} sys_dict_type (id, parent_id, code, name, structure, status, sort_order, remark, version, deleted, created_at, updated_at, created_by, updated_by) VALUES (3, 0, 'sys_job_status', 'Job Status', 'FLAT', 1, 3, 'Scheduled job status', 1, 0, \{ts}, \{ts}, 'system-seed', 'system-seed');\n" +
    "\{ins} sys_dict_item (id, type_id, parent_id, item_value, label, status, sort_order, version, deleted, created_at, updated_at, created_by, updated_by) VALUES (101, 1, 0, '1', 'Normal', 1, 1, 1, 0, \{ts}, \{ts}, 'system-seed', 'system-seed');\n" +
    "\{ins} sys_dict_item (id, type_id, parent_id, item_value, label, status, sort_order, version, deleted, created_at, updated_at, created_by, updated_by) VALUES (102, 1, 0, '0', 'Disabled', 1, 2, 1, 0, \{ts}, \{ts}, 'system-seed', 'system-seed');\n" +
    "\{ins} sys_dict_item (id, type_id, parent_id, item_value, label, status, sort_order, version, deleted, created_at, updated_at, created_by, updated_by) VALUES (201, 2, 0, '0', 'Unknown', 1, 1, 1, 0, \{ts}, \{ts}, 'system-seed', 'system-seed');\n" +
    "\{ins} sys_dict_item (id, type_id, parent_id, item_value, label, status, sort_order, version, deleted, created_at, updated_at, created_by, updated_by) VALUES (202, 2, 0, '1', 'Male', 1, 2, 1, 0, \{ts}, \{ts}, 'system-seed', 'system-seed');\n" +
    "\{ins} sys_dict_item (id, type_id, parent_id, item_value, label, status, sort_order, version, deleted, created_at, updated_at, created_by, updated_by) VALUES (203, 2, 0, '2', 'Female', 1, 3, 1, 0, \{ts}, \{ts}, 'system-seed', 'system-seed');\n" +
    "\{ins} sys_dict_item (id, type_id, parent_id, item_value, label, status, sort_order, version, deleted, created_at, updated_at, created_by, updated_by) VALUES (301, 3, 0, '1', 'Enabled', 1, 1, 1, 0, \{ts}, \{ts}, 'system-seed', 'system-seed');\n" +
    "\{ins} sys_dict_item (id, type_id, parent_id, item_value, label, status, sort_order, version, deleted, created_at, updated_at, created_by, updated_by) VALUES (302, 3, 0, '0', 'Paused', 1, 2, 1, 0, \{ts}, \{ts}, 'system-seed', 'system-seed');\n"

  let infra_sql = "\{ins} sys_storage_instance (id, storage_id, storage_name, provider, is_default, status, config_json, remark, deleted, created_at, updated_at, created_by, updated_by) VALUES (1, 'local-default', 'Local Default Storage', 'LOCAL', 1, 1, '{\"rootDir\":\"./data/uploads\",\"maxBytes\":52428800}', 'Default local filesystem storage', 0, \{ts}, \{ts}, 'system-seed', 'system-seed');\n" +
    "\{ins} sys_job (id, job_code, job_name, job_group, handler_key, cron_expr, tz_offset_mins, payload_json, disallow_concurrent, timeout_ms, status, remark, version, deleted, created_at, updated_at, created_by, updated_by) VALUES (1, 'audit_log_archive', 'Archive Audit Logs', 'SYSTEM', 'audit_log_archive', '0 2 * * *', 480, '{}', 1, 60000, 1, 'Archive historical operation/login/action logs', 1, 0, \{ts}, \{ts}, 'system-seed', 'system-seed');\n" +
    "\{ins} sys_job (id, job_code, job_name, job_group, handler_key, cron_expr, tz_offset_mins, payload_json, disallow_concurrent, timeout_ms, status, remark, version, deleted, created_at, updated_at, created_by, updated_by) VALUES (2, 'session_cleanup', 'Cleanup Expired Sessions', 'SYSTEM', 'session_cleanup', '*/15 * * * *', 480, '{}', 1, 30000, 1, 'Purge expired session tokens & leases', 1, 0, \{ts}, \{ts}, 'system-seed', 'system-seed');\n" +
    "\{ins} sys_job (id, job_code, job_name, job_group, handler_key, cron_expr, tz_offset_mins, payload_json, disallow_concurrent, timeout_ms, status, remark, version, deleted, created_at, updated_at, created_by, updated_by) VALUES (3, 'region_import_gc', 'Cleanup Region Import Staging', 'SYSTEM', 'region_import_gc', '0 3 * * *', 480, '{}', 1, 60000, 1, 'Clean completed/cancelled region import staging rows', 1, 0, \{ts}, \{ts}, 'system-seed', 'system-seed');\n"

  [
    { name: "0001_singletons", sql: singleton_sql, },
    { name: "0002_rbac_core", sql: rbac_sql, },
    { name: "0003_rbac_menus", sql: menu_sb.to_string(), },
    { name: "0004_starter_dicts", sql: dict_sql, },
    { name: "0005_storage_and_jobs", sql: infra_sql, },
  ]
}

///|
/// Applies all dialect-matched migrations and idempotent seeds to `handle`.
pub async fn migrate_and_seed(
  handle : DatabaseHandle,
  admin_init_password~ : String = "admin123",
  now_ms~ : Int64 = 0L,
) -> MigrateAndSeedReport {
  let dialect = handle.db.dialect()
  let applied_migs = @migrate.apply_migrations(
    handle.driver,
    migrations_for(dialect),
  )
  // CA-11: Evaluate Argon2id lazily only when seed `0002_rbac_core` has not yet been applied
  let needs_admin_hash = try {
    let rows = handle.driver.query_rows(
      "SELECT name FROM _ciallo_seeds WHERE name = ? LIMIT 1",
      [@orm_schema.SqlValue::Text("0002_rbac_core")],
    )
    rows.is_empty()
  } catch {
    _ => true
  }
  let admin_hash = if needs_admin_hash {
    let hasher = @security.Argon2idHasher::Argon2idHasher()
    hasher.hash_password_auto(admin_init_password)
  } else {
    ""
  }
  let applied_seeds = @migrate.run_seeds(
    handle.driver,
    initial_seeds(dialect, admin_password_hash=admin_hash, now_ms~),
  )
  let applied_migrations : Array[String] = []
  for m in applied_migs {
    applied_migrations.push(m.version)
  }
  { applied_migrations, applied_seeds, }
}
