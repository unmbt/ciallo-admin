///|
/// Consumes the one-time SafeAuth grant for `session` after request validation has passed.
async fn consume_safe_auth_or_raise(
  ctx : @ciallo.Context,
  session : @security.TokenSessionRecord,
) -> Unit raise @ciallo.HttpError {
  let mgr = match ctx.get_state(@security.token_session_manager_key) {
    Some(m) => m
    None =>
      raise @ciallo.HttpError::internal(
        "TokenSessionBundle is not installed (missing token_session_manager_key provider)",
      )
  }
  let consumed = mgr.consume_safe_token(
    session.token_id[:],
    scope=@auth.default_safe_scope,
  ) catch {
    _ => false
  }
  if !consumed {
    raise @common.err_safe_auth_required()
  }
}

///|
fn mount_storage_and_upload_routes(
  api : @ciallo.App,
  file_ctx : FileContext,
) -> Unit raise @ciallo.AppBuildError {
  // ============================================================================
  // Storage Instances (`system-storage` -> `client.systemStorage.*`)
  // ============================================================================

  // GET /system/files/storages
  ignore(
    api.get_typed(
      "/system/files/storages",
      _ctx => file_ctx.storage.list_instances(),
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_file_list_storages",
        summary="List configured blob storage instances without exposing secret credentials",
        tags=["system-storage"],
        before_handle=[
          @security.require_permission("system:file:storage:query"),
        ],
      ),
    ),
  )

  // POST /system/files/storages
  ignore(
    api.post_typed(
      "/system/files/storages",
      (ctx, req : UpsertStorageReq) => {
        let session = ctx.require(@security.token_session_key)
        if req.storage_id.trim().is_empty() {
          raise @common.err_bad_request("storageId cannot be blank")
        }
        consume_safe_auth_or_raise(ctx, session)
        file_ctx.storage.upsert_instance(req, session.subject)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_file_upsert_storage",
        summary="Create or update a blob storage instance (encrypts S3 secret at rest)",
        tags=["system-storage"],
        before_handle=[
          @security.require_permission("system:file:storage:manage"),
        ],
      ),
    ),
  )

  // PUT /system/files/storages/:storage_id/default
  ignore(
    api.put_no_content(
      "/system/files/storages/:storage_id/default",
      ctx => {
        let session = ctx.require(@security.token_session_key)
        let storage_id = ctx.param("storage_id").unwrap_or("")
        if storage_id.trim().is_empty() {
          raise @common.err_bad_request("storageId cannot be blank")
        }
        consume_safe_auth_or_raise(ctx, session)
        file_ctx.storage.set_default(storage_id, session.subject)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_file_set_default_storage",
        summary="Switch the active default storage instance for new file uploads",
        tags=["system-storage"],
        before_handle=[
          @security.require_permission("system:file:storage:manage"),
        ],
      ),
    ),
  )

  // DELETE /system/files/storages/:storage_id
  ignore(
    api.delete_no_content(
      "/system/files/storages/:storage_id",
      ctx => {
        let session = ctx.require(@security.token_session_key)
        let storage_id = ctx.param("storage_id").unwrap_or("")
        if storage_id.trim().is_empty() {
          raise @common.err_bad_request("storageId cannot be blank")
        }
        consume_safe_auth_or_raise(ctx, session)
        file_ctx.storage.delete_instance(storage_id, session.subject)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_file_delete_storage",
        summary="Soft-delete an unused non-default storage instance",
        tags=["system-storage"],
        before_handle=[
          @security.require_permission("system:file:storage:manage"),
        ],
      ),
    ),
  )

  // ============================================================================
  // Unified Files (`system-file` -> `client.systemFile.*`)
  // ============================================================================

  // POST /system/files/upload (streaming multipart -> @crypto.Sha256State -> BlobStore::put_stream)
  ignore(
    api.post(
      "/system/files/upload",
      ctx => {
        let session = ctx.require(@security.token_session_key)
        let content_type_hdr = ctx
          .request()
          .header("content-type")
          .unwrap_or("")
        if !content_type_hdr.to_lower().contains("multipart/form-data") {
          raise @common.err_bad_request(
            "upload requires multipart/form-data content type",
          )
        }
        let mut target_storage_id : String? = ctx.request().url.query_first(
          "storageId",
        ) catch {
          _ => None
        }
        let reader = @http.MultipartReader::from_body(
          content_type_hdr,
          ctx.request().body,
          limits=@http.MultipartLimits::MultipartLimits(
            max_parts=8,
            max_part_bytes=file_ctx.max_upload_bytes,
          ),
        ) catch {
          err =>
            raise @common.err_bad_request(
              "invalid multipart upload: \{(err : Error).to_string()}",
            )
        }
        defer reader.close()

        let mut uploaded_resp : FileInfoResp? = None
        for ;; {
          let part_opt = reader.next_part() catch {
            err =>
              raise @common.err_bad_request(
                "failed reading multipart stream: \{(err : Error).to_string()}",
              )
          }
          match part_opt {
            None => break
            Some(part) =>
              if part.name == "storageId" || part.name == "storage_id" {
                if uploaded_resp is Some(_) {
                  raise @common.err_bad_request(
                    "multipart field 'storageId' must appear before 'file' (or pass ?storageId= query parameter)",
                  )
                }
                let raw_sid = part.read_all_text(max_bytes=128L) catch {
                  _ => ""
                }
                let trimmed = raw_sid.trim().to_owned()
                if !trimmed.is_empty() {
                  target_storage_id = Some(trimmed)
                }
              } else if part.name == "file" && uploaded_resp is None {
                let orig_name = sanitize_original_filename(part.filename)
                let mime = sanitize_mime_type(part.content_type)
                let (storage_id, store) = file_ctx.storage.resolve_upload_target(
                  target_storage_id,
                )
                let file_id = file_ctx.ids.next_id() catch {
                  _ =>
                    raise @ciallo.HttpError::internal(
                      "failed generating file id",
                    )
                }
                let now_ms = file_ctx.clock.now_ms()
                let object_id = build_object_key(now_ms, file_id, orig_name)

                let hasher = @crypto.Sha256State::Sha256State()
                let total_size : Ref[Int64] = { val: 0L, }
                let max_bytes = file_ctx.max_upload_bytes
                let pipe_stream = @http.ByteStream::ByteStream(
                  next_chunk=() => {
                    match part.next_chunk() {
                      None => None
                      Some(chunk) => {
                        if !chunk.is_empty() {
                          total_size.val = total_size.val +
                            chunk.length().to_int64()
                          if total_size.val > max_bytes {
                            raise @http.StreamError::PayloadTooLarge(
                              total_size.val,
                            )
                          }
                          hasher.update(chunk[:])
                        }
                        Some(chunk)
                      }
                    }
                  },
                  cancel=_ => (),
                )
                ignore(
                  store.put_stream(
                    key=object_id,
                    content_type=mime,
                    stream=pipe_stream,
                  ),
                )
                if total_size.val <= 0L {
                  store.delete(key=object_id) catch {
                    _ => ()
                  }
                  raise @common.err_bad_request(
                    "uploaded file must not be empty",
                  )
                }
                let sha256_hex = hasher.finalize_hex()
                let mut db_saved = false
                errdefer (@async.protect_from_cancel(() => {
                  if !db_saved {
                    store.delete(key=object_id) catch {
                      _ => ()
                    }
                  }
                }) catch {
                  _ => ()
                })
                ignore(
                  @orm_query.raw_exec(
                    file_ctx.db,
                    "INSERT INTO sys_file (id, storage_id, object_id, original_filename, size, content_type, sha256, deleted, created_at, updated_at, created_by, updated_by) VALUES (:id, :sid, :oid, :fname, :sz, :ct, :sha, 0, :ts, :ts, :actor, :actor)",
                    params=[
                      ("id", @orm_schema.SqlValue::Int64(file_id)),
                      ("sid", @orm_schema.SqlValue::Text(storage_id)),
                      ("oid", @orm_schema.SqlValue::Text(object_id)),
                      ("fname", @orm_schema.SqlValue::Text(orig_name)),
                      ("sz", @orm_schema.SqlValue::Int64(total_size.val)),
                      ("ct", @orm_schema.SqlValue::Text(mime)),
                      ("sha", @orm_schema.SqlValue::Text(sha256_hex)),
                      ("ts", @orm_schema.SqlValue::Int64(now_ms)),
                      ("actor", @orm_schema.SqlValue::Text(session.subject)),
                    ],
                  ),
                )
                db_saved = true
                uploaded_resp = Some({
                  id: file_id,
                  storage_id,
                  original_filename: orig_name,
                  size: total_size.val,
                  content_type: mime,
                  sha256: sha256_hex,
                  created_at: now_ms,
                  created_by: Some(session.subject),
                })
              } else {
                part.drain() catch {
                  _ => ()
                }
              }
          }
        }
        match uploaded_resp {
          Some(info) => @http.Response::json(info.to_json(), status=201)
          None =>
            raise @common.err_bad_request(
              "multipart request must include a 'file' part",
            )
        }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="system_file_upload",
        summary="Upload a file via streaming multipart/form-data to the active or specified storage instance",
        tags=["system-file"],
        before_handle=[@security.require_permission("system:file:upload")],
      ),
    ),
  )
}
