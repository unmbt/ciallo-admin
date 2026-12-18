///|
/// Log Center vertical-slice DTOs (#ciallo.schema + camelCase JSON / OpenAPI / Eden TS).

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
