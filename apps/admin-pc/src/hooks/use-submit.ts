import { captureRequest, notifyRequestError } from '@/utils'
import type { RequestFeedbackOptions } from '@/types/request-feedback'
import type { SubmitOptions, SubmitResult } from '../types/async-task'

/** 保存/动作：校验至请求结束全程防重，失败保留输入；不自动重试或撤销已发出的写操作。 */
export function useBaseSubmit<T, Args extends unknown[]>(
  request: (...args: Args) => Promise<T>,
  options: SubmitOptions<T, Args> = {},
) {
  const busy = ref(false)
  const error = shallowRef<unknown>(null)
  const failed = ref(false)
  let active = true
  onScopeDispose(() => {
    active = false
  })

  async function submit(...args: Args): Promise<SubmitResult<T>> {
    if (!active)
      return { status: 'stale' }
    if (busy.value)
      return { status: 'busy' }
    busy.value = true
    failed.value = false
    error.value = null
    try {
      try {
        if (options.validate && await options.validate(...args) === false)
          return { status: 'invalid' }
      }
      catch {
        return { status: 'invalid' }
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
      if (active)
        busy.value = false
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

/** 保存/动作默认显示 Notification，并在请求期间防止重复提交。 */
export function useSubmit<T, Args extends unknown[]>(
  request: (...args: Args) => Promise<T>,
  options: Omit<SubmitOptions<T, Args>, 'onError'> & RequestFeedbackOptions = {},
) {
  return useBaseSubmit((...args: Args) => captureRequest(() => request(...args)), {
    ...options,
    onError: options.onError === false
      ? undefined
      : options.onError ?? notifyRequestError,
  })
}
