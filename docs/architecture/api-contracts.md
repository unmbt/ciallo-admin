# API 契约

## 1. 传输协议与风格

- **基础前缀**：业务 API 挂载于 `/api/v1`；探活与指标挂载于根路径 `/healthz`、`/readyz`、`/metrics`；文档位于 `/openapi.json` 与 `/docs`。
- **原生 REST**：成功响应直接返回资源 DTO 或分页对象，不包装 `{ code, message, data }` 外壳；无响应体操作返回 `204 No Content`。
- **错误格式**：统一返回 RFC 9457 `ProblemDetails`（`application/problem+json`），包含 `status`、`code`、`detail`、`traceId`、`instance` 及可选字段级 `errors`。
- **命名约定**：MoonBit DTO 使用 `snake_case`，线格式通过 `#ciallo.serde(rename_all="camelCase")` 自动映射为 `camelCase`；`Int64` 主键序列化为 `Int64String`。

## 2. 认证与公开路由

- 鉴权方式：HTTP Bearer Token（`Authorization: Bearer <token>`），由 `TokenSessionBundle` 校验并注入 `token_session_key`。
- 公开路由（除显式 `PUBLIC` 的动态代理端点外）：
  - `GET /healthz`、`GET /readyz`、`GET /metrics`
  - `GET /api/v1/system/info`
  - `POST /api/v1/auth/login`
- 二级验证：敏感写操作缺少一次性安全令牌时返回 `403`（`code: "SAFE_AUTH_REQUIRED"`），前端 `api-client` 通过 `onSafeAuthRequired` 完成校验后自动重放一次。

## 3. 常用状态码约定

| 状态码 | 含义 |
| :---: | :--- |
| `200` / `201` / `204` | 成功 / 创建成功 / 无内容成功 |
| `206` / `304` / `416` | 文件 Range 分片响应 / 缓存命中 / 范围不可满足 |
| `400` | 请求格式错误或业务前置条件不满足 |
| `401` | 未认证或令牌失效 |
| `403` | 无权限或缺少 `SAFE_AUTH_REQUIRED` 二级验证 |
| `404` | 资源不存在 |
| `409` | 唯一约束冲突、引用存在或 `REPEAT_SUBMIT` 重复提交 |
| `422` | Schema 校验失败或非法路径/查询 ID（`parse_id_param`） |
| `503` | 上游依赖不可用或 `job-server` 内部令牌未配置（fail-closed） |

## 4. 单一数据源与客户端生成

- OpenAPI 快照位于 `apps/admin-server/openapi.json`。
- 前端客户端由 `ciallo-gen eden --target ts --with-runtime` 生成至 `packages/api-client/src/generated/admin.client.ts`，通过 `pnpm gen` 更新、`pnpm gen:check` 校验防漂移。
