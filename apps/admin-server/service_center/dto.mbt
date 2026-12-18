///|
/// Service Center vertical-slice DTOs (#ciallo.schema + camelCase JSON / OpenAPI / Eden TS).

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct SecretSlotUpdate {
  name : String
  value : String
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct SecretMutationReq {
  set_slots : Array[SecretSlotUpdate]
  remove_slots : Array[String]
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct ProxyServiceItem {
  id : Int64
  revision : Int64
  status : Int32
  service_code : String
  service_name : String
  service_type : String
  base_url : String
  description : String?
  auth_service_id : Int64?
  transform_mode : String
  structure_id : Int64?
  secret_slots : Array[String]
  updated_at : Int64
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct ProxyServiceOption {
  id : Int64
  service_code : String
  service_name : String
  service_type : String
  status : Int32
  revision : Int64
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct ProxyServiceDetail {
  id : Int64
  revision : Int64
  status : Int32
  service_code : String
  service_name : String
  service_type : String
  base_url : String
  description : String?
  auth_service_id : Int64?
  transform_mode : String
  structure_id : Int64?
  transformer_key : String?
  auth_config_json : String?
  transport_json : String
  secret_slots : Array[String]
  created_at : Int64
  updated_at : Int64
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct ProxyServicePageQuery {
  /// #ciallo.int(min=1)
  page_num : Int32?
  /// #ciallo.int(min=1, max=100)
  page_size : Int32?
  keyword : String?
  /// #ciallo.int(min=0, max=1)
  status : Int32?
  service_type : String?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct CreateProxyServiceReq {
  /// #ciallo.string(min_len=2, max_len=64)
  service_code : String
  /// #ciallo.string(min_len=1, max_len=128)
  service_name : String
  /// #ciallo.string(min_len=4, max_len=16)
  service_type : String
  /// #ciallo.string(min_len=8, max_len=1024)
  base_url : String
  description : String?
  auth_service_id : Int64?
  transform_mode : String?
  structure_id : Int64?
  transformer_key : String?
  auth_config_json : String?
  transport_json : String?
  /// #ciallo.int(min=0, max=1)
  status : Int32?
  secrets : SecretMutationReq?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct UpdateProxyServiceReq {
  revision : Int64
  /// #ciallo.string(min_len=1, max_len=128)
  service_name : String
  /// #ciallo.string(min_len=8, max_len=1024)
  base_url : String
  description : String?
  auth_service_id : Int64?
  transform_mode : String?
  structure_id : Int64?
  transformer_key : String?
  auth_config_json : String?
  transport_json : String?
  secrets : SecretMutationReq?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct ProxyEndpointItem {
  id : Int64
  revision : Int64
  status : Int32
  service_id : Int64
  interface_code : String
  interface_name : String
  http_method : String
  route_path : String
  upstream_path : String
  request_body_type : String
  response_mode : String
  invoke_permission : String
  updated_at : Int64
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct ProxyEndpointOption {
  id : Int64
  interface_code : String
  interface_name : String
  status : Int32
  revision : Int64
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct ProxyEndpointDetail {
  id : Int64
  revision : Int64
  status : Int32
  service_id : Int64
  interface_code : String
  interface_name : String
  http_method : String
  route_path : String
  upstream_path : String
  description : String?
  request_body_type : String
  response_mode : String
  target_service_id : Int64?
  structure_id : Int64?
  preset_params_json : String
  preset_headers_json : String
  allowed_headers_json : String
  cache_policy_json : String
  transport_override_json : String
  allowed_applications_json : String
  access_policies_json : String
  context_bindings_json : String
  invoke_permission : String
  secret_slots : Array[String]
  created_at : Int64
  updated_at : Int64
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct ProxyEndpointPageQuery {
  /// #ciallo.int(min=1)
  page_num : Int32?
  /// #ciallo.int(min=1, max=100)
  page_size : Int32?
  keyword : String?
  /// #ciallo.int(min=0, max=1)
  status : Int32?
  service_id : Int64?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct CreateProxyEndpointReq {
  service_id : Int64
  /// #ciallo.string(min_len=2, max_len=64)
  interface_code : String
  /// #ciallo.string(min_len=1, max_len=128)
  interface_name : String
  /// #ciallo.string(min_len=3, max_len=8)
  http_method : String
  /// #ciallo.string(min_len=1, max_len=160)
  route_path : String
  /// #ciallo.string(min_len=1, max_len=1024)
  upstream_path : String
  description : String?
  request_body_type : String?
  response_mode : String?
  target_service_id : Int64?
  structure_id : Int64?
  preset_params_json : String?
  preset_headers_json : String?
  allowed_headers_json : String?
  cache_policy_json : String?
  transport_override_json : String?
  allowed_applications_json : String?
  access_policies_json : String?
  context_bindings_json : String?
  /// #ciallo.string(min_len=1, max_len=128)
  invoke_permission : String
  /// #ciallo.int(min=0, max=1)
  status : Int32?
  secrets : SecretMutationReq?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct UpdateProxyEndpointReq {
  revision : Int64
  /// #ciallo.string(min_len=1, max_len=128)
  interface_name : String
  /// #ciallo.string(min_len=3, max_len=8)
  http_method : String
  /// #ciallo.string(min_len=1, max_len=160)
  route_path : String
  /// #ciallo.string(min_len=1, max_len=1024)
  upstream_path : String
  description : String?
  request_body_type : String?
  response_mode : String?
  target_service_id : Int64?
  structure_id : Int64?
  preset_params_json : String?
  preset_headers_json : String?
  allowed_headers_json : String?
  cache_policy_json : String?
  transport_override_json : String?
  allowed_applications_json : String?
  access_policies_json : String?
  context_bindings_json : String?
  /// #ciallo.string(min_len=1, max_len=128)
  invoke_permission : String
  secrets : SecretMutationReq?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct ProxyDebugContextResp {
  service_code : String
  service_name : String
  base_url : String
  interface_code : String
  route_path : String
  upstream_path : String
  http_method : String
  request_body_type : String
  response_mode : String
  preset_params_json : String
  preset_headers_json : String
  allowed_headers_json : String
  access_policies_json : String
  context_bindings_json : String
  warnings : Array[String]
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct ProxyStructureItem {
  id : Int64
  revision : Int64
  status : Int32
  title : String
  description : String?
  result_kind : String
  updated_at : Int64
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct ProxyStructureOption {
  id : Int64
  title : String
  status : Int32
  revision : Int64
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct ProxyStructureDetail {
  id : Int64
  revision : Int64
  status : Int32
  title : String
  description : String?
  request_mapping_json : String
  result_kind : String
  status_pointer : String?
  success_values_json : String?
  message_pointer : String?
  data_pointer : String
  total_pointer : String?
  created_at : Int64
  updated_at : Int64
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct CreateProxyStructureReq {
  /// #ciallo.string(min_len=1, max_len=128)
  title : String
  description : String?
  request_mapping_json : String?
  result_kind : String?
  status_pointer : String?
  success_values_json : String?
  message_pointer : String?
  data_pointer : String?
  total_pointer : String?
  /// #ciallo.int(min=0, max=1)
  status : Int32?
}

///|
#ciallo.schema
#ciallo.serde(rename_all="camelCase")
#derive(Debug, Eq)
pub(all) struct UpdateProxyStructureReq {
  revision : Int64
  /// #ciallo.string(min_len=1, max_len=128)
  title : String
  description : String?
  request_mapping_json : String?
  result_kind : String?
  status_pointer : String?
  success_values_json : String?
  message_pointer : String?
  data_pointer : String?
  total_pointer : String?
}
