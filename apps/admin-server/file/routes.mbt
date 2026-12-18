///|
/// Mounts all Storage Instance (`/system/files/storages*`) and Unified File (`/system/files*`)
/// OpenAPI routes onto `api`.
pub fn mount_file_routes(
  api : @ciallo.App,
  file_ctx : FileContext,
) -> Unit raise @ciallo.AppBuildError {
  ignore(
    api.guard_group(
      bearer_auth=true,
      before_handle=[@security.require_authenticated()],
      api => {
        mount_storage_and_upload_routes(api, file_ctx)

        // POST /system/files/batch
        ignore(
          api.post_typed(
            "/system/files/batch",
            (_ctx, req : @common.BatchIdsReq) => {
              if req.ids.length() > 100 {
                raise @common.err_bad_request(
                  "batch ids cannot exceed 100 items",
                )
              }
              let seen : Map[Int64, Bool] = Map([])
              let out : Array[FileInfoResp] = []
              for id in req.ids {
                if id <= 0L {
                  raise @common.err_bad_request("file id must be positive")
                }
                if seen.contains(id) {
                  raise @common.err_bad_request("duplicate file id: \{id}")
                }
                seen[id] = true
                match load_file_record(file_ctx.db, id) {
                  Some(r) => out.push(r.to_resp())
                  None => raise @common.err_not_found("file \{id} not found")
                }
              }
              out
            },
            options=@ciallo.RouteOptions::RouteOptions(
              operation_id="system_file_batch",
              summary="Batch query file metadata by IDs",
              tags=["system-file"],
              bearer_auth=true,
              before_handle=[@security.require_authenticated()],
            ),
          ),
        )

        // GET /system/files
        ignore(
          api.get_typed(
            "/system/files",
            ctx => {
              let q : FilePageQuery = ctx.query_as()
              let pg = @common.normalize_page(q.page_num, q.page_size)
              let mut where_clause : @orm_ast.Expr? = None
              match @orm_ast.like_contains(q.keyword) {
                Some(pat) => {
                  let cond = @orm_ast.Expr::Or([
                    @orm_ast.Expr::Binary(
                      left=@orm_ast.Expr::Column(
                        table="sys_file",
                        name="original_filename",
                      ),
                      op=@orm_ast.BinaryOp::ILike,
                      right=@orm_ast.Expr::Param(
                        @orm_schema.SqlValue::Text(pat),
                      ),
                    ),
                    @orm_ast.Expr::Binary(
                      left=@orm_ast.Expr::Column(
                        table="sys_file",
                        name="sha256",
                      ),
                      op=@orm_ast.BinaryOp::ILike,
                      right=@orm_ast.Expr::Param(
                        @orm_schema.SqlValue::Text(pat),
                      ),
                    ),
                    @orm_ast.Expr::Binary(
                      left=@orm_ast.Expr::Column(
                        table="sys_file",
                        name="content_type",
                      ),
                      op=@orm_ast.BinaryOp::ILike,
                      right=@orm_ast.Expr::Param(
                        @orm_schema.SqlValue::Text(pat),
                      ),
                    ),
                  ])
                  where_clause = Some(@common.and_expr(where_clause, cond))
                }
                None => ()
              }
              match q.storage_id {
                Some(sid) if !sid.trim().is_empty() => {
                  let cond = @orm_ast.Expr::Binary(
                    left=@orm_ast.Expr::Column(
                      table="sys_file",
                      name="storage_id",
                    ),
                    op=@orm_ast.BinaryOp::Eq,
                    right=@orm_ast.Expr::Param(
                      @orm_schema.SqlValue::Text(sid.trim().to_owned()),
                    ),
                  )
                  where_clause = Some(@common.and_expr(where_clause, cond))
                }
                _ => ()
              }
              let page : @schema.Page[@orm_schema.SqlRow] = file_ctx.db.find_page(
                @orm_ast.SelectAst::SelectAst(
                  from_table="sys_file",
                  soft_delete_col="deleted",
                  where_clause?,
                  order_by=[
                    @orm_ast.OrderBy::{
                      expr: @orm_ast.Expr::Column(
                        table="sys_file",
                        name="created_at",
                      ),
                      dir: @orm_ast.SortDir::Desc,
                    },
                    @orm_ast.OrderBy::{
                      expr: @orm_ast.Expr::Column(table="sys_file", name="id"),
                      dir: @orm_ast.SortDir::Desc,
                    },
                  ],
                ),
                page=pg.page_num,
                page_size=pg.page_size,
              )
              let records : Array[FileInfoResp] = []
              for row in page.items {
                records.push(row_to_file_record(row).to_resp())
              }
              @common.PageResult::{
                page_num: pg.page_num,
                page_size: pg.page_size,
                total_count: page.total,
                records,
              }
            },
            options=@ciallo.RouteOptions::RouteOptions(
              operation_id="system_file_page",
              summary="List uploaded files with pagination and filters",
              tags=["system-file"],
              bearer_auth=true,
              before_handle=[@security.require_permission("system:file:query")],
            ).with_query((None : FilePageQuery?)),
          ),
        )

        // GET /system/files/:id/preview
        ignore(
          api.get(
            "/system/files/:id/preview",
            ctx => handle_stream_file(ctx, file_ctx, force_attachment=false),
            options=@ciallo.RouteOptions::RouteOptions(
              operation_id="system_file_preview",
              summary="Stream inline file preview with RFC 9110 Range (206/416) and ETag (304) support",
              tags=["system-file"],
              bearer_auth=true,
              before_handle=[@security.require_authenticated()],
            ),
          ),
        )

        // GET /system/files/:id/download
        ignore(
          api.get(
            "/system/files/:id/download",
            ctx => handle_stream_file(ctx, file_ctx, force_attachment=true),
            options=@ciallo.RouteOptions::RouteOptions(
              operation_id="system_file_download",
              summary="Stream file attachment download with RFC 9110 Range (206/416) and ETag (304) support",
              tags=["system-file"],
              bearer_auth=true,
              before_handle=[@security.require_authenticated()],
            ),
          ),
        )

        // GET /system/files/:id
        ignore(
          api.get_typed(
            "/system/files/:id",
            ctx => {
              let file_id = @common.parse_id_param(
                ctx.param("id").unwrap_or(""),
              )
              match load_file_record(file_ctx.db, file_id) {
                Some(r) => r.to_resp()
                None => raise @common.err_not_found("file not found")
              }
            },
            options=@ciallo.RouteOptions::RouteOptions(
              operation_id="system_file_get",
              summary="Get file metadata by ID",
              tags=["system-file"],
              bearer_auth=true,
              before_handle=[@security.require_authenticated()],
            ),
          ),
        )

        // DELETE /system/files/:id
        ignore(
          api.delete_no_content(
            "/system/files/:id",
            ctx => {
              let session = ctx.require(@security.token_session_key)
              let file_id = @common.parse_id_param(
                ctx.param("id").unwrap_or(""),
              )
              let row = match load_file_record(file_ctx.db, file_id) {
                Some(r) => r
                None => raise @common.err_not_found("file not found")
              }
              let actor_db = @common.db_with_actor(
                file_ctx.db,
                session.subject,
                now_ms=file_ctx.clock.now_ms(),
              )
              ignore(
                actor_db.delete(
                  @orm_ast.DeleteAst::DeleteAst(
                    table="sys_file",
                    soft_delete_col="deleted",
                    where_clause=@orm_ast.col("id").eq(file_id),
                  ),
                ),
              )
              let store = file_ctx.storage.resolve_store(row.storage_id)
              store.delete(key=row.object_id) catch {
                _ => ()
              }
            },
            options=@ciallo.RouteOptions::RouteOptions(
              operation_id="system_file_delete",
              summary="Soft-delete a file record and remove its underlying blob from its recorded storage instance",
              tags=["system-file"],
              bearer_auth=true,
              before_handle=[@security.require_permission("system:file:delete")],
            ),
          ),
        )
      },
    ),
  )
}
