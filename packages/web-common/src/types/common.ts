/**
 * 64-bit integer serialized as a lossless JSON string (Snowflake IDs, epoch ms, totals).
 */
// eslint-disable-next-line sonarjs/redundant-type-aliases -- semantic alias for lossless 64-bit integer JSON strings
export type Int64String = string

/**
 * Generic key/label option pair for selects, radios, and filter bars.
 */
export interface Option<V = string, L = string> {
  value: V
  label: L
  disabled?: boolean
}

/**
 * Adds `null` to every property of `T` (useful for form state drafts).
 */
export type RecordNullable<T> = {
  [K in keyof T]?: T[K] | null;
}

/**
 * Canonical server-side pagination query parameters matching `PageQuery`.
 */
export interface PageQueryParams {
  pageNum: number
  pageSize: number
}

/**
 * Structural shape matching generated `PageResult<T>` DTOs.
 */
export interface PageResponseLike<T> {
  pageNum: number
  pageSize: number
  totalCount: Int64String | number
  records: readonly T[]
}

/**
 * Normalized pagination metadata safe for UI table components.
 */
export interface PaginationState {
  pageNum: number
  pageSize: number
  totalCount: number
  totalPages: number
  hasPrev: boolean
  hasNext: boolean
}

/**
 * Base shape for hierarchical records with string/numeric IDs.
 */
export interface TreeItemLike {
  id: string | number
  parentId?: string | number | null
}

/**
 * Tree node produced from flat records.
 */
export type TreeNode<T> = T & {
  children: TreeNode<T>[]
}

/**
 * Minimal structural shape of a navigation menu item (compatible with generated `NavMenuItem`).
 */
export interface NavMenuLike {
  id: string | number
  parentId?: string | number | null
  menuType?: string
  menuName?: string
  routePath?: string | null
  permissionCode?: string | null
  icon?: string | null
  sortOrder?: number
  visible?: number | boolean
  isExternal?: number | boolean
  externalUrl?: string | null
  children?: readonly NavMenuLike[]
}
