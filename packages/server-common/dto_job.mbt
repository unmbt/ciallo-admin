///|
/// Shared scheduled-job DTOs referenced by both dmin-server/job_admin and job-server.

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
