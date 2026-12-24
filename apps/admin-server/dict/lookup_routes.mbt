///|
fn mount_dict_lookup_routes(
  api : @ciallo.App,
  db : @orm_query.Db,
  require_auth : Bool,
) -> Unit raise @ciallo.AppBuildError {
  // === Tag: lookup ===

  // 17. GET /lookup/dictionaries/by-code/:code
  ignore(
    api.get_typed(
      "/lookup/dictionaries/by-code/:code",
      ctx => {
        let code = validate_trimmed_text(ctx.require_param("code"), "code", 64)
        let q : @common.LookupPageQuery = ctx.query_as()
        let pg = @common.normalize_page(q.page_num, q.page_size)
        let type_rows : Array[@orm_schema.SqlRow] = db.find_all(
          @orm_ast.SelectAst::SelectAst(
            from_table="sys_dict_type",
            soft_delete_col="deleted",
            where_clause=@orm_ast.Expr::And([
              @orm_ast.Expr::Binary(
                left=@orm_ast.Expr::Column(table="sys_dict_type", name="code"),
                op=@orm_ast.BinaryOp::Eq,
                right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Text(code)),
              ),
              @orm_ast.Expr::Binary(
                left=@orm_ast.Expr::Column(table="sys_dict_type", name="status"),
                op=@orm_ast.BinaryOp::Eq,
                right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int32(1)),
              ),
            ]),
            limit=1,
          ),
        )
        if type_rows.is_empty() {
          return @common.PageResult::{
            page_num: pg.page_num,
            page_size: pg.page_size,
            total_count: 0L,
            records: [],
          }
        }
        let dtype = row_to_dict_type(type_rows[0])
        let (_dt, tree) = load_dict_item_tree(db, dtype.id)
        let items = filter_dict_items(
          tree,
          q.keyword,
          None,
          q.parent_id,
          None,
          true,
        ).map(r => r.to_lookup())
        slice_page(items, pg)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="lookup_dict_by_code_page",
        summary="Page effective dictionary options by type code",
        tags=["lookup"],
        security=if require_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=[],
      ).with_query((None : @common.LookupPageQuery?)),
    ),
  )

  // 18. POST /lookup/dictionaries/by-codes (batch lookup by type codes)
  ignore(
    api.post_typed(
      "/lookup/dictionaries/by-codes",
      (_ctx, codes : Array[String]) => {
        if codes.length() > 100 {
          raise @common.err_bad_request("at most 100 dictionary codes allowed")
        }
        let result : Map[String, Json] = Map([])
        let unique_codes : Array[String] = []
        for raw in codes {
          let c = raw.trim().to_owned()
          if !c.is_empty() && !result.contains(c) {
            result[c] = Json::array([])
            unique_codes.push(c)
          }
        }
        if unique_codes.is_empty() {
          return Json::object(result)
        }
        let code_vals = unique_codes.map(c => @orm_schema.SqlValue::Text(c))
        let type_rows : Array[@orm_schema.SqlRow] = db.find_all(
          @orm_ast.SelectAst::SelectAst(
            from_table="sys_dict_type",
            soft_delete_col="deleted",
            where_clause=@orm_ast.Expr::And([
              @orm_ast.Expr::InList(
                expr=@orm_ast.Expr::Column(table="sys_dict_type", name="code"),
                values=code_vals,
                negated=false,
              ),
              @orm_ast.Expr::Binary(
                left=@orm_ast.Expr::Column(table="sys_dict_type", name="status"),
                op=@orm_ast.BinaryOp::Eq,
                right=@orm_ast.Expr::Param(@orm_schema.SqlValue::Int32(1)),
              ),
            ]),
          ),
        )
        for tr in type_rows {
          let dtype = row_to_dict_type(tr)
          let (_dt, tree) = load_dict_item_tree(db, dtype.id)
          let opts : Array[Json] = []
          for r in tree.rows {
            if tree.effective(r.id) {
              opts.push(r.to_lookup().to_json())
            }
          }
          result[dtype.code] = Json::array(opts)
        }
        Json::object(result)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="lookup_dict_by_codes",
        summary="Batch lookup effective dictionary options by type codes",
        tags=["lookup"],
        security=if require_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=[],
      ),
    ),
  )

  // 19. GET /lookup/dictionaries/:type_id
  ignore(
    api.get_typed(
      "/lookup/dictionaries/:type_id",
      ctx => {
        let type_id = @common.parse_id_param(
          ctx.require_param("type_id"),
          field="type_id",
        )
        let q : @common.LookupPageQuery = ctx.query_as()
        let pg = @common.normalize_page(q.page_num, q.page_size)
        let (_dtype, tree) = load_dict_item_tree(db, type_id)
        let items = filter_dict_items(
          tree,
          q.keyword,
          None,
          q.parent_id,
          None,
          true,
        ).map(r => r.to_lookup())
        slice_page(items, pg)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="lookup_dict_by_id_page",
        summary="Page effective dictionary options by type ID",
        tags=["lookup"],
        security=if require_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=[],
      ).with_query((None : @common.LookupPageQuery?)),
    ),
  )

  // 20. POST /lookup/dictionaries/:type_id/resolve
  ignore(
    api.post_typed(
      "/lookup/dictionaries/:type_id/resolve",
      (ctx, req : @common.BatchIdsReq) => {
        let type_id = @common.parse_id_param(
          ctx.require_param("type_id"),
          field="type_id",
        )
        if req.ids.is_empty() || req.ids.length() > 100 {
          raise @common.err_bad_request(
            "ids must contain between 1 and 100 items",
          )
        }
        let wanted : Map[Int64, Bool] = Map([])
        for id in req.ids {
          if id <= 0L {
            raise @common.err_bad_request("all ids must be positive integers")
          }
          wanted[id] = true
        }
        let (_dtype, tree) = load_dict_item_tree(db, type_id)
        let out : Array[DictLookupItem] = []
        for r in tree.rows {
          if wanted.contains(r.id) && tree.effective(r.id) {
            out.push(r.to_lookup())
          }
        }
        out
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="lookup_dict_resolve",
        summary="Batch resolve effective dictionary items by IDs",
        tags=["lookup"],
        security=if require_auth { [@ciallo.bearer_security()] } else { [] },
        before_handle=[],
      ),
    ),
  )
}
