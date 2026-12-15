///|
/// Shared snake_case DTOs automatically mapped to camelCase JSON / OpenAPI / Eden TS
/// via `ciallo-gen schema` (`#ciallo.serde(rename_all="camelCase")`).

///|
/// Standard pagination query parameters (`?pageNum=1&pageSize=20&keyword=...`)
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct PageQuery {
  /// Current page number (1-based)
  /// #ciallo.int(min=1)
  page_num : Int32?
  /// Page size (1..200)
  /// #ciallo.int(min=1, max=200)
  page_size : Int32?
  /// Optional search keyword
  keyword : String?
}

///|
/// Generic paginated response envelope
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct PageResult[T] {
  page_num : Int32
  page_size : Int32
  total_count : Int64
  records : Array[T]
}

///|
/// System user view item (sensitive `password_hash` automatically stripped by Track 2 normalization)
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct UserItem {
  user_id : Int64
  user_name : String
  nick_name : String
  dept_id : Int64?
  status : Int32
  created_at : Int64
  /// #ciallo.sensitive
  password_hash : String
}

///|
/// Create system user request
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct CreateUserReq {
  /// #ciallo.string(min_len=2, max_len=64)
  user_name : String
  /// #ciallo.string(min_len=1, max_len=64)
  nick_name : String
  dept_id : Int64?
  /// #ciallo.string(min_len=6, max_len=128)
  password : String
}

///|
/// Dictionary entry item
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct DictItem {
  dict_code : String
  dict_label : String
  dict_value : String
  sort_order : Int32
}

///|
/// Backend runtime & database metadata response
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct SystemInfoResp {
  app_name : String
  runtime_target : String
  db_dialect : String
  server_time_ms : Int64
}

///|
/// Scheduled job status item exposed by `job-server`
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct JobStatusItem {
  job_code : String
  job_name : String
  cron_expr : String
  enabled : Bool
}
