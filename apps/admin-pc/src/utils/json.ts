/**
 * 安全 JSON 编解码与格式化工具
 *
 * 统一处理接口配置、规则参数、数据结构 schema 与接口调试中的 JSON 解析、序列化及类型守卫，
 * 避免各模块重复书写 `try/catch` 与 plain object 判别逻辑。
 */

/** 判断值是否为非数组普通键值对象 */
export function isPlainRecord(value: unknown): value is Record<string, unknown> {
  return Boolean(value) && typeof value === 'object' && !Array.isArray(value)
}

/** 安全解析 JSON 文本；空串或解析失败返回 undefined */
export function safeParseJson(raw: string | null | undefined): unknown {
  const trimmed = raw?.trim()
  if (!trimmed)
    return undefined
  try {
    return JSON.parse(trimmed) as unknown
  }
  catch {
    return undefined
  }
}

/** 安全解析 JSON 对象；非普通对象或解析失败返回 null */
export function safeParseJsonObject(raw: string | null | undefined): Record<string, unknown> | null {
  const parsed = safeParseJson(raw)
  return isPlainRecord(parsed)
    ? parsed
    : null
}

/** 安全序列化为 JSON 文本；遇到 undefined / 循环引用 / BigInt 时降级为字符串 */
export function safeStringifyJson(value: unknown, space = 2): string {
  try {
    return JSON.stringify(value, null, space) ?? ''
  }
  catch {
    return String(value ?? '')
  }
}

/** 格式化 JSON 文本；空串返回空串，非法 JSON 返回 null */
export function formatJsonText(raw: string, space = 2): string | null {
  const trimmed = raw.trim()
  if (!trimmed)
    return ''
  try {
    const parsed = JSON.parse(trimmed) as unknown
    return JSON.stringify(parsed, null, space) ?? ''
  }
  catch {
    return null
  }
}
