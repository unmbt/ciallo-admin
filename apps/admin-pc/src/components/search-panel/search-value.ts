/**
 * 检索条件值工具：克隆与比较只服务检索状态（`useSearchState`）与请求参数，
 * 与检索区同源维护，不并入 `@/utils`（避免单点逻辑把 storage 等副作用模块拉进组件依赖图）。
 */

/** Copy form values without JSON coercion or references back into a Vue model. */
export function cloneSearchValue<T>(value: T): T {
  const seen = new WeakMap<object, unknown>()
  function copy(input: unknown): unknown {
    if (input === null || typeof input !== 'object')
      return input
    const raw = toRaw(input)
    if (seen.has(raw))
      return seen.get(raw)
    if (raw instanceof Date)
      return new Date(raw.getTime())
    const output: Record<string, unknown> | unknown[] = Array.isArray(raw)
      ? []
      : {}
    seen.set(raw, output)
    for (const key of Object.keys(raw)) {
      Object.defineProperty(output, key, {
        value: copy((raw as Record<string, unknown>)[key]),
        enumerable: true,
        writable: true,
        configurable: true,
      })
    }
    return output
  }
  return copy(value) as T
}

/** Equality is only used to suppress controlled-model echo loops. */
export function equalSearchValue(left: unknown, right: unknown): boolean {
  const seen = new WeakMap<object, object>()
  function equal(a: unknown, b: unknown): boolean {
    if (Object.is(a, b))
      return true
    if (a === null || b === null || typeof a !== 'object' || typeof b !== 'object')
      return false
    if (a instanceof Date || b instanceof Date)
      return a instanceof Date && b instanceof Date && Object.is(a.getTime(), b.getTime())
    if (Array.isArray(a) !== Array.isArray(b))
      return false
    if (seen.has(a))
      return seen.get(a) === b
    seen.set(a, b)
    const keys = Object.keys(a)
    return keys.length === Object.keys(b).length && keys.every(key =>
      Object.hasOwn(b, key) && equal((a as Record<string, unknown>)[key], (b as Record<string, unknown>)[key]),
    )
  }
  return equal(left, right)
}
