///|
/// Service Center shared context, AEAD keyring secret slot encryption,
/// `sc_auth_credential` token persistence, and `sc_config_revision`-bound `WeightedCache`.

///|
pub(all) struct CachedProxyResponse {
  status : Int32
  upstream_status : Int32
  response_mode : String
  content_type : String
  headers : Array[(String, String)]
  body : Bytes
}

///|
fn estimate_cached_response_bytes(v : CachedProxyResponse) -> Int64 {
  let mut sz = 128L +
    v.body.length().to_int64() +
    v.content_type.length().to_int64()
  for pair in v.headers {
    sz = sz + pair.0.length().to_int64() + pair.1.length().to_int64() + 16L
  }
  sz
}

///|
/// Runtime dependencies for the Service Center CRUD & Dynamic HTTP Proxy vertical slice.
pub struct ServiceCenterContext {
  db : @orm_query.Db
  ids : @common.IdFactory
  clock : &@runtime.Clock
  keyring : @security.AeadKeyRing
  http_client : &@runtime.HttpClient
  cache : @data.WeightedCache[String, CachedProxyResponse]
  last_seen_revision : Ref[Int64]
  require_auth : Bool
  allowed_upstream_hosts : Array[String]
}

///|
pub fn ServiceCenterContext::ServiceCenterContext(
  db~ : @orm_query.Db,
  ids~ : @common.IdFactory,
  clock~ : &@runtime.Clock = @runtime.SystemClock::SystemClock(),
  keyring~ : @security.AeadKeyRing,
  http_client~ : &@runtime.HttpClient,
  max_cache_weight_bytes~ : Int64 = 16_777_216L,
  max_cache_entry_bytes~ : Int64 = 2_097_152L,
  default_cache_ttl_ms~ : Int64 = 60_000L,
  require_auth~ : Bool = true,
  allowed_upstream_hosts~ : Array[String] = [],
) -> ServiceCenterContext {
  let cache = @data.WeightedCache::WeightedCache(
    max_weight_bytes=max_cache_weight_bytes,
    max_entry_bytes=max_cache_entry_bytes,
    ttl_ms=default_cache_ttl_ms,
    weight_of=estimate_cached_response_bytes,
    now_ms=() => clock.now_ms(),
  )
  {
    db,
    ids,
    clock,
    keyring,
    http_client,
    cache,
    last_seen_revision: { val: -1L, },
    require_auth,
    allowed_upstream_hosts,
  }
}

///|
fn resolve_actor_id(ctx : @ciallo.Context) -> String {
  match ctx.get(@security.token_session_key) {
    Some(sess) if !sess.subject.is_empty() => sess.subject
    _ =>
      match ctx.get_state(@security.principal_key) {
        Some(p) if !p.subject.is_empty() => p.subject
        _ => "system"
      }
  }
}

///|
fn perm_guards(
  perm : String,
  require_auth : Bool,
) -> Array[async (@ciallo.Context) -> @http.Response?] {
  if require_auth {
    [@security.require_permission(perm)]
  } else {
    []
  }
}

///|
fn has_session_permission(
  sess : @security.TokenSessionRecord,
  perm : String,
) -> Bool {
  for granted in sess.permissions {
    if granted == perm || granted == "*" || granted == "*:*:*" {
      return true
    }
    if granted.has_suffix(":*") {
      let prefix = granted[:granted.length() - 1]
      if perm.has_prefix(prefix) {
        return true
      }
    }
  }
  false
}

///|
fn service_secret_aad(service_id : Int64) -> String {
  "sc_service:\{service_id}"
}

///|
fn endpoint_secret_aad(endpoint_id : Int64) -> String {
  "sc_endpoint:\{endpoint_id}"
}

///|
fn auth_credential_aad(
  auth_service_id : Int64,
  auth_revision : Int64,
) -> String {
  "sc_auth_credential:\{auth_service_id}:\{auth_revision}"
}

///|
fn decrypt_secret_map(
  keyring : @security.AeadKeyRing,
  aad : String,
  ciphertext : String?,
) -> Map[String, String] raise @ciallo.HttpError {
  match ciphertext {
    None => Map([])
    Some(env) if env.trim().is_empty() => Map([])
    Some(env) => {
      let plain = keyring.decrypt_text(env[:], aad=aad[:]) catch {
        err =>
          raise @ciallo.HttpError::internal(
            "failed to decrypt service center secrets: \{Repr(err)}",
          )
      }
      let parsed = @json.parse(plain) catch {
        _ =>
          raise @ciallo.HttpError::internal(
            "corrupted secret map JSON in service center",
          )
      }
      match parsed {
        Object(obj) => {
          let out : Map[String, String] = Map([])
          obj.each((k, v) => {
            match v {
              String(s) => out[k] = s
              _ => ()
            }
          })
          out
        }
        _ => Map([])
      }
    }
  }
}

///|
fn sorted_secret_slots(secrets : Map[String, String]) -> Array[String] {
  let keys : Array[String] = []
  secrets.each((k, _) => keys.push(k))
  keys.sort()
  keys
}

///|
fn extract_secret_slots(
  keyring : @security.AeadKeyRing,
  aad : String,
  ciphertext : String?,
) -> Array[String] {
  let map = decrypt_secret_map(keyring, aad, ciphertext) catch { _ => Map([]) }
  sorted_secret_slots(map)
}

///|
fn encrypt_secret_map(
  keyring : @security.AeadKeyRing,
  aad : String,
  secrets : Map[String, String],
) -> String? raise @ciallo.HttpError {
  if secrets.is_empty() {
    return None
  }
  let obj : Map[String, @json.Json] = Map([])
  secrets.each((k, v) => obj[k] = @json.Json::string(v))
  let plain = @json.Json::object(obj).stringify()
  let env = keyring.encrypt_text(plain[:], aad=aad[:]) catch {
    err =>
      raise @ciallo.HttpError::internal(
        "failed to encrypt service center secrets: \{Repr(err)}",
      )
  }
  Some(env)
}

///|
fn apply_secret_mutation(
  keyring : @security.AeadKeyRing,
  aad : String,
  existing_ciphertext : String?,
  mutation : @common.SecretMutationReq?,
) -> (String?, Array[String]) raise @ciallo.HttpError {
  let map = decrypt_secret_map(keyring, aad, existing_ciphertext)
  match mutation {
    None =>
      // Re-encrypt under primary key if historical key was used
      match existing_ciphertext {
        Some(env) if !env.trim().is_empty() => {
          let needs = keyring.needs_reencrypt(env[:]) catch { _ => false }
          if needs {
            (encrypt_secret_map(keyring, aad, map), sorted_secret_slots(map))
          } else {
            (existing_ciphertext, sorted_secret_slots(map))
          }
        }
        _ => (None, [])
      }
    Some(m) => {
      for rem in m.remove_slots {
        let k = rem.trim().to_owned()
        if !k.is_empty() {
          map.remove(k)
        }
      }
      for upd in m.set_slots {
        let k = upd.name.trim().to_owned()
        if k.is_empty() {
          raise @common.err_bad_request("secret slot name must not be empty")
        }
        map[k] = upd.value
      }
      let next_ct = encrypt_secret_map(keyring, aad, map)
      (next_ct, sorted_secret_slots(map))
    }
  }
}

///|
/// Stores or rotates an encrypted upstream auth credential token in `sc_auth_credential`
/// bound to `(auth_service_id, auth_revision)` via AAD.
pub async fn save_auth_credential_token(
  sc_ctx : ServiceCenterContext,
  auth_service_id~ : Int64,
  auth_revision~ : Int64,
  token~ : String,
  expires_at_ms? : Int64,
  refresh_at_ms? : Int64,
) -> Unit raise Error {
  let aad = auth_credential_aad(auth_service_id, auth_revision)
  let ct = sc_ctx.keyring.encrypt_text(token[:], aad=aad[:]) catch {
    err =>
      raise @ciallo.HttpError::internal(
        "failed to encrypt auth credential token: \{Repr(err)}",
      )
  }
  let now_ms = sc_ctx.clock.now_ms()
  let existing : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    sc_ctx.db,
    "SELECT generation FROM sc_auth_credential WHERE auth_service_id = :sid LIMIT 1",
    params=[("sid", @orm_schema.SqlValue::Int64(auth_service_id))],
  )
  let exp_val = match expires_at_ms {
    Some(v) => @orm_schema.SqlValue::Int64(v)
    None => @orm_schema.SqlValue::Null
  }
  let ref_val = match refresh_at_ms {
    Some(v) => @orm_schema.SqlValue::Int64(v)
    None => @orm_schema.SqlValue::Null
  }
  if existing.is_empty() {
    ignore(
      @orm_query.raw_exec(
        sc_ctx.db,
        "INSERT INTO sc_auth_credential (auth_service_id, auth_revision, generation, token_ciphertext, expires_at_ms, refresh_at_ms, updated_at_ms) VALUES (:sid, :rev, 1, :ct, :exp, :ref, :now)",
        params=[
          ("sid", @orm_schema.SqlValue::Int64(auth_service_id)),
          ("rev", @orm_schema.SqlValue::Int64(auth_revision)),
          ("ct", @orm_schema.SqlValue::Text(ct)),
          ("exp", exp_val),
          ("ref", ref_val),
          ("now", @orm_schema.SqlValue::Int64(now_ms)),
        ],
      ),
    )
  } else {
    let gen : Int64 = existing[0].decode_by_name("generation")
    ignore(
      @orm_query.raw_exec(
        sc_ctx.db,
        "UPDATE sc_auth_credential SET auth_revision = :rev, generation = :gen, token_ciphertext = :ct, expires_at_ms = :exp, refresh_at_ms = :ref, updated_at_ms = :now WHERE auth_service_id = :sid",
        params=[
          ("rev", @orm_schema.SqlValue::Int64(auth_revision)),
          ("gen", @orm_schema.SqlValue::Int64(gen + 1L)),
          ("ct", @orm_schema.SqlValue::Text(ct)),
          ("exp", exp_val),
          ("ref", ref_val),
          ("now", @orm_schema.SqlValue::Int64(now_ms)),
          ("sid", @orm_schema.SqlValue::Int64(auth_service_id)),
        ],
      ),
    )
  }
}

///|
/// Loads and decrypts an unexpired shared upstream auth token from `sc_auth_credential`.
/// Automatically verifies AAD `(auth_service_id, auth_revision)` and checks `expires_at_ms`.
pub async fn load_auth_credential_token(
  sc_ctx : ServiceCenterContext,
  auth_service_id~ : Int64,
  expected_auth_revision~ : Int64,
) -> String? raise Error {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    sc_ctx.db,
    "SELECT auth_revision, token_ciphertext, expires_at_ms FROM sc_auth_credential WHERE auth_service_id = :sid LIMIT 1",
    params=[("sid", @orm_schema.SqlValue::Int64(auth_service_id))],
  )
  if rows.is_empty() {
    return None
  }
  let row = rows[0]
  let rev : Int64 = row.decode_by_name("auth_revision")
  if rev != expected_auth_revision {
    return None
  }
  let exp_opt : Int64? = row.decode_by_name("expires_at_ms")
  match exp_opt {
    Some(exp) if sc_ctx.clock.now_ms() >= exp => return None
    _ => ()
  }
  let ct_opt : String? = row.decode_by_name("token_ciphertext")
  match ct_opt {
    None => None
    Some(ct) if ct.trim().is_empty() => None
    Some(ct) => {
      let aad = auth_credential_aad(auth_service_id, rev)
      let plain = sc_ctx.keyring.decrypt_text(ct[:], aad=aad[:]) catch {
        _ => return None
      }
      Some(plain)
    }
  }
}

///|
/// Reads current global `sc_config_revision.revision` (id = 1).
pub async fn current_config_revision(
  db : @orm_query.Db,
) -> Int64 raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db, "SELECT revision FROM sc_config_revision WHERE id = 1 LIMIT 1",
  )
  if rows.is_empty() {
    0L
  } else {
    rows[0].decode_by_name("revision")
  }
}

///|
async fn bump_config_revision_tx(
  tx : @orm_query.DbTx,
) -> Int64 raise @codec.DataError {
  let res = @orm_query.raw_exec(
    tx, "UPDATE sc_config_revision SET revision = revision + 1 WHERE id = 1",
  )
  if res.rows_affected == 0L {
    ignore(
      @orm_query.raw_exec(
        tx, "INSERT INTO sc_config_revision (id, schema_version, revision) VALUES (1, 1, 1)",
      ),
    )
    return 1L
  }
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    tx, "SELECT revision FROM sc_config_revision WHERE id = 1 LIMIT 1",
  )
  if rows.is_empty() {
    1L
  } else {
    rows[0].decode_by_name("revision")
  }
}

///|
async fn run_config_mutation(
  sc_ctx : ServiceCenterContext,
  actor : String,
  f : async (@orm_query.DbTx) -> Unit,
) -> Unit {
  let conn = @common.db_with_actor(
    sc_ctx.db,
    actor,
    now_ms=sc_ctx.clock.now_ms(),
  )
  let next = conn.transaction(tx => {
    f(tx)
    bump_config_revision_tx(tx)
  })
  sc_ctx.cache.clear()
  sc_ctx.last_seen_revision.val = next
}

///|
/// Increments `sc_config_revision` and clears the local `WeightedCache`.
pub async fn bump_config_revision(
  sc_ctx : ServiceCenterContext,
) -> Int64 raise @codec.DataError {
  let res = @orm_query.raw_exec(
    sc_ctx.db, "UPDATE sc_config_revision SET revision = revision + 1 WHERE id = 1",
  )
  let next = if res.rows_affected == 0L {
    ignore(
      @orm_query.raw_exec(
        sc_ctx.db, "INSERT INTO sc_config_revision (id, schema_version, revision) VALUES (1, 1, 1)",
      ),
    )
    1L
  } else {
    current_config_revision(sc_ctx.db)
  }
  sc_ctx.cache.clear()
  sc_ctx.last_seen_revision.val = next
  next
}

///|
/// Synchronizes local `WeightedCache` against DB `sc_config_revision`.
/// Clears cached proxy responses whenever another request or node bumped the revision.
pub async fn sync_cache_revision(
  sc_ctx : ServiceCenterContext,
) -> Int64 raise @codec.DataError {
  let rev = current_config_revision(sc_ctx.db)
  if sc_ctx.last_seen_revision.val != rev {
    sc_ctx.cache.clear()
    sc_ctx.last_seen_revision.val = rev
  }
  rev
}
