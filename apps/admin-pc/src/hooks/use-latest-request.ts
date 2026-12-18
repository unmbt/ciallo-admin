import { captureRequest, notifyRequestError } from '@/utils'
import type { RequestFeedbackOptions } from '@/types/request-feedback'
import type { ComputedRef, ShallowRef } from 'vue'
import type { AsyncTaskResult, LatestRequestBaseOptions, LatestRequestOptions } from '../types/async-task'

export interface LatestRequestReturn<T, Args extends unknown[]> {
  readonly data: Readonly<ShallowRef<T>>
  readonly loading: ComputedRef<boolean>
  readonly error: Readonly<ShallowRef<unknown>>
  readonly failed: ComputedRef<boolean>
  run: (...args: Args) => Promise<AsyncTaskResult<T>>
  reload: () => Promise<AsyncTaskResult<T> | undefined>
  reset: () => void
}

function resolveInitialData<T>(initialData: T | (() => T) | undefined): T | undefined {
  return typeof initialData === 'function'
    ? (initialData as () => T)()
    : initialData
}

function isSameArgs(prev: readonly unknown[] | null | undefined, next: readonly unknown[] | null | undefined): boolean {
  if (prev === next)
    return true
  if (!prev || !next || prev.length !== next.length)
    return false
  for (let i = 0; i < prev.length; i++) {
    if (!Object.is(prev[i], next[i]))
      return false
  }
  return true
}

/** 详情/候选查询：仅最新请求可更新状态，销毁后忽略回调；必须在 setup 或 effectScope 中调用。 */
export function useBaseLatestRequest<T, Args extends unknown[]>(
  request: (...args: Args) => Promise<T>,
  options: LatestRequestOptions<T, Args> & { initialData: T | (() => T) },
): LatestRequestReturn<T, Args>
export function useBaseLatestRequest<T, Args extends unknown[]>(
  request: (...args: Args) => Promise<T>,
  options?: LatestRequestOptions<T, Args>,
): LatestRequestReturn<T | undefined, Args>
export function useBaseLatestRequest<T, Args extends unknown[]>(
  request: (...args: Args) => Promise<T>,
  options: LatestRequestBaseOptions<T, Args> = {},
): LatestRequestReturn<T | undefined, Args> {
  const hasInitialData = Object.hasOwn(options, 'initialData')
  const data = shallowRef<T | undefined>(hasInitialData
    ? resolveInitialData(options.initialData)
    : undefined)
  const loading = ref(options.initialLoading ?? false)
  const error = shallowRef<unknown>(null)
  const failed = ref(false)
  let sequence = 0
  let active = true
  let lastArgs: Args | undefined
  let hasRun = false

  onScopeDispose(() => {
    active = false
    sequence++
  })

  async function run(...args: Args): Promise<AsyncTaskResult<T>> {
    if (!active)
      return { status: 'stale' }
    lastArgs = args
    hasRun = true
    const current = ++sequence
    const isCurrent = () => active && current === sequence
    loading.value = true
    failed.value = false
    error.value = null
    try {
      const result = await request(...args)
      if (!isCurrent())
        return { status: 'stale' }
      data.value = result
      options.onSuccess?.(result)
      return { status: 'success', data: result }
    }
    catch (cause) {
      if (!isCurrent())
        return { status: 'stale' }
      failed.value = true
      error.value = cause
      options.onError?.(cause)
      return { status: 'error', error: cause }
    }
    finally {
      if (isCurrent())
        loading.value = false
    }
  }

  function reset() {
    sequence++
    data.value = hasInitialData
      ? resolveInitialData(options.initialData)
      : undefined
    loading.value = false
    failed.value = false
    error.value = null
    options.onReset?.()
  }

  async function reload(): Promise<AsyncTaskResult<T> | undefined> {
    if (options.params) {
      const next = options.params()
      if (!next)
        return undefined
      return run(...next)
    }
    if (hasRun && lastArgs)
      return run(...lastArgs)
    return run(...([] as unknown as Args))
  }

  if (options.params) {
    const getParams = options.params
    let initialized = false
    let prevParams: Args | null | undefined

    const triggerByParams = (next: Args | null | undefined) => {
      if (initialized && isSameArgs(prevParams, next))
        return
      initialized = true
      prevParams = next
        ? ([...next] as Args)
        : next
      reset()
      if (next)
        void run(...next)
    }

    const shouldImmediate = options.immediate ?? true
    if (shouldImmediate && getCurrentInstance()) {
      watch(getParams, (next) => {
        if (initialized)
          triggerByParams(next)
      })
      onMounted(() => {
        triggerByParams(getParams())
      })
    }
    else {
      watch(getParams, triggerByParams, { immediate: shouldImmediate })
    }
  }
  else if (options.immediate) {
    if (getCurrentInstance()) {
      onMounted(() => {
        void run(...([] as unknown as Args))
      })
    }
    else {
      void run(...([] as unknown as Args))
    }
  }

  return {
    data: shallowReadonly(data),
    loading: computed(() => loading.value),
    error: shallowReadonly(error),
    failed: computed(() => failed.value),
    run,
    reload,
    reset,
  }
}

type PublicLatestRequestOptions<T, Args extends unknown[]>
  = Omit<LatestRequestOptions<T, Args>, 'onError'> & RequestFeedbackOptions

/** 查询默认显示 Notification，并忽略过期响应与卸载后的回调。 */
export function useLatestRequest<T, Args extends unknown[]>(
  request: (...args: Args) => Promise<T>,
  options: PublicLatestRequestOptions<T, Args> & { initialData: T | (() => T) },
): LatestRequestReturn<T, Args>
export function useLatestRequest<T, Args extends unknown[]>(
  request: (...args: Args) => Promise<T>,
  options?: PublicLatestRequestOptions<T, Args>,
): LatestRequestReturn<T | undefined, Args>
export function useLatestRequest<T, Args extends unknown[]>(
  request: (...args: Args) => Promise<T>,
  options: Omit<LatestRequestBaseOptions<T, Args>, 'onError'> & RequestFeedbackOptions = {},
): LatestRequestReturn<T | undefined, Args> {
  const { onError, ...rest } = options
  return useBaseLatestRequest(
    (...args: Args) => captureRequest(() => request(...args)),
    {
      ...rest,
      onError: onError === false
        ? undefined
        : onError ?? notifyRequestError,
    } as LatestRequestOptions<T, Args>,
  )
}
