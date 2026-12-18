/** 查询/提交的显式结果；stale 表示过期或作用域已销毁，不能据此回写页面。 */
export type AsyncTaskResult<T> = { status: 'success', data: T } | { status: 'error', error: unknown } | { status: 'stale' }

/** 提交额外区分校验失败与重复点击，不将它们当作接口错误。 */
export type SubmitResult<T> = AsyncTaskResult<T> | { status: 'invalid' | 'busy' }

/** 最新请求公共配置；通过回调交由应用提示，不负责缓存或重试。 */
export interface LatestRequestBaseOptions<T, Args extends unknown[] = []> {
  /** 首次执行前是否显示加载态，默认 false。 */
  initialLoading?: boolean
  /** 响应式参数源：变化时自动重置并重新拉取；返回 null / undefined 时仅重置不发请求。 */
  params?: () => Args | null | undefined
  /** 是否在挂载/初始化时自动触发（提供 params 时默认 true；无参请求默认 false）。 */
  immediate?: boolean
  /** 初始数据值或工厂函数；提供后 data 永不为 undefined，reset 时回退到初始值。 */
  initialData?: T | (() => T)
  /** 仅当前有效请求成功时同步调用；异步后续请求应使用独立 hook。 */
  onSuccess?: (data: T) => void
  /** 仅当前有效请求失败时同步调用；过期或销毁后的失败忽略。 */
  onError?: (error: unknown) => void
  /** 每次 reset（含 params 变化触发的重载前清理）时同步调用。 */
  onReset?: () => void
}

/** 仅允许无参请求或配置了 params 源的请求开启 immediate: true，编译期拦住缺参调用。 */
export type LatestRequestImmediateOption<Args extends unknown[]>
  = [] extends Args
    ? { immediate?: boolean, params?: () => Args | null | undefined }
    : | { params: () => Args | null | undefined, immediate?: boolean }
      | { params?: undefined, immediate?: false }

/** 最新请求配置 */
export type LatestRequestOptions<T, Args extends unknown[] = []>
  = Omit<LatestRequestBaseOptions<T, Args>, 'immediate' | 'params'>
    & LatestRequestImmediateOption<Args>

/** 提交配置；业务校验与持久化保持分离。 */
export interface SubmitOptions<T, Args extends unknown[] = unknown[]> {
  /** 返回 false 或拒绝表示校验未通过，不发请求、不重复提示。 */
  validate?: (...args: Args) => unknown | Promise<unknown>
  /** 成功且作用域仍有效时同步调用，通常回传最小保存结果。 */
  onSuccess?: (data: T) => void
  /** 请求失败且作用域仍有效时同步调用；校验失败不触发。 */
  onError?: (error: unknown) => void
}
