# ADR-0001: 原生 REST + RFC 9457 协议、Eden TS 零手写类型与双目标运行

- **状态**：Accepted
- **日期**：2026-12-18

## 1. 背景

参照工程 `demo` 使用 `{ code, message, data }` 统一包装壳与手写前端类型，但在 `ciallo` 体系中，`Schema` → OpenAPI → Eden TS 客户端可自动打通前后端契约，且 HTTP 状态码与 RFC 9457 `ProblemDetails` 已能完整表达成功与错误语义。

## 2. 决策

1. **原生 REST + RFC 9457**：成功响应直接返回 DTO 或分页对象，无响应体返回 `204 No Content`；错误统一返回 `application/problem+json`（`ProblemDetails`），不引入外层包装壳。
2. **契约单一数据源**：MoonBit DTO 使用 `snake_case` + `#ciallo.schema` + `#ciallo.serde(rename_all="camelCase")`；前端严禁手写接口类型，统一经 `ciallo-gen eden --target ts --with-runtime` 生成并受 `pnpm gen:check` 门禁保护。
3. **Native + Node.js/Bun 双目标**：`admin-server`、`job-server` 与 `server-common` 声明 `supported_targets = "-all+native+js"`，共享 `bootstrap_*_server` 组装逻辑，仅在 `cmd/{native,node}/main.mbt` 接入对应适配器与 `read_process_env` / `read_optional_text_file`。

## 3. 后果

- 减少前后端重复 DTO 维护与包装拆箱样板；
- 所有后端依赖与代码必须同时通过 `native` 与 `js` 两个目标的 `--deny-warn` 与单测检查。
