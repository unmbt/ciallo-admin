///|
/// Authentication and RBAC (User, Role Tree, Menu Tree, Authorization Candidates) DTOs.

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

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct UserPageQuery {
  /// #ciallo.int(min=1)
  page_num : Int32?
  /// #ciallo.int(min=1, max=100)
  page_size : Int32?
  keyword : String?
  /// #ciallo.int(min=0, max=1)
  status : Int32?
  dept_id : Int64?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct UserDetailResp {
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
  remark : String?
  role_ids : Array[Int64]
  created_at : Int64
  updated_at : Int64
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct UpdateUserReq {
  /// #ciallo.string(min_len=1, max_len=64)
  nick_name : String
  avatar : String?
  phone : String?
  email : String?
  /// #ciallo.int(min=0, max=2)
  gender : Int32?
  /// #ciallo.int(min=0, max=1)
  status : Int32?
  dept_id : Int64?
  remark : String?
  role_ids : Array[Int64]?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct ResetPasswordReq {
  /// #ciallo.string(min_len=6, max_len=128)
  new_password : String
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct AssignRolesReq {
  role_ids : Array[Int64]
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct RoleItem {
  id : Int64
  parent_id : Int64
  role_code : String
  role_name : String
  sort_order : Int32
  status : Int32
  data_scope : Int32
  user_count : Int64
  remark : String?
  created_at : Int64
  updated_at : Int64
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct RoleTreeItem {
  id : Int64
  parent_id : Int64
  role_code : String
  role_name : String
  sort_order : Int32
  status : Int32
  data_scope : Int32
  user_count : Int64
  remark : String?
  children : Array[RoleTreeItem]
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct RoleFilterQuery {
  keyword : String?
  /// #ciallo.int(min=0, max=1)
  status : Int32?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct RolePageQuery {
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
pub(all) struct CreateRoleReq {
  parent_id : Int64?
  /// #ciallo.string(min_len=2, max_len=64)
  role_code : String
  /// #ciallo.string(min_len=1, max_len=64)
  role_name : String
  sort_order : Int32?
  /// #ciallo.int(min=0, max=1)
  status : Int32?
  /// #ciallo.int(min=1, max=5)
  data_scope : Int32?
  remark : String?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct UpdateRoleReq {
  parent_id : Int64?
  /// #ciallo.string(min_len=1, max_len=64)
  role_name : String
  sort_order : Int32?
  /// #ciallo.int(min=0, max=1)
  status : Int32?
  /// #ciallo.int(min=1, max=5)
  data_scope : Int32?
  remark : String?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct AssignMenusReq {
  menu_ids : Array[Int64]
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct BatchUserIdsReq {
  user_ids : Array[Int64]
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct MenuItem {
  id : Int64
  parent_id : Int64
  menu_type : String
  menu_name : String
  route_path : String?
  permission_code : String?
  icon : String?
  sort_order : Int32
  status : Int32
  visible : Int32
  keep_alive : Int32
  is_external : Int32
  external_url : String?
  remark : String?
  created_at : Int64
  updated_at : Int64
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct MenuTreeItem {
  id : Int64
  parent_id : Int64
  menu_type : String
  menu_name : String
  route_path : String?
  permission_code : String?
  icon : String?
  sort_order : Int32
  status : Int32
  visible : Int32
  keep_alive : Int32
  is_external : Int32
  external_url : String?
  remark : String?
  children : Array[MenuTreeItem]
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct MenuSelectNode {
  id : Int64
  parent_id : Int64
  label : String
  menu_type : String
  children : Array[MenuSelectNode]
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct MenuFilterQuery {
  keyword : String?
  /// #ciallo.int(min=0, max=1)
  status : Int32?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct CreateMenuReq {
  parent_id : Int64?
  /// #ciallo.string(min_len=3, max_len=16)
  menu_type : String
  /// #ciallo.string(min_len=1, max_len=64)
  menu_name : String
  route_path : String?
  permission_code : String?
  icon : String?
  sort_order : Int32?
  /// #ciallo.int(min=0, max=1)
  status : Int32?
  /// #ciallo.int(min=0, max=1)
  visible : Int32?
  /// #ciallo.int(min=0, max=1)
  keep_alive : Int32?
  /// #ciallo.int(min=0, max=1)
  is_external : Int32?
  external_url : String?
  remark : String?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct UpdateMenuReq {
  parent_id : Int64?
  /// #ciallo.string(min_len=3, max_len=16)
  menu_type : String
  /// #ciallo.string(min_len=1, max_len=64)
  menu_name : String
  route_path : String?
  permission_code : String?
  icon : String?
  sort_order : Int32?
  /// #ciallo.int(min=0, max=1)
  status : Int32?
  /// #ciallo.int(min=0, max=1)
  visible : Int32?
  /// #ciallo.int(min=0, max=1)
  keep_alive : Int32?
  /// #ciallo.int(min=0, max=1)
  is_external : Int32?
  external_url : String?
  remark : String?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct AuthzUserPageQuery {
  /// #ciallo.int(min=1)
  page_num : Int32?
  /// #ciallo.int(min=1, max=100)
  page_size : Int32?
  keyword : String?
  role_id : Int64?
}
