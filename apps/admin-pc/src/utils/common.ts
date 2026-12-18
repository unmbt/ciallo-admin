/** 规范化 CSS 长度：正数（含数字字符串）补 px，非空字符串原样保留，否则返回 fallback。 */
export function normalizeCssLength(value: number | string | undefined, fallback: string): string {
  if (value === undefined)
    return fallback
  const normalized = typeof value === 'string'
    ? value.trim()
    : value
  if (normalized === '')
    return fallback
  const numeric = Number(normalized)
  if (typeof normalized === 'number' || !Number.isNaN(numeric)) {
    return Number.isFinite(numeric) && numeric > 0
      ? `${numeric}px`
      : fallback
  }
  return String(normalized)
}
