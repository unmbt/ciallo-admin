import {
  computed,

  getCurrentScope,
  onScopeDispose,
  ref,

  shallowReadonly,
  shallowRef,
} from 'vue'
import type { ComputedRef, Ref } from 'vue'
import type { AsyncTaskResult, LatestRequestOptions } from '../types/asyncTask'

export interface UseLatestRequestReturn<T, Args extends unknown[]> {
  loading: ComputedRef<boolean>
  error: Readonly<Ref<unknown>>
  failed: ComputedRef<boolean>
  run: (...args: Args) => Promise<AsyncTaskResult<T>>
  cancel: () => void
}

/**
 * Race-safe async request runner using a monotonic generation counter.
 * Only the latest active invocation can update reactive state or trigger callbacks.
 */
export function useLatestRequest<T, Args extends unknown[]>(
  request: (...args: Args) => Promise<T>,
  options: LatestRequestOptions<T> = {},
): UseLatestRequestReturn<T, Args> {
  const loading = ref(options.initialLoading ?? false)
  const error = shallowRef<unknown>(null)
  const failed = ref(false)
  let sequence = 0
  let active = true

  if (getCurrentScope()) {
    onScopeDispose(() => {
      active = false
      sequence += 1
    })
  }

  function cancel(): void {
    sequence += 1
    if (active) {
      loading.value = false
    }
  }

  async function run(...args: Args): Promise<AsyncTaskResult<T>> {
    if (!active)
      return { status: 'stale' }
    const current = ++sequence
    const isCurrent = (): boolean => active && current === sequence

    loading.value = true
    failed.value = false
    error.value = null

    try {
      const data = await request(...args)
      if (!isCurrent())
        return { status: 'stale' }
      options.onSuccess?.(data)
      return { status: 'success', data }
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
      if (isCurrent()) {
        loading.value = false
      }
    }
  }

  return {
    loading: computed(() => loading.value),
    error: shallowReadonly(error),
    failed: computed(() => failed.value),
    run,
    cancel,
  }
}
