-- ciallo-admin V1 schema (SQLite)
-- Exact column & constraint parity with MySQL 5.7.26/8.0+ migration

-- 1. RBAC & Authentication (6 tables)
CREATE TABLE IF NOT EXISTS sys_user (
  id INTEGER NOT NULL PRIMARY KEY,
  user_name TEXT NOT NULL,
  password_hash TEXT NOT NULL,
  nick_name TEXT NOT NULL,
  avatar TEXT NULL,
  phone TEXT NULL,
  email TEXT NULL,
  gender INTEGER NOT NULL DEFAULT 0,
  status INTEGER NOT NULL DEFAULT 1,
  is_admin INTEGER NOT NULL DEFAULT 0,
  dept_id INTEGER NULL,
  last_login_at INTEGER NULL,
  last_login_ip TEXT NULL,
  remark TEXT NULL,
  deleted INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL DEFAULT 0,
  updated_at INTEGER NOT NULL DEFAULT 0,
  created_by TEXT NULL,
  updated_by TEXT NULL,
  UNIQUE (user_name, deleted)
);
CREATE INDEX IF NOT EXISTS idx_sys_user_dept ON sys_user (dept_id, deleted);
CREATE INDEX IF NOT EXISTS idx_sys_user_phone ON sys_user (phone);
CREATE INDEX IF NOT EXISTS idx_sys_user_status ON sys_user (status, deleted);

CREATE TABLE IF NOT EXISTS sys_role (
  id INTEGER NOT NULL PRIMARY KEY,
  parent_id INTEGER NOT NULL DEFAULT 0,
  role_code TEXT NOT NULL,
  role_name TEXT NOT NULL,
  sort_order INTEGER NOT NULL DEFAULT 0,
  status INTEGER NOT NULL DEFAULT 1,
  data_scope INTEGER NOT NULL DEFAULT 1,
  remark TEXT NULL,
  deleted INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL DEFAULT 0,
  updated_at INTEGER NOT NULL DEFAULT 0,
  created_by TEXT NULL,
  updated_by TEXT NULL,
  UNIQUE (role_code, deleted)
);
CREATE INDEX IF NOT EXISTS idx_sys_role_parent_deleted ON sys_role (parent_id, deleted);
CREATE INDEX IF NOT EXISTS idx_sys_role_sort ON sys_role (sort_order, id);

CREATE TABLE IF NOT EXISTS sys_user_role (
  id INTEGER NOT NULL PRIMARY KEY,
  user_id INTEGER NOT NULL,
  role_id INTEGER NOT NULL,
  created_at INTEGER NOT NULL DEFAULT 0,
  UNIQUE (user_id, role_id)
);
CREATE INDEX IF NOT EXISTS idx_sys_role_user ON sys_user_role (role_id, user_id);

CREATE TABLE IF NOT EXISTS sys_menu (
  id INTEGER NOT NULL PRIMARY KEY,
  parent_id INTEGER NOT NULL DEFAULT 0,
  menu_type TEXT NOT NULL,
  menu_name TEXT NOT NULL,
  route_path TEXT NULL,
  permission_code TEXT NULL,
  icon TEXT NULL,
  sort_order INTEGER NOT NULL DEFAULT 0,
  status INTEGER NOT NULL DEFAULT 1,
  visible INTEGER NOT NULL DEFAULT 1,
  keep_alive INTEGER NOT NULL DEFAULT 0,
  is_external INTEGER NOT NULL DEFAULT 0,
  external_url TEXT NULL,
  remark TEXT NULL,
  deleted INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL DEFAULT 0,
  updated_at INTEGER NOT NULL DEFAULT 0,
  created_by TEXT NULL,
  updated_by TEXT NULL
);
CREATE INDEX IF NOT EXISTS idx_sys_menu_parent_sort ON sys_menu (parent_id, deleted, sort_order, id);
CREATE INDEX IF NOT EXISTS idx_sys_menu_perm ON sys_menu (permission_code, deleted);

CREATE TABLE IF NOT EXISTS sys_role_menu (
  id INTEGER NOT NULL PRIMARY KEY,
  role_id INTEGER NOT NULL,
  menu_id INTEGER NOT NULL,
  created_at INTEGER NOT NULL DEFAULT 0,
  UNIQUE (role_id, menu_id)
);
CREATE INDEX IF NOT EXISTS idx_sys_menu_role ON sys_role_menu (menu_id, role_id);

CREATE TABLE IF NOT EXISTS sys_rbac_revision (
  id INTEGER NOT NULL PRIMARY KEY,
  revision INTEGER NOT NULL DEFAULT 0
);

-- 2. Dictionaries (3 tables)
CREATE TABLE IF NOT EXISTS sys_dict_type_tree_lock (
  id INTEGER NOT NULL PRIMARY KEY
);

CREATE TABLE IF NOT EXISTS sys_dict_type (
  id INTEGER NOT NULL PRIMARY KEY,
  parent_id INTEGER NOT NULL DEFAULT 0,
  code TEXT NOT NULL UNIQUE,
  name TEXT NOT NULL,
  structure TEXT NOT NULL,
  status INTEGER NOT NULL DEFAULT 0,
  sort_order INTEGER NOT NULL DEFAULT 0,
  remark TEXT NULL,
  version INTEGER NOT NULL DEFAULT 1,
  deleted INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL DEFAULT 0,
  updated_at INTEGER NOT NULL DEFAULT 0,
  created_by TEXT NULL,
  updated_by TEXT NULL
);
CREATE INDEX IF NOT EXISTS idx_sys_dict_type_page ON sys_dict_type (deleted, sort_order, id);
CREATE INDEX IF NOT EXISTS idx_sys_dict_type_parent ON sys_dict_type (parent_id, deleted, sort_order, id);

CREATE TABLE IF NOT EXISTS sys_dict_item (
  id INTEGER NOT NULL PRIMARY KEY,
  type_id INTEGER NOT NULL,
  parent_id INTEGER NOT NULL DEFAULT 0,
  item_value TEXT NOT NULL,
  label TEXT NOT NULL,
  status INTEGER NOT NULL DEFAULT 0,
  sort_order INTEGER NOT NULL DEFAULT 0,
  remark TEXT NULL,
  version INTEGER NOT NULL DEFAULT 1,
  deleted INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL DEFAULT 0,
  updated_at INTEGER NOT NULL DEFAULT 0,
  created_by TEXT NULL,
  updated_by TEXT NULL,
  UNIQUE (type_id, item_value)
);
CREATE INDEX IF NOT EXISTS idx_sys_dict_item_page ON sys_dict_item (type_id, parent_id, deleted, sort_order, id);

-- 3. Regions, Closure & Async Import Staging (9 tables)
CREATE TABLE IF NOT EXISTS sys_region (
  id INTEGER NOT NULL PRIMARY KEY,
  parent_id INTEGER NOT NULL DEFAULT 0,
  code TEXT NOT NULL UNIQUE,
  name TEXT NOT NULL,
  level INTEGER NOT NULL,
  status INTEGER NOT NULL DEFAULT 0,
  sort_order INTEGER NOT NULL DEFAULT 0,
  remark TEXT NULL,
  version INTEGER NOT NULL DEFAULT 1,
  deleted INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL DEFAULT 0,
  updated_at INTEGER NOT NULL DEFAULT 0,
  created_by TEXT NULL,
  updated_by TEXT NULL
);
CREATE INDEX IF NOT EXISTS idx_sys_region_page ON sys_region (parent_id, deleted, sort_order, id);

CREATE TABLE IF NOT EXISTS sys_region_closure (
  ancestor_id INTEGER NOT NULL,
  descendant_id INTEGER NOT NULL,
  depth INTEGER NOT NULL,
  PRIMARY KEY (ancestor_id, descendant_id)
);
CREATE INDEX IF NOT EXISTS idx_sys_region_ancestor ON sys_region_closure (descendant_id, depth, ancestor_id);

CREATE TABLE IF NOT EXISTS sys_region_revision (
  id INTEGER NOT NULL PRIMARY KEY,
  revision INTEGER NOT NULL DEFAULT 1
);

CREATE TABLE IF NOT EXISTS sys_region_import_job (
  id INTEGER NOT NULL PRIMARY KEY,
  owner_id INTEGER NOT NULL,
  confirmed_by INTEGER NULL,
  state TEXT NOT NULL,
  format TEXT NOT NULL,
  storage_id TEXT NULL,
  object_id TEXT NULL,
  sha256 TEXT NULL,
  base_revision INTEGER NULL,
  preview_version INTEGER NOT NULL DEFAULT 0,
  lease_owner TEXT NULL,
  lease_until_ms INTEGER NOT NULL DEFAULT 0,
  execution_token INTEGER NOT NULL DEFAULT 0,
  stage_id INTEGER NOT NULL DEFAULT 0,
  cancel_requested INTEGER NOT NULL DEFAULT 0,
  retryable INTEGER NOT NULL DEFAULT 0,
  processed INTEGER NOT NULL DEFAULT 0,
  created_count INTEGER NOT NULL DEFAULT 0,
  updated_count INTEGER NOT NULL DEFAULT 0,
  skipped_count INTEGER NOT NULL DEFAULT 0,
  error_count INTEGER NOT NULL DEFAULT 0,
  failure_code TEXT NULL,
  created_at INTEGER NOT NULL DEFAULT 0,
  updated_at INTEGER NOT NULL DEFAULT 0,
  cleaned INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX IF NOT EXISTS idx_region_import_queue ON sys_region_import_job (state, lease_until_ms, created_at);
CREATE INDEX IF NOT EXISTS idx_region_import_owner ON sys_region_import_job (owner_id, created_at);

CREATE TABLE IF NOT EXISTS sys_region_import_generation (
  id INTEGER NOT NULL PRIMARY KEY,
  job_id INTEGER NOT NULL,
  created_at INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX IF NOT EXISTS idx_region_gen_job ON sys_region_import_generation (job_id);

CREATE TABLE IF NOT EXISTS sys_region_import_input (
  job_id INTEGER NOT NULL,
  row_no INTEGER NOT NULL,
  node_id INTEGER NOT NULL,
  code TEXT NOT NULL,
  name TEXT NOT NULL,
  level INTEGER NOT NULL,
  parent_code TEXT NULL,
  status INTEGER NOT NULL,
  sort_order INTEGER NOT NULL,
  remark TEXT NULL,
  PRIMARY KEY (job_id, code),
  UNIQUE (job_id, row_no)
);

CREATE TABLE IF NOT EXISTS sys_region_import_row (
  job_id INTEGER NOT NULL,
  node_id INTEGER NOT NULL,
  code TEXT NOT NULL,
  name TEXT NOT NULL,
  level INTEGER NOT NULL,
  parent_id INTEGER NOT NULL,
  parent_code TEXT NULL,
  status INTEGER NOT NULL,
  sort_order INTEGER NOT NULL,
  remark TEXT NULL,
  before_name TEXT NULL,
  before_parent_id INTEGER NULL,
  before_status INTEGER NULL,
  before_sort_order INTEGER NULL,
  before_remark TEXT NULL,
  before_effective INTEGER NOT NULL DEFAULT 0,
  after_effective INTEGER NOT NULL DEFAULT 0,
  version INTEGER NOT NULL,
  action TEXT NOT NULL,
  moved INTEGER NOT NULL DEFAULT 0,
  status_changed INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (job_id, node_id),
  UNIQUE (job_id, code)
);
CREATE INDEX IF NOT EXISTS idx_region_proj_parent ON sys_region_import_row (job_id, parent_id);
CREATE INDEX IF NOT EXISTS idx_region_proj_action ON sys_region_import_row (job_id, action, node_id);

CREATE TABLE IF NOT EXISTS sys_region_import_closure (
  job_id INTEGER NOT NULL,
  ancestor_id INTEGER NOT NULL,
  descendant_id INTEGER NOT NULL,
  depth INTEGER NOT NULL,
  PRIMARY KEY (job_id, ancestor_id, descendant_id)
);
CREATE INDEX IF NOT EXISTS idx_region_import_ancestor ON sys_region_import_closure (job_id, descendant_id, depth);

CREATE TABLE IF NOT EXISTS sys_region_import_error (
  job_id INTEGER NOT NULL,
  row_no INTEGER NOT NULL,
  message TEXT NOT NULL,
  PRIMARY KEY (job_id, row_no)
);

-- 4. Unified File Storage & Storage Instances (2 tables)
CREATE TABLE IF NOT EXISTS sys_storage_instance (
  id INTEGER NOT NULL PRIMARY KEY,
  storage_id TEXT NOT NULL,
  storage_name TEXT NOT NULL,
  provider TEXT NOT NULL,
  is_default INTEGER NOT NULL DEFAULT 0,
  status INTEGER NOT NULL DEFAULT 1,
  config_json TEXT NOT NULL,
  secrets_ciphertext TEXT NULL,
  remark TEXT NULL,
  deleted INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL DEFAULT 0,
  updated_at INTEGER NOT NULL DEFAULT 0,
  created_by TEXT NULL,
  updated_by TEXT NULL,
  UNIQUE (storage_id, deleted)
);
CREATE INDEX IF NOT EXISTS idx_sys_storage_default ON sys_storage_instance (is_default, status, deleted);

CREATE TABLE IF NOT EXISTS sys_file (
  id INTEGER NOT NULL PRIMARY KEY,
  storage_id TEXT NOT NULL,
  object_id TEXT NOT NULL,
  original_filename TEXT NOT NULL,
  size INTEGER NOT NULL,
  content_type TEXT NOT NULL,
  sha256 TEXT NOT NULL,
  deleted INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL DEFAULT 0,
  updated_at INTEGER NOT NULL DEFAULT 0,
  created_by TEXT NULL,
  updated_by TEXT NULL
);
CREATE INDEX IF NOT EXISTS idx_sys_file_created ON sys_file (deleted, created_at, id);
CREATE INDEX IF NOT EXISTS idx_sys_file_storage ON sys_file (storage_id, deleted);
CREATE INDEX IF NOT EXISTS idx_sys_file_sha256 ON sys_file (sha256);

-- 5. Log Center (3 append-only tables)
CREATE TABLE IF NOT EXISTS sys_op_log (
  id INTEGER NOT NULL PRIMARY KEY,
  operate_at INTEGER NOT NULL,
  application_name TEXT NOT NULL,
  operator_id INTEGER NULL,
  operator_name TEXT NULL,
  operator_nickname TEXT NULL,
  module TEXT NOT NULL,
  title TEXT NOT NULL,
  op_type TEXT NOT NULL,
  target_id TEXT NULL,
  request_method TEXT NULL,
  request_path TEXT NULL,
  client_ip TEXT NULL,
  client_app TEXT NULL,
  user_agent TEXT NULL,
  trace_id TEXT NULL,
  operation_id TEXT NULL,
  page_path TEXT NULL,
  ui_action_code TEXT NULL,
  duration_ms INTEGER NOT NULL DEFAULT 0,
  status TEXT NOT NULL,
  request_params TEXT NULL,
  error_code TEXT NULL,
  error_summary TEXT NULL,
  capture_failed INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX IF NOT EXISTS idx_op_log_time ON sys_op_log (operate_at, id);
CREATE INDEX IF NOT EXISTS idx_op_log_operator ON sys_op_log (operator_id, operate_at);
CREATE INDEX IF NOT EXISTS idx_op_log_module ON sys_op_log (module, op_type, operate_at);
CREATE INDEX IF NOT EXISTS idx_op_log_trace ON sys_op_log (trace_id);
CREATE INDEX IF NOT EXISTS idx_op_log_status ON sys_op_log (status, operate_at);
CREATE INDEX IF NOT EXISTS idx_op_log_operation ON sys_op_log (operation_id);

CREATE TABLE IF NOT EXISTS sys_login_log (
  id INTEGER NOT NULL PRIMARY KEY,
  login_at INTEGER NOT NULL,
  application_name TEXT NOT NULL,
  operator_id INTEGER NULL,
  operator_name TEXT NULL,
  operator_nickname TEXT NULL,
  attempted_username TEXT NULL,
  login_method TEXT NOT NULL,
  status TEXT NOT NULL,
  failure_reason TEXT NULL,
  error_code TEXT NULL,
  duration_ms INTEGER NOT NULL DEFAULT 0,
  client_ip TEXT NULL,
  client_app TEXT NULL,
  user_agent TEXT NULL,
  trace_id TEXT NULL
);
CREATE INDEX IF NOT EXISTS idx_login_log_time ON sys_login_log (login_at, id);
CREATE INDEX IF NOT EXISTS idx_login_log_operator ON sys_login_log (operator_id, login_at);
CREATE INDEX IF NOT EXISTS idx_login_log_account ON sys_login_log (attempted_username, login_at);
CREATE INDEX IF NOT EXISTS idx_login_log_status ON sys_login_log (status, login_at);
CREATE INDEX IF NOT EXISTS idx_login_log_trace ON sys_login_log (trace_id);

CREATE TABLE IF NOT EXISTS sys_action_log (
  id INTEGER NOT NULL PRIMARY KEY,
  application_name TEXT NOT NULL,
  operator_id INTEGER NOT NULL,
  operator_name TEXT NULL,
  operator_nickname TEXT NULL,
  event_id TEXT NOT NULL,
  occurred_at INTEGER NOT NULL,
  received_at INTEGER NOT NULL,
  event_type TEXT NOT NULL,
  action_code TEXT NOT NULL,
  action_name TEXT NOT NULL,
  target_id TEXT NULL,
  page_path TEXT NULL,
  page_name TEXT NULL,
  result TEXT NOT NULL,
  detail_json TEXT NULL,
  failure_reason TEXT NULL,
  client_ip TEXT NULL,
  client_app TEXT NULL,
  trace_id TEXT NULL,
  operation_id TEXT NULL,
  UNIQUE (operator_id, event_id)
);
CREATE INDEX IF NOT EXISTS idx_action_log_time ON sys_action_log (received_at, id);
CREATE INDEX IF NOT EXISTS idx_action_log_operator ON sys_action_log (operator_id, received_at);
CREATE INDEX IF NOT EXISTS idx_action_log_type ON sys_action_log (event_type, received_at);
CREATE INDEX IF NOT EXISTS idx_action_log_trace ON sys_action_log (trace_id);

-- 6. Scheduled Jobs & Distributed DB Lease (3 tables)
CREATE TABLE IF NOT EXISTS sys_job (
  id INTEGER NOT NULL PRIMARY KEY,
  job_code TEXT NOT NULL UNIQUE,
  job_name TEXT NOT NULL,
  job_group TEXT NOT NULL DEFAULT 'DEFAULT',
  handler_key TEXT NOT NULL,
  cron_expr TEXT NOT NULL,
  tz_offset_mins INTEGER NOT NULL DEFAULT 480,
  payload_json TEXT NULL,
  disallow_concurrent INTEGER NOT NULL DEFAULT 1,
  timeout_ms INTEGER NOT NULL DEFAULT 60000,
  status INTEGER NOT NULL DEFAULT 1,
  remark TEXT NULL,
  version INTEGER NOT NULL DEFAULT 1,
  deleted INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL DEFAULT 0,
  updated_at INTEGER NOT NULL DEFAULT 0,
  created_by TEXT NULL,
  updated_by TEXT NULL
);
CREATE INDEX IF NOT EXISTS idx_sys_job_status ON sys_job (status, deleted, id);

CREATE TABLE IF NOT EXISTS sys_job_log (
  id INTEGER NOT NULL PRIMARY KEY,
  job_id INTEGER NOT NULL,
  job_code TEXT NOT NULL,
  job_name TEXT NOT NULL,
  handler_key TEXT NOT NULL,
  trigger_type TEXT NOT NULL,
  trace_id TEXT NULL,
  node_id TEXT NOT NULL,
  status TEXT NOT NULL,
  started_at INTEGER NOT NULL,
  finished_at INTEGER NULL,
  duration_ms INTEGER NOT NULL DEFAULT 0,
  message TEXT NULL,
  error_detail TEXT NULL
);
CREATE INDEX IF NOT EXISTS idx_sys_job_log_job ON sys_job_log (job_id, started_at, id);
CREATE INDEX IF NOT EXISTS idx_sys_job_log_time ON sys_job_log (started_at, id);
CREATE INDEX IF NOT EXISTS idx_sys_job_log_status ON sys_job_log (status, started_at);
CREATE INDEX IF NOT EXISTS idx_sys_job_log_trace ON sys_job_log (trace_id);

CREATE TABLE IF NOT EXISTS sys_job_lease (
  lock_key TEXT NOT NULL PRIMARY KEY,
  lease_owner TEXT NOT NULL,
  lease_until_ms INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);

-- 7. Service Center / Dynamic HTTP Proxy (5 tables)
CREATE TABLE IF NOT EXISTS sc_service (
  id INTEGER NOT NULL PRIMARY KEY,
  revision INTEGER NOT NULL DEFAULT 1,
  status INTEGER NOT NULL DEFAULT 0,
  deleted INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL DEFAULT 0,
  updated_at INTEGER NOT NULL DEFAULT 0,
  created_by TEXT NULL,
  updated_by TEXT NULL,
  service_code TEXT NOT NULL UNIQUE,
  service_name TEXT NOT NULL,
  service_type TEXT NOT NULL,
  base_url TEXT NOT NULL,
  description TEXT NULL,
  auth_service_id INTEGER NULL,
  transform_mode TEXT NOT NULL DEFAULT 'NONE',
  structure_id INTEGER NULL,
  transformer_key TEXT NULL,
  auth_config_json TEXT NULL,
  transport_json TEXT NOT NULL,
  secrets_ciphertext TEXT NULL
);
CREATE INDEX IF NOT EXISTS idx_sc_service_auth ON sc_service (auth_service_id, deleted);
CREATE INDEX IF NOT EXISTS idx_sc_service_structure ON sc_service (structure_id, deleted);

CREATE TABLE IF NOT EXISTS sc_endpoint (
  id INTEGER NOT NULL PRIMARY KEY,
  revision INTEGER NOT NULL DEFAULT 1,
  status INTEGER NOT NULL DEFAULT 0,
  deleted INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL DEFAULT 0,
  updated_at INTEGER NOT NULL DEFAULT 0,
  created_by TEXT NULL,
  updated_by TEXT NULL,
  service_id INTEGER NOT NULL,
  interface_code TEXT NOT NULL,
  interface_name TEXT NOT NULL,
  http_method TEXT NOT NULL,
  route_path TEXT NOT NULL,
  upstream_path TEXT NOT NULL,
  description TEXT NULL,
  request_body_type TEXT NOT NULL DEFAULT 'NONE',
  response_mode TEXT NOT NULL DEFAULT 'STANDARD',
  target_service_id INTEGER NULL,
  structure_id INTEGER NULL,
  preset_params_json TEXT NOT NULL,
  preset_headers_json TEXT NOT NULL,
  allowed_headers_json TEXT NOT NULL,
  cache_policy_json TEXT NOT NULL,
  transport_override_json TEXT NOT NULL,
  allowed_applications_json TEXT NOT NULL,
  access_policies_json TEXT NOT NULL,
  context_bindings_json TEXT NOT NULL,
  invoke_permission TEXT NOT NULL,
  secrets_ciphertext TEXT NULL,
  UNIQUE (service_id, interface_code),
  UNIQUE (service_id, http_method, route_path, deleted)
);
CREATE INDEX IF NOT EXISTS idx_sc_endpoint_target ON sc_endpoint (target_service_id, deleted);
CREATE INDEX IF NOT EXISTS idx_sc_endpoint_structure ON sc_endpoint (structure_id, deleted);

CREATE TABLE IF NOT EXISTS sc_structure (
  id INTEGER NOT NULL PRIMARY KEY,
  revision INTEGER NOT NULL DEFAULT 1,
  status INTEGER NOT NULL DEFAULT 0,
  deleted INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL DEFAULT 0,
  updated_at INTEGER NOT NULL DEFAULT 0,
  created_by TEXT NULL,
  updated_by TEXT NULL,
  title TEXT NOT NULL,
  description TEXT NULL,
  request_mapping_json TEXT NOT NULL,
  result_kind TEXT NOT NULL DEFAULT 'SINGLE',
  status_pointer TEXT NULL,
  success_values_json TEXT NULL,
  message_pointer TEXT NULL,
  data_pointer TEXT NOT NULL DEFAULT '',
  total_pointer TEXT NULL
);

CREATE TABLE IF NOT EXISTS sc_config_revision (
  id INTEGER NOT NULL PRIMARY KEY,
  schema_version INTEGER NOT NULL DEFAULT 1,
  revision INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS sc_auth_credential (
  auth_service_id INTEGER NOT NULL PRIMARY KEY,
  auth_revision INTEGER NOT NULL,
  generation INTEGER NOT NULL DEFAULT 0,
  token_ciphertext TEXT NULL,
  expires_at_ms INTEGER NULL,
  refresh_at_ms INTEGER NULL,
  lease_owner TEXT NULL,
  lease_until_ms INTEGER NULL,
  retry_after_ms INTEGER NULL,
  updated_at_ms INTEGER NOT NULL
);
