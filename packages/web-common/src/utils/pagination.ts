import type {
  PageQueryParams,
  PageResponseLike,
  PaginationState,
} from '../types/common'
import { parseSafeInt } from './format'

export const DEFAULT_PAGE_NUM = 1
export const DEFAULT_PAGE_SIZE = 20
export const MAX_PAGE_SIZE = 200

export interface NormalizePageQueryOptions {
  defaultPageSize?: number
  maxPageSize?: number
}

/**
 * Clamps `pageNum` (>= 1) and `pageSize` (1..maxPageSize) into clean integer pagination query params.
 */
export function normalizePageQuery(
  query: Partial<PageQueryParams> = {},
  options: NormalizePageQueryOptions = {},
): PageQueryParams {
  const maxPageSize = Math.max(1, options.maxPageSize ?? MAX_PAGE_SIZE)
  const defaultPageSize = Math.min(
    maxPageSize,
    Math.max(1, options.defaultPageSize ?? DEFAULT_PAGE_SIZE),
  )
  const rawPageNum = query.pageNum ?? DEFAULT_PAGE_NUM
  const rawPageSize = query.pageSize ?? defaultPageSize

  const pageNum
    = Number.isFinite(rawPageNum) && Math.floor(rawPageNum) >= 1
      ? Math.floor(rawPageNum)
      : DEFAULT_PAGE_NUM
  const pageSize
    = Number.isFinite(rawPageSize) && Math.floor(rawPageSize) >= 1
      ? Math.min(maxPageSize, Math.floor(rawPageSize))
      : defaultPageSize

  return { pageNum, pageSize }
}

/**
 * Safely converts an Int64String or numeric `totalCount` into a non-negative JS integer.
 */
export function parseTotalCount(
  totalCount: string | number | null | undefined,
): number {
  return parseSafeInt(totalCount, 0)
}

/**
 * Computes derived pagination metadata from page number, page size, and total count.
 */
export function computePagination(
  pageNum: number,
  pageSize: number,
  totalCount: string | number,
): PaginationState {
  const normalized = normalizePageQuery({ pageNum, pageSize })
  const total = parseTotalCount(totalCount)
  const totalPages = total === 0
    ? 0
    : Math.ceil(total / normalized.pageSize)

  return {
    pageNum: normalized.pageNum,
    pageSize: normalized.pageSize,
    totalCount: total,
    totalPages,
    hasPrev: normalized.pageNum > 1,
    hasNext: normalized.pageNum < totalPages,
  }
}

/**
 * Normalizes a generated `PageResult<T>` response into records plus safe pagination state.
 */
export function normalizePageResult<T>(
  response: PageResponseLike<T>,
): { records: T[], pagination: PaginationState } {
  return {
    records: [...response.records],
    pagination: computePagination(
      response.pageNum,
      response.pageSize,
      response.totalCount,
    ),
  }
}
