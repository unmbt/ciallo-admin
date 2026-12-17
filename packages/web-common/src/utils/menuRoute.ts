import type { NavMenuLike } from '../types/common'
import { permits } from './permission'

export type RouteQueryValue
  = | string
    | null
    | undefined
    | readonly (string | null | undefined)[]

export type RouteQueryRecord = Record<string, RouteQueryValue>

/**
 * Normalizes a route path by removing trailing slashes (preserving `"/"`)
 * and ensuring a leading `"/"`.
 */
export function normalizePath(path: string): string {
  const trimmed = path.trim()
  if (trimmed.length === 0)
    return '/'
  const prefixed = trimmed.startsWith('/')
    ? trimmed
    : `/${trimmed}`
  let end = prefixed.length
  while (end > 1 && prefixed[end - 1] === '/') {
    end -= 1
  }
  return prefixed.slice(0, end) || '/'
}

function serializeQueryRecord(query: RouteQueryRecord): string {
  const parts: string[] = []
  const keys = Object.keys(query).sort()
  for (const key of keys) {
    const raw = query[key]
    if (raw === undefined)
      continue
    const values = Array.isArray(raw)
      ? raw
      : [raw]
    for (const value of values) {
      if (value === undefined)
        continue
      if (value === null) {
        parts.push(encodeURIComponent(key))
      }
      else {
        parts.push(`${encodeURIComponent(key)}=${encodeURIComponent(value)}`)
      }
    }
  }
  return parts.join('&')
}

function parseRawQuery(search: string): RouteQueryRecord {
  const result: Record<string, (string | null)[]> = {}
  if (!search)
    return result
  for (const segment of search.split('&')) {
    if (!segment)
      continue
    const eqIndex = segment.indexOf('=')
    if (eqIndex < 0) {
      const key = decodeURIComponent(segment.replace(/\+/g, ' '))
      const bucket = result[key] ?? []
      bucket.push(null)
      result[key] = bucket
    }
    else {
      const key = decodeURIComponent(segment.slice(0, eqIndex).replace(/\+/g, ' '))
      const val = decodeURIComponent(segment.slice(eqIndex + 1).replace(/\+/g, ' '))
      const bucket = result[key] ?? []
      bucket.push(val)
      result[key] = bucket
    }
  }
  const normalized: RouteQueryRecord = {}
  for (const [key, values] of Object.entries(result)) {
    normalized[key] = values.length === 1
      ? values[0]
      : values
  }
  return normalized
}

/**
 * Canonicalizes a menu location string (path + sorted query, stripping `#hash` anchor).
 * Preserves the distinction between `?flag` (`null`) and `?flag=` (`""`).
 */
export function normalizeMenuLocation(location: string): string {
  const withoutHash = location.split('#', 1)[0] ?? ''
  const queryIndex = withoutHash.indexOf('?')
  if (queryIndex < 0) {
    return normalizePath(withoutHash)
  }
  const path = normalizePath(withoutHash.slice(0, queryIndex))
  const search = serializeQueryRecord(
    parseRawQuery(withoutHash.slice(queryIndex + 1)),
  )
  return search
    ? `${path}?${search}`
    : path
}

/**
 * Computes a canonical route key from a route's path and parsed query object.
 */
export function getRouteKey(route: {
  path: string
  query?: RouteQueryRecord
}): string {
  const path = normalizePath(route.path)
  const search = route.query
    ? serializeQueryRecord(route.query)
    : ''
  return search
    ? `${path}?${search}`
    : path
}

/**
 * Produces a stable navigation key for a menu item:
 * internal routes use their normalized location; external links and directories use `menu-<id>`.
 */
export function getNavMenuKey(
  menu: Pick<NavMenuLike, 'id' | 'routePath' | 'isExternal'>,
): string {
  const isExternal = menu.isExternal === 1 || menu.isExternal === true
  if (menu.routePath && !isExternal) {
    return normalizeMenuLocation(menu.routePath)
  }
  return `menu-${String(menu.id)}`
}

/**
 * Collects all normalized internal route locations (and bare paths) from a nav menu tree.
 */
export function collectMenuRouteKeys(menus: readonly NavMenuLike[]): Set<string> {
  const keys = new Set<string>()
  const visit = (nodes: readonly NavMenuLike[]): void => {
    for (const node of nodes) {
      const isExternal = node.isExternal === 1 || node.isExternal === true
      if (node.routePath && !isExternal) {
        const normalized = normalizeMenuLocation(node.routePath)
        keys.add(normalized)
      }
      if (node.children && node.children.length > 0) {
        visit(node.children)
      }
    }
  }
  visit(menus)
  return keys
}

export interface RoutePermissionCheckOptions {
  path: string
  query?: RouteQueryRecord
  requiredPermissions?: string | readonly string[] | null
  grantedPermissions?: readonly string[]
  navMenus?: readonly NavMenuLike[]
  isSuperAdmin?: boolean
  /** When `true`, all `requiredPermissions` must match; default `false` (any). */
  requireAll?: boolean
}

/**
 * Evaluates whether the current user is allowed to navigate to a route.
 * Checks super-admin bypass, explicit route permission codes, and/or authorized `navMenus`.
 */
export function isRoutePermitted(options: RoutePermissionCheckOptions): boolean {
  if (options.isSuperAdmin)
    return true

  if (options.requiredPermissions !== undefined && options.requiredPermissions !== null) {
    const ok = permits(
      options.grantedPermissions ?? [],
      options.requiredPermissions,
      false,
      options.requireAll ?? false,
    )
    if (!ok)
      return false
  }

  if (options.navMenus && options.navMenus.length > 0) {
    const allowedKeys = collectMenuRouteKeys(options.navMenus)
    const fullKey = getRouteKey({ path: options.path, query: options.query })
    const barePath = normalizePath(options.path)
    return allowedKeys.has(fullKey) || allowedKeys.has(barePath)
  }

  return true
}
