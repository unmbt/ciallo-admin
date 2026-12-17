/**
 * Checks whether a single required permission code is matched by any granted permission.
 * Supports exact matches, `*`, `*:*:*`, `*:*`, and prefix wildcards (`system:user:*`).
 */
export function matchPermission(
  granted: readonly string[],
  required: string,
): boolean {
  const target = required.trim()
  if (!target)
    return false
  return granted.some((raw) => {
    const pattern = raw.trim()
    if (!pattern)
      return false
    if (pattern === target || pattern === '*' || pattern === '*:*:*') {
      return true
    }
    if (pattern === '*:*') {
      return target.includes(':')
    }
    if (pattern.length > 2 && pattern.endsWith(':*')) {
      const prefix = pattern.slice(0, -1)
      return target.length > prefix.length && target.startsWith(prefix)
    }
    return false
  })
}

/**
 * Checks whether the granted permission list satisfies required permission(s).
 * - If `superAdmin` is true or granted includes `*` / `*:*:*`, returns true.
 * - If `required` is null/undefined/empty, returns true.
 * - When `all` is true, every required permission must match; otherwise any single match suffices.
 */
export function permits(
  granted: readonly string[] = [],
  required?: string | readonly string[] | null,
  superAdmin = false,
  all = false,
): boolean {
  if (superAdmin)
    return true
  const list = granted.map(p => p.trim()).filter(p => p.length > 0)
  if (list.includes('*') || list.includes('*:*:*')) {
    return true
  }
  if (required === undefined || required === null) {
    return true
  }
  const values = (typeof required === 'string'
    ? [required]
    : required)
    .map(v => v.trim())
    .filter(v => v.length > 0)
  if (values.length === 0) {
    return true
  }
  return all
    ? values.every(value => matchPermission(list, value))
    : values.some(value => matchPermission(list, value))
}
