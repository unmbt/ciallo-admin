import {
  computed,

  getCurrentScope,
  onScopeDispose,
  ref,

  shallowReadonly,
  shallowRef,
} from 'vue'
import type { ComputedRef, Ref } from 'vue'
import type { SubmitOptions, SubmitResult } from '../types/asyncTask'

export interface UseSubmitReturn<T, Args extends unknown[]> {
  busy: ComputedRef<boolean>
  error: Readonly<Ref<unknown>>
  failed: ComputedRef<boolean>
  submit: (...args: Args) => Promise<SubmitResult<T>>
  canClose: () => boolean
}

/**
 * Single-flight async submit guard: prevents double submission from validation through completion,
 * preserves user input on failure, and ignores stale callbacks after scope disposal.
 */
export function useSubmit<T, Args extends unknown[]>(
  request: (...args: Args) => Promise<T>,
  options: SubmitOptions<T> = {},
): UseSubmitReturn<T, Args> {
  const busy = ref(false)
  const error = shallowRef<unknown>(null)
  const failed = ref(false)
  let active = true

  if (getCurrentScope()) {
    onScopeDispose(() => {
      active = false
    })
  }

  async function submit(...args: Args): Promise<SubmitResult<T>> {
    if (!active)
      return { status: 'stale' }
    if (busy.value)
      return { status: 'busy' }

    busy.value = true
    failed.value = false
    error.value = null

    try {
      if (options.validate) {
        try {
          if ((await options.validate()) === false) {
            return { status: 'invalid' }
          }
        }
        catch {
          return { status: 'invalid' }
        }
      }
      if (!active)
        return { status: 'stale' }

      const data = await request(...args)
      if (!active)
        return { status: 'stale' }

      options.onSuccess?.(data)
      return { status: 'success', data }
    }
    catch (cause) {
      if (!active)
        return { status: 'stale' }
      failed.value = true
      error.value = cause
      options.onError?.(cause)
      return { status: 'error', error: cause }
    }
    finally {
      if (active) {
        busy.value = false
      }
    }
  }

  return {
    busy: computed(() => busy.value),
    error: shallowReadonly(error),
    failed: computed(() => failed.value),
    submit,
    canClose: () => !busy.value,
  }
}
