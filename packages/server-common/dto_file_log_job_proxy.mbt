///|
/// Unified File Storage, Log Center, Scheduled Jobs, and Service Center (HTTP Proxy) DTOs.

// ============================================================================
// Files & Storage Instances
// ============================================================================

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct FileInfoResp {
  id : Int64
  storage_id : String
  original_filename : String
  size : Int64
  content_type : String
  sha256 : String
  created_at : Int64
  created_by : String?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct FilePageQuery {
  /// #ciallo.int(min=1)
  page_num : Int32?
  /// #ciallo.int(min=1, max=100)
  page_size : Int32?
  keyword : String?
  storage_id : String?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct StorageInstanceResp {
  id : Int64
  storage_id : String
  storage_name : String
  provider : String
  is_default : Bool
  status : Int32
  config_json : String
  has_secrets : Bool
  remark : String?
  updated_at : Int64
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct UpsertStorageReq {
  /// #ciallo.string(min_len=1, max_len=64)
  storage_id : String
  /// #ciallo.string(min_len=1, max_len=128)
  storage_name : String
  /// #ciallo.string(min_len=2, max_len=16)
  provider : String
  is_default : Bool?
  /// #ciallo.int(min=0, max=1)
  status : Int32?
  config_json : String
  secret_access_key : String?
  remark : String?
}

// ============================================================================
// Log Center (Operation, Login, Action)
// ============================================================================

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct OpLogSummary {
  id : Int64
  operate_at : Int64
  application_name : String
  operator_id : Int64?
  operator_name : String?
  operator_nickname : String?
  module_name : String
  title : String
  op_type : String
  target_id : String?
  request_method : String?
  request_path : String?
  client_ip : String?
  trace_id : String?
  duration_ms : Int64
  status : String
  error_code : String?
  error_summary : String?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct OpLogDetail {
  operation : OpLogSummary
  request_params : String?
  user_agent : String?
  operation_id : String?
  page_path : String?
  ui_action_code : String?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct OpLogPageQuery {
  /// #ciallo.int(min=1)
  page_num : Int32?
  /// #ciallo.int(min=1, max=100)
  page_size : Int32?
  operator_id : Int64?
  operator_name : String?
  module_name : String?
  op_type : String?
  status : String?
  target_id : String?
  trace_id : String?
  start_at : Int64?
  end_at : Int64?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct LoginLogItem {
  id : Int64
  login_at : Int64
  application_name : String
  operator_id : Int64?
  operator_name : String?
  operator_nickname : String?
  attempted_username : String?
  login_method : String
  status : String
  failure_reason : String?
  error_code : String?
  duration_ms : Int64
  client_ip : String?
  client_app : String?
  user_agent : String?
  trace_id : String?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct LoginLogPageQuery {
  /// #ciallo.int(min=1)
  page_num : Int32?
  /// #ciallo.int(min=1, max=100)
  page_size : Int32?
  operator_id : Int64?
  attempted_username : String?
  status : String?
  trace_id : String?
  start_at : Int64?
  end_at : Int64?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct ActionEventItem {
  /// #ciallo.string(min_len=1, max_len=36)
  event_id : String
  occurred_at : Int64
  /// #ciallo.string(min_len=1, max_len=32)
  event_type : String
  /// #ciallo.string(min_len=1, max_len=64)
  action_code : String
  /// #ciallo.string(min_len=1, max_len=128)
  action_name : String
  target_id : String?
  page_path : String?
  page_name : String?
  result : String
  detail_json : String?
  failure_reason : String?
  operation_id : String?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct ActionEventBatchReq {
  client_app : String?
  events : Array[ActionEventItem]
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct ActionEventAckResp {
  accepted : Int32
  deduplicated : Int32
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct ActionLogSummary {
  id : Int64
  operator_id : Int64
  operator_name : String?
  event_id : String
  occurred_at : Int64
  received_at : Int64
  event_type : String
  action_code : String
  action_name : String
  target_id : String?
  page_path : String?
  result : String
  client_app : String?
  trace_id : String?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct ActionLogDetail {
  action : ActionLogSummary
  page_name : String?
  detail_json : String?
  failure_reason : String?
  client_ip : String?
  operation_id : String?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct ActionLogPageQuery {
  /// #ciallo.int(min=1)
  page_num : Int32?
  /// #ciallo.int(min=1, max=100)
  page_size : Int32?
  operator_id : Int64?
  event_type : String?
  action_code : String?
  trace_id : String?
  start_at : Int64?
  end_at : Int64?
}

// ============================================================================
// Scheduled Jobs Console & Logs
// ============================================================================

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct SysJobItem {
  id : Int64
  job_code : String
  job_name : String
  job_group : String
  handler_key : String
  cron_expr : String
  tz_offset_mins : Int32
  payload_json : String?
  disallow_concurrent : Bool
  timeout_ms : Int32
  status : Int32
  remark : String?
  version : Int64
  created_at : Int64
  updated_at : Int64
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct JobPageQuery {
  /// #ciallo.int(min=1)
  page_num : Int32?
  /// #ciallo.int(min=1, max=100)
  page_size : Int32?
  keyword : String?
  /// #ciallo.int(min=0, max=1)
  status : Int32?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct CreateJobReq {
  /// #ciallo.string(min_len=2, max_len=64)
  job_code : String
  /// #ciallo.string(min_len=1, max_len=128)
  job_name : String
  job_group : String?
  /// #ciallo.string(min_len=1, max_len=128)
  handler_key : String
  /// #ciallo.string(min_len=5, max_len=64)
  cron_expr : String
  tz_offset_mins : Int32?
  payload_json : String?
  disallow_concurrent : Bool?
  timeout_ms : Int32?
  /// #ciallo.int(min=0, max=1)
  status : Int32?
  remark : String?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct UpdateJobReq {
  version : Int64
  /// #ciallo.string(min_len=1, max_len=128)
  job_name : String
  job_group : String?
  /// #ciallo.string(min_len=1, max_len=128)
  handler_key : String
  /// #ciallo.string(min_len=5, max_len=64)
  cron_expr : String
  tz_offset_mins : Int32?
  payload_json : String?
  disallow_concurrent : Bool?
  timeout_ms : Int32?
  remark : String?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct TriggerJobResp {
  job_code : String
  trace_id : String
  accepted : Bool
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct JobSyncResp {
  ok : Bool
  synced : Int32
  added : Int32
  updated : Int32
  removed : Int32
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct CronPreviewReq {
  /// #ciallo.string(min_len=5, max_len=64)
  cron_expr : String
  tz_offset_mins : Int32?
  /// #ciallo.int(min=1, max=20)
  count : Int32?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct CronPreviewResp {
  valid : Bool
  error_message : String?
  next_runs_ms : Array[Int64]
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct SysJobLogItem {
  id : Int64
  job_id : Int64
  job_code : String
  job_name : String
  handler_key : String
  trigger_type : String
  trace_id : String?
  node_id : String
  status : String
  started_at : Int64
  finished_at : Int64?
  duration_ms : Int64
  message : String?
  error_detail : String?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct JobLogPageQuery {
  /// #ciallo.int(min=1)
  page_num : Int32?
  /// #ciallo.int(min=1, max=100)
  page_size : Int32?
  job_id : Int64?
  job_code : String?
  status : String?
  trace_id : String?
}

// ============================================================================
// Service Center (Dynamic HTTP Proxy)
// ============================================================================

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct SecretSlotUpdate {
  name : String
  value : String
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct SecretMutationReq {
  set_slots : Array[SecretSlotUpdate]
  remove_slots : Array[String]
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct ProxyServiceItem {
  id : Int64
  revision : Int64
  status : Int32
  service_code : String
  service_name : String
  service_type : String
  base_url : String
  description : String?
  auth_service_id : Int64?
  transform_mode : String
  structure_id : Int64?
  secret_slots : Array[String]
  updated_at : Int64
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct ProxyServiceOption {
  id : Int64
  service_code : String
  service_name : String
  service_type : String
  status : Int32
  revision : Int64
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct ProxyServiceDetail {
  id : Int64
  revision : Int64
  status : Int32
  service_code : String
  service_name : String
  service_type : String
  base_url : String
  description : String?
  auth_service_id : Int64?
  transform_mode : String
  structure_id : Int64?
  transformer_key : String?
  auth_config_json : String?
  transport_json : String
  secret_slots : Array[String]
  created_at : Int64
  updated_at : Int64
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct ProxyServicePageQuery {
  /// #ciallo.int(min=1)
  page_num : Int32?
  /// #ciallo.int(min=1, max=100)
  page_size : Int32?
  keyword : String?
  /// #ciallo.int(min=0, max=1)
  status : Int32?
  service_type : String?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct CreateProxyServiceReq {
  /// #ciallo.string(min_len=2, max_len=64)
  service_code : String
  /// #ciallo.string(min_len=1, max_len=128)
  service_name : String
  /// #ciallo.string(min_len=4, max_len=16)
  service_type : String
  /// #ciallo.string(min_len=8, max_len=1024)
  base_url : String
  description : String?
  auth_service_id : Int64?
  transform_mode : String?
  structure_id : Int64?
  transformer_key : String?
  auth_config_json : String?
  transport_json : String?
  /// #ciallo.int(min=0, max=1)
  status : Int32?
  secrets : SecretMutationReq?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct UpdateProxyServiceReq {
  revision : Int64
  /// #ciallo.string(min_len=1, max_len=128)
  service_name : String
  /// #ciallo.string(min_len=8, max_len=1024)
  base_url : String
  description : String?
  auth_service_id : Int64?
  transform_mode : String?
  structure_id : Int64?
  transformer_key : String?
  auth_config_json : String?
  transport_json : String?
  secrets : SecretMutationReq?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct ProxyEndpointItem {
  id : Int64
  revision : Int64
  status : Int32
  service_id : Int64
  interface_code : String
  interface_name : String
  http_method : String
  route_path : String
  upstream_path : String
  request_body_type : String
  response_mode : String
  invoke_permission : String
  updated_at : Int64
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct ProxyEndpointOption {
  id : Int64
  interface_code : String
  interface_name : String
  status : Int32
  revision : Int64
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct ProxyEndpointDetail {
  id : Int64
  revision : Int64
  status : Int32
  service_id : Int64
  interface_code : String
  interface_name : String
  http_method : String
  route_path : String
  upstream_path : String
  description : String?
  request_body_type : String
  response_mode : String
  target_service_id : Int64?
  structure_id : Int64?
  preset_params_json : String
  preset_headers_json : String
  allowed_headers_json : String
  cache_policy_json : String
  transport_override_json : String
  allowed_applications_json : String
  access_policies_json : String
  context_bindings_json : String
  invoke_permission : String
  secret_slots : Array[String]
  created_at : Int64
  updated_at : Int64
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct ProxyEndpointPageQuery {
  /// #ciallo.int(min=1)
  page_num : Int32?
  /// #ciallo.int(min=1, max=100)
  page_size : Int32?
  keyword : String?
  /// #ciallo.int(min=0, max=1)
  status : Int32?
  service_id : Int64?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct CreateProxyEndpointReq {
  service_id : Int64
  /// #ciallo.string(min_len=2, max_len=64)
  interface_code : String
  /// #ciallo.string(min_len=1, max_len=128)
  interface_name : String
  /// #ciallo.string(min_len=3, max_len=8)
  http_method : String
  /// #ciallo.string(min_len=1, max_len=160)
  route_path : String
  /// #ciallo.string(min_len=1, max_len=1024)
  upstream_path : String
  description : String?
  request_body_type : String?
  response_mode : String?
  target_service_id : Int64?
  structure_id : Int64?
  preset_params_json : String?
  preset_headers_json : String?
  allowed_headers_json : String?
  cache_policy_json : String?
  transport_override_json : String?
  allowed_applications_json : String?
  access_policies_json : String?
  context_bindings_json : String?
  /// #ciallo.string(min_len=1, max_len=128)
  invoke_permission : String
  /// #ciallo.int(min=0, max=1)
  status : Int32?
  secrets : SecretMutationReq?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct UpdateProxyEndpointReq {
  revision : Int64
  /// #ciallo.string(min_len=1, max_len=128)
  interface_name : String
  /// #ciallo.string(min_len=3, max_len=8)
  http_method : String
  /// #ciallo.string(min_len=1, max_len=160)
  route_path : String
  /// #ciallo.string(min_len=1, max_len=1024)
  upstream_path : String
  description : String?
  request_body_type : String?
  response_mode : String?
  target_service_id : Int64?
  structure_id : Int64?
  preset_params_json : String?
  preset_headers_json : String?
  allowed_headers_json : String?
  cache_policy_json : String?
  transport_override_json : String?
  allowed_applications_json : String?
  access_policies_json : String?
  context_bindings_json : String?
  /// #ciallo.string(min_len=1, max_len=128)
  invoke_permission : String
  secrets : SecretMutationReq?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct ProxyDebugContextResp {
  service_code : String
  service_name : String
  base_url : String
  interface_code : String
  route_path : String
  upstream_path : String
  http_method : String
  request_body_type : String
  response_mode : String
  preset_params_json : String
  preset_headers_json : String
  allowed_headers_json : String
  access_policies_json : String
  context_bindings_json : String
  warnings : Array[String]
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct ProxyStructureItem {
  id : Int64
  revision : Int64
  status : Int32
  title : String
  description : String?
  result_kind : String
  updated_at : Int64
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct ProxyStructureOption {
  id : Int64
  title : String
  status : Int32
  revision : Int64
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct ProxyStructureDetail {
  id : Int64
  revision : Int64
  status : Int32
  title : String
  description : String?
  request_mapping_json : String
  result_kind : String
  status_pointer : String?
  success_values_json : String?
  message_pointer : String?
  data_pointer : String
  total_pointer : String?
  created_at : Int64
  updated_at : Int64
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct CreateProxyStructureReq {
  /// #ciallo.string(min_len=1, max_len=128)
  title : String
  description : String?
  request_mapping_json : String?
  result_kind : String?
  status_pointer : String?
  success_values_json : String?
  message_pointer : String?
  data_pointer : String?
  total_pointer : String?
  /// #ciallo.int(min=0, max=1)
  status : Int32?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct UpdateProxyStructureReq {
  revision : Int64
  /// #ciallo.string(min_len=1, max_len=128)
  title : String
  description : String?
  request_mapping_json : String?
  result_kind : String?
  status_pointer : String?
  success_values_json : String?
  message_pointer : String?
  data_pointer : String?
  total_pointer : String?
}
