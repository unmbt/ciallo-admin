-- ciallo-admin V1 schema (MySQL 5.7.26 / 8.0+ InnoDB utf8mb4)
-- Aligned with demo-starter + ciallo-orm enterprise_hooks (BIGINT epoch-ms audit, deleted = 0 / id)

-- ============================================================================
-- 1. RBAC & Authentication (6 tables)
-- ============================================================================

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
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci ROW_FORMAT=DYNAMIC;

-- ============================================================================
-- 2. Dictionaries (3 tables)
-- ============================================================================

CREATE TABLE IF NOT EXISTS `sys_dict_type_tree_lock` (
  `id` INT NOT NULL PRIMARY KEY
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin ROW_FORMAT=DYNAMIC;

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

-- ============================================================================
-- 3. Administrative Regions, Closure & Async Import Staging (9 tables)
-- ============================================================================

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
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin ROW_FORMAT=DYNAMIC;

CREATE TABLE IF NOT EXISTS `sys_region_revision` (
  `id` INT NOT NULL PRIMARY KEY,
  `revision` BIGINT NOT NULL DEFAULT 1
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin ROW_FORMAT=DYNAMIC;

CREATE TABLE IF NOT EXISTS `sys_region_import_job` (
  `id` BIGINT NOT NULL PRIMARY KEY,
  `owner_id` BIGINT NOT NULL,
  `confirmed_by` BIGINT NULL,
  `state` VARCHAR(32) NOT NULL,
  `format` VARCHAR(8) NOT NULL,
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
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin ROW_FORMAT=DYNAMIC;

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
  `action` VARCHAR(16) NOT NULL,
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
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin ROW_FORMAT=DYNAMIC;

CREATE TABLE IF NOT EXISTS `sys_region_import_error` (
  `job_id` BIGINT NOT NULL,
  `row_no` BIGINT NOT NULL,
  `message` VARCHAR(256) NOT NULL,
  PRIMARY KEY (`job_id`, `row_no`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin ROW_FORMAT=DYNAMIC;

-- ============================================================================
-- 4. Unified File Storage & Storage Instances (2 tables)
-- ============================================================================

CREATE TABLE IF NOT EXISTS `sys_storage_instance` (
  `id` BIGINT NOT NULL PRIMARY KEY,
  `storage_id` VARCHAR(64) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  `storage_name` VARCHAR(128) NOT NULL,
  `provider` VARCHAR(16) CHARACTER SET ascii NOT NULL COMMENT 'LOCAL | S3 | MEMORY',
  `is_default` TINYINT NOT NULL DEFAULT 0,
  `status` TINYINT NOT NULL DEFAULT 1,
  `config_json` LONGTEXT NOT NULL,
  `secrets_ciphertext` LONGTEXT NULL,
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

-- ============================================================================
-- 5. Log Center — Operation, Login & Action Logs (3 append-only tables)
-- ============================================================================

CREATE TABLE IF NOT EXISTS `sys_op_log` (
  `id` BIGINT NOT NULL PRIMARY KEY,
  `operate_at` BIGINT NOT NULL,
  `application_name` VARCHAR(64) NOT NULL,
  `operator_id` BIGINT NULL,
  `operator_name` VARCHAR(64) NULL,
  `operator_nickname` VARCHAR(64) NULL,
  `module` VARCHAR(64) NOT NULL,
  `title` VARCHAR(128) NOT NULL,
  `op_type` VARCHAR(32) NOT NULL,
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
  `status` VARCHAR(16) NOT NULL,
  `request_params` MEDIUMTEXT NULL,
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
  `login_method` VARCHAR(32) NOT NULL,
  `status` VARCHAR(16) NOT NULL,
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
  `event_type` VARCHAR(32) NOT NULL,
  `action_code` VARCHAR(64) NOT NULL,
  `action_name` VARCHAR(128) NOT NULL,
  `target_id` VARCHAR(128) NULL,
  `page_path` VARCHAR(512) NULL,
  `page_name` VARCHAR(128) NULL,
  `result` VARCHAR(16) NOT NULL,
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

-- ============================================================================
-- 6. Scheduled Jobs & Distributed DB Lease (3 tables)
-- ============================================================================

CREATE TABLE IF NOT EXISTS `sys_job` (
  `id` BIGINT NOT NULL PRIMARY KEY,
  `job_code` VARCHAR(64) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  `job_name` VARCHAR(128) NOT NULL,
  `job_group` VARCHAR(64) NOT NULL DEFAULT 'DEFAULT',
  `handler_key` VARCHAR(128) CHARACTER SET ascii NOT NULL,
  `cron_expr` VARCHAR(64) CHARACTER SET ascii NOT NULL,
  `tz_offset_mins` INT NOT NULL DEFAULT 480,
  `payload_json` TEXT NULL,
  `disallow_concurrent` TINYINT NOT NULL DEFAULT 1,
  `timeout_ms` INT NOT NULL DEFAULT 60000,
  `status` TINYINT NOT NULL DEFAULT 1,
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
  `trigger_type` VARCHAR(16) CHARACTER SET ascii NOT NULL,
  `trace_id` VARCHAR(128) NULL,
  `node_id` VARCHAR(128) NOT NULL,
  `status` VARCHAR(16) CHARACTER SET ascii NOT NULL,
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
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin ROW_FORMAT=DYNAMIC;

-- ============================================================================
-- 7. Service Center / Dynamic HTTP Proxy (5 tables)
-- ============================================================================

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
  `service_type` VARCHAR(16) CHARACTER SET ascii NOT NULL,
  `base_url` VARCHAR(1024) NOT NULL,
  `description` VARCHAR(1000) NULL,
  `auth_service_id` BIGINT NULL,
  `transform_mode` VARCHAR(16) CHARACTER SET ascii NOT NULL DEFAULT 'NONE',
  `structure_id` BIGINT NULL,
  `transformer_key` VARCHAR(128) CHARACTER SET ascii NULL,
  `auth_config_json` LONGTEXT NULL,
  `transport_json` LONGTEXT NOT NULL,
  `secrets_ciphertext` LONGTEXT NULL,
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
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin ROW_FORMAT=DYNAMIC;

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
