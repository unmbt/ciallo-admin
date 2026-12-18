///|
/// Auth vertical-slice DTOs (#ciallo.schema + camelCase JSON / OpenAPI / Eden TS).

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct LoginReq {
  /// #ciallo.string(min_len=2, max_len=64)
  user_name : String
  /// #ciallo.string(min_len=1, max_len=128)
  password : String
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct OpenSafeReq {
  /// #ciallo.string(min_len=1, max_len=128)
  password : String
  scope : String?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct UserProfileResp {
  id : Int64
  user_name : String
  nick_name : String
  avatar : String?
  phone : String?
  email : String?
  gender : Int32
  status : Int32
  is_admin : Bool
  dept_id : Int64?
  last_login_at : Int64?
  last_login_ip : String?
  remark : String?
  created_at : Int64
  updated_at : Int64
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct LoginResp {
  token : String
  token_type : String
  expires_at : Int64
  user_info : UserProfileResp
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct NavMenuItem {
  id : Int64
  parent_id : Int64
  key : String
  label : String
  icon : String?
  route_path : String?
  sort_order : Int32
  menu_type : String
  visible : Int32
  keep_alive : Int32
  is_external : Int32
  external_url : String?
  children : Array[NavMenuItem]
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct CurrentUserResp {
  user_info : UserProfileResp
  roles : Array[String]
  permissions : Array[String]
  is_super_admin : Bool
  revision : Int64
  nav_menus : Array[NavMenuItem]
}
