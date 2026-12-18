///|
/// Job Admin vertical-slice DTOs (#ciallo.schema + camelCase JSON / OpenAPI / Eden TS).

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
