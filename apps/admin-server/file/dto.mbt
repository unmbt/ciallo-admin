///|
/// File & storage vertical-slice DTOs (#ciallo.schema + camelCase JSON / OpenAPI / Eden TS).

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
