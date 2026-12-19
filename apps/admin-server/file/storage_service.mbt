///|
/// Multi-instance blob storage service backed by `sys_storage_instance` + `@blob.BlobRegistry`
/// with `@security.AeadKeyRing` encryption at rest for S3 credentials.

///|
pub struct StorageService {
  db : @orm_query.Db
  ids : @common.IdFactory
  clock : &@runtime.Clock
  keyring : @security.AeadKeyRing
  http_client : &@runtime.HttpClient?
  registry : @blob.BlobRegistry
  priv local_default_root : String?
  priv memory_stores : Map[String, @blob.MemoryBlobStore]
}

///|
pub fn StorageService::StorageService(
  db~ : @orm_query.Db,
  ids~ : @common.IdFactory,
  clock~ : &@runtime.Clock,
  keyring~ : @security.AeadKeyRing,
  http_client? : &@runtime.HttpClient,
  registry? : @blob.BlobRegistry,
  local_default_root? : String,
) -> StorageService {
  let reg = match registry {
    Some(r) => r
    None => @blob.BlobRegistry::BlobRegistry()
  }
  let normalized_override : String? = match local_default_root {
    Some(r) => {
      let trimmed = r.trim().to_owned()
      if trimmed.is_empty() || trimmed == "./data/uploads" {
        None
      } else {
        Some(trimmed)
      }
    }
    None => None
  }
  {
    db,
    ids,
    clock,
    keyring,
    http_client,
    registry: reg,
    local_default_root: normalized_override,
    memory_stores: Map([]),
  }
}

///|
/// Returns the effective root directory for the built-in `local-default` storage instance,
/// applying the env override (`local_default_root`) whenever configured so `sync_from_db()`
/// never resets it back to `./data/uploads`.
pub fn StorageService::effective_local_default_root(
  self : StorageService,
  fallback~ : String = "./data/uploads",
) -> String {
  match self.local_default_root {
    Some(r) => r
    None => fallback
  }
}

///|
/// Registers a pre-built `MemoryBlobStore` for `storage_id` (retained across `sync_from_db()`).
pub fn StorageService::register_memory_instance(
  self : StorageService,
  storage_id~ : String,
  store~ : @blob.MemoryBlobStore,
  is_default~ : Bool = false,
) -> Unit {
  let id = storage_id.trim().to_owned()
  self.memory_stores[id] = store
  ignore(
    self.registry.register(
      instance_id=id,
      store as &@blob.BlobStore,
      is_default~,
    ),
  )
}

///|
fn storage_aad(storage_id : String) -> String {
  "sys_storage_instance:\{storage_id}"
}

///|
fn validate_storage_id(raw : String) -> String raise @ciallo.HttpError {
  let id = raw.trim().to_owned()
  if id.is_empty() || id.length() > 64 {
    raise @common.err_bad_request("storageId must be 1..64 characters")
  }
  for ch in id {
    let c = ch.to_int()
    let ok = (c >= 48 && c <= 57) ||
      (c >= 65 && c <= 90) ||
      (c >= 97 && c <= 122) ||
      ch == '-' ||
      ch == '_' ||
      ch == '.'
    if !ok {
      raise @common.err_bad_request(
        "storageId may only contain ASCII letters, digits, '.', '_', or '-'",
      )
    }
  }
  id
}

///|
fn normalize_provider(raw : String) -> String raise @ciallo.HttpError {
  let p = raw.trim().to_owned().to_upper()
  match p {
    "LOCAL" | "S3" | "MEMORY" => p
    _ =>
      raise @common.err_bad_request(
        "provider must be one of LOCAL, S3, or MEMORY",
      )
  }
}

///|
fn parse_config_object(
  raw : String,
) -> Map[String, Json] raise @ciallo.HttpError {
  let trimmed = raw.trim().to_owned()
  let effective = if trimmed.is_empty() { "{}" } else { trimmed }
  let parsed = @json.parse(effective) catch {
    _ => raise @common.err_bad_request("configJson must be valid JSON")
  }
  match parsed {
    Object(m) => m
    _ => raise @common.err_bad_request("configJson must be a JSON object")
  }
}

///|
fn json_opt_string(m : Map[String, Json], key : String) -> String? {
  match m.get(key) {
    Some(String(s)) => {
      let t = s.trim().to_owned()
      if t.is_empty() {
        None
      } else {
        Some(t)
      }
    }
    _ => None
  }
}

///|
fn json_opt_int64(m : Map[String, Json], key : String) -> Int64? {
  match m.get(key) {
    Some(Number(n, ..)) => Some(n.to_int64())
    Some(String(s)) => {
      let mut val : Int64 = 0L
      let t = s.trim()
      if t.is_empty() {
        return None
      }
      for ch in t {
        let c = ch.to_int()
        if c < 48 || c > 57 {
          return None
        }
        val = val * 10L + (c - 48).to_int64()
      }
      Some(val)
    }
    _ => None
  }
}

///|
fn json_opt_bool(m : Map[String, Json], key : String, default~ : Bool) -> Bool {
  match m.get(key) {
    Some(True) => true
    Some(False) => false
    _ => default
  }
}

///|
fn validate_provider_config(
  provider : String,
  cfg : Map[String, Json],
) -> Unit raise @ciallo.HttpError {
  match provider {
    "S3" => {
      if json_opt_string(cfg, "endpoint") is None {
        raise @common.err_bad_request("S3 configJson requires 'endpoint'")
      }
      if json_opt_string(cfg, "bucket") is None {
        raise @common.err_bad_request("S3 configJson requires 'bucket'")
      }
      if json_opt_string(cfg, "accessKeyId") is None {
        raise @common.err_bad_request("S3 configJson requires 'accessKeyId'")
      }
    }
    "LOCAL" =>
      match json_opt_string(cfg, "rootDir") {
        Some(r) if r.contains("\u{0000}") =>
          raise @common.err_bad_request("LOCAL rootDir must not contain NUL")
        _ => ()
      }
    _ => ()
  }
}

///|
fn StorageService::build_store_from_row(
  self : StorageService,
  storage_id : String,
  provider : String,
  config_json : String,
  secrets_ciphertext : String?,
) -> &@blob.BlobStore raise Error {
  let cfg = parse_config_object(config_json)
  let max_bytes = json_opt_int64(cfg, "maxBytes")
  match provider.to_upper() {
    "MEMORY" =>
      match self.memory_stores.get(storage_id) {
        Some(existing) => existing as &@blob.BlobStore
        None => {
          let mem = @blob.MemoryBlobStore::MemoryBlobStore(
            max_bytes?,
            clock=self.clock,
          )
          self.memory_stores[storage_id] = mem
          mem as &@blob.BlobStore
        }
      }
    "LOCAL" => {
      let cfg_root = json_opt_string(cfg, "rootDir").unwrap_or("./data/uploads")
      let root_dir = if storage_id == "local-default" {
        self.effective_local_default_root(fallback=cfg_root)
      } else {
        cfg_root
      }
      @blob.FsBlobStore::FsBlobStore(root_dir~, max_bytes?) as &@blob.BlobStore
    }
    "S3" => {
      let client = match self.http_client {
        Some(c) => c
        None =>
          raise @ciallo.HttpError::Custom(
            status=503,
            code="S3_HTTP_CLIENT_UNAVAILABLE",
            message="S3 storage requires an HttpClient configured on StorageService",
            extensions=None,
            loc=None,
          )
      }
      let endpoint = json_opt_string(cfg, "endpoint").unwrap_or("")
      let region = json_opt_string(cfg, "region").unwrap_or("us-east-1")
      let bucket = json_opt_string(cfg, "bucket").unwrap_or("")
      let access_key_id = json_opt_string(cfg, "accessKeyId").unwrap_or("")
      let path_style = json_opt_bool(cfg, "pathStyle", default=true)
      let key_prefix = json_opt_string(cfg, "keyPrefix").unwrap_or("")
      let secret_plain = match secrets_ciphertext {
        Some(ct) if !ct.trim().is_empty() =>
          self.keyring.decrypt_text(ct, aad=storage_aad(storage_id)) catch {
            err => {
              println(
                "[WARN] file: failed decrypting storage credentials for '\{storage_id}': \{Repr(err)}",
              )
              raise @ciallo.HttpError::internal(
                "failed decrypting storage credentials for '\{storage_id}'",
              )
            }
          }
        _ =>
          raise @ciallo.HttpError::internal(
            "S3 storage '\{storage_id}' is missing encrypted credentials",
          )
      }
      @blob.S3BlobStore::S3BlobStore(
        client~,
        endpoint~,
        region~,
        bucket~,
        access_key_id~,
        secret_access_key=@config.Secret::Secret(secret_plain),
        path_style~,
        key_prefix~,
        max_bytes?,
        clock=self.clock,
      )
      as &@blob.BlobStore
    }
    other =>
      raise @common.err_bad_request("unsupported storage provider: \{other}")
  }
}

///|
fn row_to_storage_resp(
  row : @orm_schema.SqlRow,
) -> StorageInstanceResp raise @codec.DataError {
  let is_def : Int32 = row.decode_by_name("is_default")
  let ct : String? = row.decode_by_name("secrets_ciphertext")
  let has_secrets = match ct {
    Some(s) => !s.trim().is_empty()
    None => false
  }
  {
    id: row.decode_by_name("id"),
    storage_id: row.decode_by_name("storage_id"),
    storage_name: row.decode_by_name("storage_name"),
    provider: row.decode_by_name("provider"),
    is_default: is_def == 1,
    status: row.decode_by_name("status"),
    config_json: row.decode_by_name("config_json"),
    has_secrets,
    remark: row.decode_by_name("remark"),
    updated_at: row.decode_by_name("updated_at"),
  }
}

///|
/// Synchronizes all active & historical `sys_storage_instance` rows from DB into `BlobRegistry`.
pub async fn StorageService::sync_from_db(
  self : StorageService,
) -> Unit raise Error {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    self.db,
    "SELECT storage_id, provider, is_default, status, config_json, secrets_ciphertext FROM sys_storage_instance WHERE deleted = 0 ORDER BY is_default DESC, id ASC",
  )
  let live_ids : Map[String, Bool] = Map([])
  let mut active_default : String? = None
  for row in rows {
    let storage_id : String = row.decode_by_name("storage_id")
    let provider : String = row.decode_by_name("provider")
    let is_def : Int32 = row.decode_by_name("is_default")
    let status : Int32 = row.decode_by_name("status")
    let config_json : String = row.decode_by_name("config_json")
    let secrets_ciphertext : String? = row.decode_by_name("secrets_ciphertext")
    live_ids[storage_id] = true
    // Skip S3 instantiation if no http_client was provided yet (lazy fail on actual S3 access).
    if provider.to_upper() == "S3" && self.http_client is None {
      continue
    }
    let store = self.build_store_from_row(
      storage_id, provider, config_json, secrets_ciphertext,
    )
    let make_default = is_def == 1 && status == 1
    ignore(
      self.registry.register(
        instance_id=storage_id,
        store,
        is_default=make_default,
      ),
    )
    if make_default {
      active_default = Some(storage_id)
    }
  }
  for existing_id in self.registry.list_instances() {
    if !live_ids.contains(existing_id) &&
      !self.memory_stores.contains(existing_id) {
      ignore(self.registry.unregister(existing_id))
    }
  }
  match active_default {
    Some(id) =>
      self.registry.set_default(id) catch {
        err =>
          println(
            "[WARN] file: failed to set default storage instance '\{id}': \{Repr(err)}",
          )
      }
    None => ()
  }
}

///|
/// Resolves a `&@blob.BlobStore` by its stored `storage_id` (works even after the default changes).
pub async fn StorageService::resolve_store(
  self : StorageService,
  storage_id : String,
) -> &@blob.BlobStore raise Error {
  match self.registry.get_instance(storage_id) {
    Some(store) => return store
    None => ()
  }
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    self.db,
    "SELECT storage_id, provider, is_default, status, config_json, secrets_ciphertext FROM sys_storage_instance WHERE storage_id = :sid AND deleted = 0 LIMIT 1",
    params=[("sid", @orm_schema.SqlValue::Text(storage_id))],
  )
  if rows.is_empty() {
    raise @common.err_not_found("storage instance '\{storage_id}' not found")
  }
  let row = rows[0]
  let provider : String = row.decode_by_name("provider")
  let is_def : Int32 = row.decode_by_name("is_default")
  let status : Int32 = row.decode_by_name("status")
  let config_json : String = row.decode_by_name("config_json")
  let secrets_ciphertext : String? = row.decode_by_name("secrets_ciphertext")
  let store = self.build_store_from_row(
    storage_id, provider, config_json, secrets_ciphertext,
  )
  ignore(
    self.registry.register(
      instance_id=storage_id,
      store,
      is_default=is_def == 1 && status == 1,
    ),
  )
  store
}

///|
/// Resolves the active upload target (`requested_storage_id` or current default enabled instance).
pub async fn StorageService::resolve_upload_target(
  self : StorageService,
  requested_storage_id : String?,
) -> (String, &@blob.BlobStore) raise Error {
  let rows : Array[@orm_schema.SqlRow] = match requested_storage_id {
    Some(sid) if !sid.trim().is_empty() => {
      let clean = validate_storage_id(sid)
      @orm_query.raw_query(
        self.db,
        "SELECT storage_id, provider, is_default, status, config_json, secrets_ciphertext FROM sys_storage_instance WHERE storage_id = :sid AND deleted = 0 LIMIT 1",
        params=[("sid", @orm_schema.SqlValue::Text(clean))],
      )
    }
    _ =>
      @orm_query.raw_query(
        self.db,
        "SELECT storage_id, provider, is_default, status, config_json, secrets_ciphertext FROM sys_storage_instance WHERE is_default = 1 AND status = 1 AND deleted = 0 ORDER BY id ASC LIMIT 1",
      )
  }
  if rows.is_empty() {
    raise @ciallo.HttpError::Custom(
      status=503,
      code="STORAGE_UNAVAILABLE",
      message="No active default storage instance is configured",
      extensions=None,
      loc=None,
    )
  }
  let row = rows[0]
  let storage_id : String = row.decode_by_name("storage_id")
  let status : Int32 = row.decode_by_name("status")
  if status != 1 {
    raise @common.err_bad_request(
      "storage instance '\{storage_id}' is disabled",
    )
  }
  let store = self.resolve_store(storage_id)
  (storage_id, store)
}

///|
pub async fn StorageService::list_instances(
  self : StorageService,
) -> Array[StorageInstanceResp] raise Error {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    self.db,
    "SELECT id, storage_id, storage_name, provider, is_default, status, config_json, secrets_ciphertext, remark, updated_at FROM sys_storage_instance WHERE deleted = 0 ORDER BY is_default DESC, id ASC",
  )
  let out : Array[StorageInstanceResp] = []
  for row in rows {
    out.push(row_to_storage_resp(row))
  }
  out
}

///|
pub async fn StorageService::upsert_instance(
  self : StorageService,
  req : UpsertStorageReq,
  actor : String,
) -> StorageInstanceResp raise Error {
  let storage_id = validate_storage_id(req.storage_id)
  let storage_name = req.storage_name.trim().to_owned()
  if storage_name.is_empty() || storage_name.length() > 128 {
    raise @common.err_bad_request("storageName must be 1..128 characters")
  }
  let provider = normalize_provider(req.provider)
  let cfg_map = parse_config_object(req.config_json)
  validate_provider_config(provider, cfg_map)
  let clean_cfg_json = Json::object(cfg_map).stringify()
  let existing_rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    self.db,
    "SELECT id, is_default, status, secrets_ciphertext, remark FROM sys_storage_instance WHERE storage_id = :sid AND deleted = 0 LIMIT 1",
    params=[("sid", @orm_schema.SqlValue::Text(storage_id))],
  )

  let existing_status : Int32 = if existing_rows.is_empty() {
    1
  } else {
    existing_rows[0].decode_by_name("status")
  }
  let status = req.status.unwrap_or(existing_status)
  if status != 0 && status != 1 {
    raise @common.err_bad_request("status must be 0 or 1")
  }
  let want_default = req.is_default.unwrap_or(false)
  if want_default && status != 1 {
    raise @common.err_bad_request("disabled storage instance cannot be default")
  }

  let existing_ct : String? = if existing_rows.is_empty() {
    None
  } else {
    existing_rows[0].decode_by_name("secrets_ciphertext")
  }
  let existing_remark : String? = if existing_rows.is_empty() {
    None
  } else {
    existing_rows[0].decode_by_name("remark")
  }
  let final_ct : String? = match req.secret_access_key {
    Some(secret) if !secret.trim().is_empty() => {
      let enc = self.keyring.encrypt_text(
        secret.trim(),
        aad=storage_aad(storage_id),
      ) catch {
        err => {
          println(
            "[WARN] file: failed encrypting storage secret for '\{storage_id}': \{Repr(err)}",
          )
          raise @ciallo.HttpError::internal("failed encrypting storage secret")
        }
      }
      Some(enc)
    }
    _ => existing_ct
  }
  if provider == "S3" {
    match final_ct {
      Some(ct) if !ct.trim().is_empty() => ()
      _ =>
        raise @common.err_bad_request(
          "S3 storage instance requires secretAccessKey",
        )
    }
  }

  // Build store eagerly to validate configuration before committing
  let store_opt : &@blob.BlobStore? = if provider == "S3" &&
    self.http_client is None {
    None
  } else {
    Some(
      self.build_store_from_row(storage_id, provider, clean_cfg_json, final_ct),
    )
  }

  let now_ms = self.clock.now_ms()
  let remark_val = @common.merge_opt_text(req.remark, existing_remark)
  let ct_val = match final_ct {
    Some(c) => @orm_schema.SqlValue::Text(c)
    None => @orm_schema.SqlValue::Null
  }

  self.db.transaction(tx => {
    if want_default {
      ignore(
        @orm_query.raw_exec(
          tx,
          "UPDATE sys_storage_instance SET is_default = 0, updated_at = :ts, updated_by = :actor WHERE deleted = 0 AND is_default = 1",
          params=[
            ("ts", @orm_schema.SqlValue::Int64(now_ms)),
            ("actor", @orm_schema.SqlValue::Text(actor)),
          ],
        ),
      )
    }

    if existing_rows.is_empty() {
      let new_id = self.ids.next_id() catch {
        _ => raise @ciallo.HttpError::internal("failed to generate storage id")
      }
      let is_def_int : Int32 = if want_default { 1 } else { 0 }
      ignore(
        @orm_query.raw_exec(
          tx,
          "INSERT INTO sys_storage_instance (id, storage_id, storage_name, provider, is_default, status, config_json, secrets_ciphertext, remark, deleted, created_at, updated_at, created_by, updated_by) VALUES (:id, :sid, :sname, :prov, :isdef, :st, :cfg, :ct, :rmk, 0, :ts, :ts, :actor, :actor)",
          params=[
            ("id", @orm_schema.SqlValue::Int64(new_id)),
            ("sid", @orm_schema.SqlValue::Text(storage_id)),
            ("sname", @orm_schema.SqlValue::Text(storage_name)),
            ("prov", @orm_schema.SqlValue::Text(provider)),
            ("isdef", @orm_schema.SqlValue::Int32(is_def_int)),
            ("st", @orm_schema.SqlValue::Int32(status)),
            ("cfg", @orm_schema.SqlValue::Text(clean_cfg_json)),
            ("ct", ct_val),
            ("rmk", remark_val),
            ("ts", @orm_schema.SqlValue::Int64(now_ms)),
            ("actor", @orm_schema.SqlValue::Text(actor)),
          ],
        ),
      )
    } else {
      let existing_id : Int64 = existing_rows[0].decode_by_name("id")
      let prev_def : Int32 = existing_rows[0].decode_by_name("is_default")
      let next_def : Int32 = match req.is_default {
        Some(true) => 1
        Some(false) => 0
        None => prev_def
      }
      if next_def == 1 && status != 1 {
        raise @common.err_bad_request(
          "cannot disable the active default storage instance",
        )
      }
      ignore(
        @orm_query.raw_exec(
          tx,
          "UPDATE sys_storage_instance SET storage_name = :sname, provider = :prov, is_default = :isdef, status = :st, config_json = :cfg, secrets_ciphertext = :ct, remark = :rmk, updated_at = :ts, updated_by = :actor WHERE id = :id AND deleted = 0",
          params=[
            ("sname", @orm_schema.SqlValue::Text(storage_name)),
            ("prov", @orm_schema.SqlValue::Text(provider)),
            ("isdef", @orm_schema.SqlValue::Int32(next_def)),
            ("st", @orm_schema.SqlValue::Int32(status)),
            ("cfg", @orm_schema.SqlValue::Text(clean_cfg_json)),
            ("ct", ct_val),
            ("rmk", remark_val),
            ("ts", @orm_schema.SqlValue::Int64(now_ms)),
            ("actor", @orm_schema.SqlValue::Text(actor)),
            ("id", @orm_schema.SqlValue::Int64(existing_id)),
          ],
        ),
      )
    }
  })

  match store_opt {
    Some(store) =>
      ignore(
        self.registry.register(
          instance_id=storage_id,
          store,
          is_default=want_default,
        ),
      )
    None => ()
  }
  self.sync_from_db()

  let saved : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    self.db,
    "SELECT id, storage_id, storage_name, provider, is_default, status, config_json, secrets_ciphertext, remark, updated_at FROM sys_storage_instance WHERE storage_id = :sid AND deleted = 0 LIMIT 1",
    params=[("sid", @orm_schema.SqlValue::Text(storage_id))],
  )
  if saved.is_empty() {
    raise @ciallo.HttpError::internal("failed loading saved storage instance")
  }
  row_to_storage_resp(saved[0])
}

///|
pub async fn StorageService::set_default(
  self : StorageService,
  raw_storage_id : String,
  actor : String,
) -> Unit raise Error {
  let storage_id = validate_storage_id(raw_storage_id)
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    self.db,
    "SELECT id, status FROM sys_storage_instance WHERE storage_id = :sid AND deleted = 0 LIMIT 1",
    params=[("sid", @orm_schema.SqlValue::Text(storage_id))],
  )
  if rows.is_empty() {
    raise @common.err_not_found("storage instance '\{storage_id}' not found")
  }
  let status : Int32 = rows[0].decode_by_name("status")
  if status != 1 {
    raise @common.err_bad_request(
      "cannot set disabled storage instance '\{storage_id}' as default",
    )
  }
  let now_ms = self.clock.now_ms()
  self.db.transaction(tx => {
    ignore(
      @orm_query.raw_exec(
        tx,
        "UPDATE sys_storage_instance SET is_default = 0, updated_at = :ts, updated_by = :actor WHERE deleted = 0 AND is_default = 1",
        params=[
          ("ts", @orm_schema.SqlValue::Int64(now_ms)),
          ("actor", @orm_schema.SqlValue::Text(actor)),
        ],
      ),
    )
    ignore(
      @orm_query.raw_exec(
        tx,
        "UPDATE sys_storage_instance SET is_default = 1, updated_at = :ts, updated_by = :actor WHERE storage_id = :sid AND deleted = 0",
        params=[
          ("ts", @orm_schema.SqlValue::Int64(now_ms)),
          ("actor", @orm_schema.SqlValue::Text(actor)),
          ("sid", @orm_schema.SqlValue::Text(storage_id)),
        ],
      ),
    )
  })
  self.sync_from_db()
}

///|
pub async fn StorageService::delete_instance(
  self : StorageService,
  raw_storage_id : String,
  actor : String,
) -> Unit raise Error {
  let storage_id = validate_storage_id(raw_storage_id)
  let now_ms = self.clock.now_ms()
  self.db.transaction(tx => {
    let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
      tx,
      "SELECT id, is_default FROM sys_storage_instance WHERE storage_id = :sid AND deleted = 0 LIMIT 1",
      params=[("sid", @orm_schema.SqlValue::Text(storage_id))],
    )
    if rows.is_empty() {
      raise @common.err_not_found("storage instance '\{storage_id}' not found")
    }
    let id : Int64 = rows[0].decode_by_name("id")
    let is_def : Int32 = rows[0].decode_by_name("is_default")
    if is_def == 1 {
      raise @common.err_conflict(
        "cannot delete the active default storage instance",
      )
    }
    let refs : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
      tx,
      "SELECT COUNT(*) AS cnt FROM sys_file WHERE storage_id = :sid AND deleted = 0",
      params=[("sid", @orm_schema.SqlValue::Text(storage_id))],
    )
    let ref_count : Int64 = if refs.is_empty() {
      0L
    } else {
      refs[0].decode_by_name("cnt")
    }
    if ref_count > 0L {
      raise @common.err_reference_exists(
        "storage instance '\{storage_id}' still owns \{ref_count} active file(s)",
      )
    }
    ignore(
      @orm_query.raw_exec(
        tx,
        "UPDATE sys_storage_instance SET deleted = :del, updated_at = :ts, updated_by = :actor WHERE id = :id AND deleted = 0",
        params=[
          ("del", @orm_schema.SqlValue::Int64(id)),
          ("ts", @orm_schema.SqlValue::Int64(now_ms)),
          ("actor", @orm_schema.SqlValue::Text(actor)),
          ("id", @orm_schema.SqlValue::Int64(id)),
        ],
      ),
    )
  })
  self.memory_stores.remove(storage_id)
  ignore(self.registry.unregister(storage_id))
}
