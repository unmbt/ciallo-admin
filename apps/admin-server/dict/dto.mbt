///|
/// Dictionary vertical-slice DTOs (#ciallo.schema + camelCase JSON / OpenAPI / Eden TS).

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
pub(all) struct DictLookupItem {
  id : Int64
  value : String
  name : String
  parent_id : Int64
}
