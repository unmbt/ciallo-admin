/**
 * 大小写不敏感实体字段读取工具。
 *
 * 后端 `/data/find/*` 常返回大写列名，`/data/findEntity/*` 常返回小写实体属性，
 * 统一在工具层做兼容读取与安全类型归一化，避免业务组件散落强转与数字/字符串误判。
 */

export function readEntityField(source: object | null | undefined, key: string): unknown {
  if (!source)
    return undefined
  const record = source as Record<string, unknown>
  if (record[key] !== undefined)
    return record[key]
  const lower = key.toLowerCase()
  if (record[lower] !== undefined)
    return record[lower]
  const upper = key.toUpperCase()
  return record[upper]
}

export function readEntityString(
  source: object | null | undefined,
  key: string,
  fallback = '',
): string {
  const value = readEntityField(source, key)
  if (value === null || value === undefined || value === '')
    return fallback
  return String(value)
}

export function readEntityNullableString(
  source: object | null | undefined,
  key: string,
): string | null {
  const value = readEntityField(source, key)
  if (value === null || value === undefined || value === '')
    return null
  return String(value)
}

export function readEntityNumber(
  source: object | null | undefined,
  key: string,
  fallback: number | null = null,
): number | null {
  const value = readEntityField(source, key)
  if (value === null || value === undefined || value === '')
    return fallback
  const num = Number(value)
  return Number.isFinite(num)
    ? num
    : fallback
}

export function readEntityFlag(
  source: object | null | undefined,
  key: string,
  defaultFlag: '0' | '1' = '1',
): '0' | '1' {
  const value = readEntityField(source, key)
  if (value === null || value === undefined || value === '')
    return defaultFlag
  const normalized = String(value)
  if (normalized === '0')
    return '0'
  if (normalized === '1')
    return '1'
  return defaultFlag
}

/**
 * 将后端大写/混合大小写实体键名归一化为规范小写（支持指定 camelCase 别名映射），
 * 仅在目标规范键不存在或为 undefined 时回填，不覆盖已有规范字段，用于 API 边界收口。
 */
export function normalizeEntityRecord<T extends object>(
  source: T | null | undefined,
  keyAliases?: Readonly<Record<string, string>>,
): T {
  if (!source || typeof source !== 'object' || Array.isArray(source))
    return source as T
  const result: Record<string, unknown> = {}
  const entries = Object.entries(source as Record<string, unknown>)
  // 先拷贝已规范的小写/camelCase 字段，再用大写列兜底
  for (const [key, value] of entries) {
    const lower = key.toLowerCase()
    const targetKey = keyAliases?.[lower] ?? lower
    if (key === targetKey || result[targetKey] === undefined)
      result[targetKey] = value
  }
  return result as T
}

/** 批量归一化列表中的实体键名 */
export function normalizeEntityList<T extends object>(
  list: readonly T[] | null | undefined,
  keyAliases?: Readonly<Record<string, string>>,
): T[] {
  if (!Array.isArray(list))
    return []
  return list.map(item => normalizeEntityRecord(item, keyAliases))
}

/** 归一化 `/system/data/multi` 返回的多数据块中的 `data` 数组字段键名 */
export function normalizeMultiDataBlocks<T extends object>(
  multi: T | null | undefined,
  keyAliases?: Readonly<Record<string, string>>,
): T {
  if (!multi || typeof multi !== 'object' || Array.isArray(multi))
    return multi as unknown as T
  const result: Record<string, unknown> = {}
  for (const [blockKey, blockValue] of Object.entries(multi as Record<string, unknown>)) {
    if (blockValue && typeof blockValue === 'object' && 'data' in blockValue && Array.isArray((blockValue as { data?: unknown }).data)) {
      result[blockKey] = {
        ...(blockValue as Record<string, unknown>),
        data: normalizeEntityList((blockValue as { data: object[] }).data, keyAliases),
      }
    }
    else {
      result[blockKey] = blockValue
    }
  }
  return result as T
}
