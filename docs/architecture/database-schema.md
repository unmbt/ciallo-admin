# 数据库结构说明

完整的 V1 DDL 与索引定义以 `packages/server-common/migrations/{mysql,sqlite}/0001_init.sql` 为单一数据源（共 31 张表，详细背景见 [architecture-blueprint.md](../architecture-blueprint.md)）。

## 域与核心表清单

| 业务域 | 核心表 | 备注 |
| :--- | :--- | :--- |
| 认证与 RBAC | `sys_user`、`sys_role`、`sys_menu`、`sys_user_role`、`sys_role_menu`、`sys_rbac_revision` | `sys_role` 仅展示树，无权限继承；`sys_rbac_revision` 单行版本号 |
| 字典管理 | `sys_dict_type`、`sys_dict_item`、`sys_dict_item_closure`、`sys_dict_type_tree_lock` | 永久编码唯一索引（不含 `deleted`） |
| 行政区划 | `sys_region`、`sys_region_closure`、`sys_region_revision`、`sys_region_import_*` | 闭包表 + 全局版本号 + 异步导入暂存 |
| 统一文件存储 | `sys_storage_instance`、`sys_file_object` | 存储 `instance_id` + 不透明 `object_id`，切默认实例不影响历史文件 |
| 审计日志 | `sys_op_log`、`sys_login_log`、`sys_action_log` | 追加表，无 `deleted` 列 |
| 定时任务 | `sys_job`、`sys_job_log`、`sys_job_lease` | `admin-server` 管理，`job-server` 共享读写；`sys_job_lease` 供无 Redis 分布式锁 |
| 服务中心与代理 | `sc_service`、`sc_endpoint`、`sc_structure`、`sc_config_revision` | 凭据经 `AeadKeyRing` 加密；变更原子递增 `sc_config_revision` |

## 演进与命名对照

- 相对 `demo` 参照工程：`sys_group` → `sys_role`，`sys_operate_log` → `sys_op_log`，`sys_behavior_log` → `sys_action_log`。
- 不包含 Flowable BPMN（`ACT_*` / `wf_*`）表。
