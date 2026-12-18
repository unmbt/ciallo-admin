///|
/// Common command & response DTOs shared across all `ciallo-admin` domains.

///|
/// Batch ID list request (1..100 positive IDs)
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct BatchIdsReq {
  ids : Array[Int64]
}

///|
/// Simple status toggle request (`0` = disabled, `1` = enabled)
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct ChangeStatusReq {
  /// #ciallo.int(min=0, max=1)
  status : Int32
}

///|
/// Optimistic-lock status toggle request (`version` + `status`)
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct VersionedStatusReq {
  version : Int64
  /// #ciallo.int(min=0, max=1)
  status : Int32
}

///|
/// Optimistic-lock revision status toggle request (Service Center entities)
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct RevisionStatusReq {
  revision : Int64
  /// #ciallo.int(min=0, max=1)
  status : Int32
}

///|
/// Tree node reparenting request with optimistic lock version
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct MoveParentReq {
  version : Int64
  parent_id : Int64
}

///|
/// Simple ID response
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct IdResp {
  id : Int64
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct LookupPageQuery {
  /// #ciallo.int(min=1)
  page_num : Int32?
  /// #ciallo.int(min=1, max=100)
  page_size : Int32?
  keyword : String?
  parent_id : Int64?
}
