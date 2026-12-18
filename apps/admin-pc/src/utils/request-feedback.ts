import { getNaiveUiBridge } from '@/api/ui-bridge'

const reported = new WeakSet<object>()
const captured = new WeakSet<object>()
const pending = new WeakMap<object, ReturnType<typeof setTimeout>>()

function isErrorObject(error: unknown): error is object {
  return error !== null && (typeof error === 'object' || typeof error === 'function')
}

/** 接管请求层延后提示，让消费者按当前请求生命周期决定是否通知。 */
export function captureRequestError(error: unknown) {
  if (!isErrorObject(error))
    return
  captured.add(error)
  const timer = pending.get(error)
  if (timer !== undefined) {
    clearTimeout(timer)
    pending.delete(error)
  }
}

/** 同一错误对象只通知一次；字符串错误也可展示，空错误使用统一文案。 */
export function notifyRequestError(error: unknown, title = '请求失败') {
  captureRequestError(error)
  if (isErrorObject(error) && reported.has(error))
    return
  if (isErrorObject(error) && 'silent' in error && error.silent === true)
    return
  if (isErrorObject(error) && 'name' in error && error.name === 'AbortError')
    return
  const notification = getNaiveUiBridge()?.notification
  if (!notification)
    return
  let message = typeof error === 'string'
    ? error
    : ''
  if (error instanceof Error)
    message = error.message
  notification.error({
    title,
    content: message.trim() || '请求失败，请稍后重试',
    duration: 5000,
    keepAliveOnHover: true,
  })
  if (isErrorObject(error))
    reported.add(error)
}

/** 给 hooks/DataTable 的 catch 留出接管机会，其余请求统一兜底通知。 */
export function scheduleRequestError(error: object) {
  if (captured.has(error) || reported.has(error) || pending.has(error))
    return
  pending.set(error, setTimeout(() => {
    pending.delete(error)
    if (!captured.has(error))
      notifyRequestError(error)
  }, 0))
}

/** 保持原错误及 Promise 失败语义，供异步消费者在生命周期判断前接管提示。 */
export async function captureRequest<T>(request: () => Promise<T>): Promise<T> {
  try {
    return await request()
  }
  catch (error) {
    captureRequestError(error)
    throw error
  }
}
