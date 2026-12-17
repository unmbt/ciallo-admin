///|
/// Dictionary, Lookup, Administrative Region, and Region Import DTOs.

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct DictTypeItem {
  id : Int64
  parent_id : Int64
  code : String
  name : String
  structure : String
  status : Int32
  sort_order : Int32
  remark : String?
  version : Int64
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct DictTypePageQuery {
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
pub(all) struct CreateDictTypeReq {
  parent_id : Int64?
  /// #ciallo.string(min_len=1, max_len=64)
  code : String
  /// #ciallo.string(min_len=1, max_len=128)
  name : String
  /// #ciallo.string(min_len=4, max_len=8)
  structure : String
  /// #ciallo.int(min=0, max=1)
  status : Int32?
  sort_order : Int32?
  remark : String?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct UpdateDictTypeReq {
  version : Int64
  parent_id : Int64?
  /// #ciallo.string(min_len=1, max_len=128)
  name : String
  sort_order : Int32?
  remark : String?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct DictItemResp {
  id : Int64
  type_id : Int64
  parent_id : Int64
  value : String
  name : String
  status : Int32
  sort_order : Int32
  remark : String?
  version : Int64
  effective : Bool
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct DictItemPageQuery {
  /// #ciallo.int(min=1)
  page_num : Int32?
  /// #ciallo.int(min=1, max=100)
  page_size : Int32?
  keyword : String?
  /// #ciallo.int(min=0, max=1)
  status : Int32?
  parent_id : Int64?
  ancestor_id : Int64?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct CreateDictItemReq {
  parent_id : Int64?
  /// #ciallo.string(min_len=1, max_len=128)
  value : String
  /// #ciallo.string(min_len=1, max_len=128)
  name : String
  /// #ciallo.int(min=0, max=1)
  status : Int32?
  sort_order : Int32?
  remark : String?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct UpdateDictItemReq {
  version : Int64
  /// #ciallo.string(min_len=1, max_len=128)
  name : String
  sort_order : Int32?
  remark : String?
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

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct DictLookupItem {
  id : Int64
  value : String
  name : String
  parent_id : Int64
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct RegionItem {
  id : Int64
  parent_id : Int64
  code : String
  name : String
  level : Int32
  status : Int32
  sort_order : Int32
  remark : String?
  version : Int64
  effective : Bool
  has_children : Bool
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct RegionChildrenQuery {
  parent_id : Int64?
  keyword : String?
  /// #ciallo.int(min=0, max=1)
  status : Int32?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct RegionPageQuery {
  /// #ciallo.int(min=1)
  page_num : Int32?
  /// #ciallo.int(min=1, max=100)
  page_size : Int32?
  keyword : String?
  parent_id : Int64?
  ancestor_id : Int64?
  /// #ciallo.int(min=0, max=1)
  status : Int32?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct CreateRegionReq {
  parent_id : Int64?
  /// #ciallo.string(min_len=2, max_len=12)
  code : String
  /// #ciallo.string(min_len=1, max_len=128)
  name : String
  /// #ciallo.int(min=1, max=5)
  level : Int32
  /// #ciallo.int(min=0, max=1)
  status : Int32?
  sort_order : Int32?
  remark : String?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct UpdateRegionReq {
  version : Int64
  /// #ciallo.string(min_len=1, max_len=128)
  name : String
  sort_order : Int32?
  remark : String?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct RegionLookupItem {
  id : Int64
  code : String
  name : String
  parent_id : Int64
  level : Int32
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct RegionImportJobView {
  id : Int64
  state : String
  format : String
  base_revision : Int64?
  preview_version : Int64
  retryable : Bool
  processed : Int64
  created_count : Int64
  updated_count : Int64
  skipped_count : Int64
  error_count : Int64
  failure_code : String?
  created_at : Int64
  updated_at : Int64
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct RegionImportDiffRow {
  node_id : Int64
  code : String
  name : String
  level : Int32
  parent_id : Int64
  parent_code : String?
  status : Int32
  action : String
  moved : Bool
  status_changed : Bool
  before_name : String?
  before_status : Int32?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct RegionImportErrorRow {
  row_no : Int64
  message : String
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct ConfirmRegionImportReq {
  preview_version : Int64
}
