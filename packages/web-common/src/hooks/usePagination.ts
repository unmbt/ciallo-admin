import { computed, ref } from 'vue'
import type { ComputedRef, Ref } from 'vue'
import type {
  PageQueryParams,
  PageResponseLike,
  PaginationState,
} from '../types/common'
import {
  computePagination,
  DEFAULT_PAGE_NUM,
  DEFAULT_PAGE_SIZE,
  MAX_PAGE_SIZE,
  normalizePageQuery,
  parseTotalCount,
} from '../utils/pagination'

export interface UsePaginationOptions {
  initialPageNum?: number
  initialPageSize?: number
  maxPageSize?: number
}

export interface UsePaginationReturn {
  pageNum: Ref<number>
  pageSize: Ref<number>
  totalCount: Ref<number>
  totalPages: ComputedRef<number>
  hasPrev: ComputedRef<boolean>
  hasNext: ComputedRef<boolean>
  state: ComputedRef<PaginationState>
  queryParams: ComputedRef<PageQueryParams>
  setPage: (page: number) => void
  setPageSize: (size: number) => void
  setTotal: (total: string | number) => void
  applyPageResult: <T>(res: PageResponseLike<T>) => T[]
  reset: () => void
}

/**
 * Reactive server-side pagination state synchronized with `PageQuery` and `PageResult<T>`.
 */
export function usePagination(
  options: UsePaginationOptions = {},
): UsePaginationReturn {
  const maxPageSize = Math.max(1, options.maxPageSize ?? MAX_PAGE_SIZE)
  const initial = normalizePageQuery(
    {
      pageNum: options.initialPageNum ?? DEFAULT_PAGE_NUM,
      pageSize: options.initialPageSize ?? DEFAULT_PAGE_SIZE,
    },
    { maxPageSize },
  )

  const pageNum = ref(initial.pageNum)
  const pageSize = ref(initial.pageSize)
  const totalCount = ref(0)

  const state = computed<PaginationState>(() =>
    computePagination(pageNum.value, pageSize.value, totalCount.value),
  )
  const totalPages = computed(() => state.value.totalPages)
  const hasPrev = computed(() => state.value.hasPrev)
  const hasNext = computed(() => state.value.hasNext)
  const queryParams = computed<PageQueryParams>(() => ({
    pageNum: pageNum.value,
    pageSize: pageSize.value,
  }))

  function setPage(page: number): void {
    pageNum.value = normalizePageQuery(
      { pageNum: page, pageSize: pageSize.value },
      { maxPageSize },
    ).pageNum
  }

  function setPageSize(size: number): void {
    const normalized = normalizePageQuery(
      { pageNum: DEFAULT_PAGE_NUM, pageSize: size },
      { maxPageSize },
    )
    pageSize.value = normalized.pageSize
    pageNum.value = DEFAULT_PAGE_NUM
  }

  function setTotal(total: string | number): void {
    totalCount.value = parseTotalCount(total)
  }

  function applyPageResult<T>(res: PageResponseLike<T>): T[] {
    const normalized = normalizePageQuery(
      { pageNum: res.pageNum, pageSize: res.pageSize },
      { maxPageSize },
    )
    pageNum.value = normalized.pageNum
    pageSize.value = normalized.pageSize
    totalCount.value = parseTotalCount(res.totalCount)
    return [...res.records]
  }

  function reset(): void {
    pageNum.value = initial.pageNum
    pageSize.value = initial.pageSize
    totalCount.value = 0
  }

  return {
    pageNum,
    pageSize,
    totalCount,
    totalPages,
    hasPrev,
    hasNext,
    state,
    queryParams,
    setPage,
    setPageSize,
    setTotal,
    applyPageResult,
    reset,
  }
}
