import { toast } from '@/utils'
import type { Component } from 'vue'

export interface OverlayContentInstance {
  /** 返回 false 表示正在提交，此时阻止关闭或替换。 */
  canClose?: () => boolean
}

export type OverlayComponentLoader = () => Promise<{ default: Component } | Component>

/** 可自动推导 props.params 与 emit('close') 载荷类型的组件或懒加载函数 */
export type OverlayComponentLike
  = | (() => Promise<{ default: Component } | Component>)
    | (new (...args: never[]) => { $props: unknown })

type UnwrapOverlayComponent<C>
  = C extends () => Promise<{ default: infer T }>
    ? T
    : C extends () => Promise<infer T>
      ? T
      : C

type ExtractOverlayProps<C>
  = UnwrapOverlayComponent<C> extends new (...args: never[]) => { $props: infer Props }
    ? Props
    : Record<string, unknown>

type IsAny<T> = 0 extends (1 & T) ? true : false

/** 从内容组件自动推导 `props.params` 类型 */
export type OverlayParamsOf<C>
  = ExtractOverlayProps<C> extends { params?: infer P }
    ? IsAny<P> extends true
      ? Record<string, unknown>
      : Exclude<P, undefined>
    : Record<string, unknown>

/** 从内容组件自动推导 `emit('close', payload)` 载荷类型 */
export type OverlayResultOf<C>
  = ExtractOverlayProps<C> extends { onClose?: infer Fn }
    ? NonNullable<Fn> extends (...args: infer Args) => unknown
      ? Args['length'] extends 0
        ? undefined
        : IsAny<Args[0]> extends true
          ? unknown
          : Exclude<Args[0], undefined>
      : unknown
    : unknown

export interface OverlaySession {
  id: number
  component: Component | null
  params: unknown
  close: (payload?: unknown) => void
}

export interface UseOverlaySessionOptions {
  /** 日志标签（如 CommonModal / DetailDrawer） */
  label: string
  /** 异步加载失败提示文案 */
  loadErrorMessage: string
  /** 组件解析为空时的提示文案 */
  emptyComponentMessage?: string
  /** 离场动画完成后（且未重新打开时）的额外清理钩子 */
  onAfterClear?: () => void
}

/**
 * CommonModal / DetailDrawer 共享的命令式容器会话调度：
 * 统一处理异步组件懒加载竞态、空组件兜底、canClose 防误关、离场清理、Promise 化等待与卸载回收。
 */
export function useOverlaySession(options: UseOverlaySessionOptions) {
  let messageApi: ReturnType<typeof useMessage> | null = null
  try {
    messageApi = useMessage()
  }
  catch {
    messageApi = null
  }
  function notifyError(content: string) {
    if (messageApi)
      messageApi.error(content)
    else
      toast.error(content)
  }
  const visible = ref(false)
  const session = shallowRef<OverlaySession | null>(null)
  const contentRef = shallowRef<OverlayContentInstance | null>(null)
  const canClose = computed(() => contentRef.value?.canClose?.() !== false)

  function setContentRef(el: unknown) {
    contentRef.value = (el as OverlayContentInstance | null) ?? null
  }

  let requestSeq = 0
  let disposed = false
  let closeHandler: ((payload: unknown) => void) | undefined
  let asyncSettler: ((payload: unknown) => void) | undefined

  function settlePendingAsync(payload?: unknown) {
    const settler = asyncSettler
    asyncSettler = undefined
    settler?.(payload)
  }

  function reportEmpty(seq: number, original: unknown) {
    if (!disposed && seq === requestSeq) {
      notifyError(options.emptyComponentMessage ?? options.loadErrorMessage)
      console.error(`[${options.label}] 组件解析结果为空`, original)
    }
  }

  function unwrapComponent(loaded: unknown, seq: number, original: unknown): Component | null {
    const resolved = loaded && typeof loaded === 'object' && 'default' in loaded
      ? (loaded as { default: Component }).default
      : loaded as Component | undefined
    if (!resolved) {
      reportEmpty(seq, original)
      return null
    }
    return resolved
  }

  async function loadLazyComponent(loader: OverlayComponentLoader, seq: number): Promise<Component | null> {
    try {
      return unwrapComponent(await loader(), seq, loader)
    }
    catch (error) {
      if (!disposed && seq === requestSeq) {
        notifyError(options.loadErrorMessage)
        console.error(`[${options.label}] 组件加载失败`, error)
      }
      return null
    }
  }

  async function openSessionInternal(params: {
    component?: Component | OverlayComponentLoader
    componentRequired?: boolean
    params?: unknown
    onClose?: (payload: unknown) => void
    onAsyncSettle?: (payload: unknown) => void
    applyState: () => void
  }): Promise<boolean> {
    if (disposed || (visible.value && !canClose.value))
      return false

    const seq = ++requestSeq
    let resolved: Component | null = null
    const needsComponent = params.component !== undefined || params.componentRequired
    if (needsComponent) {
      if (!params.component) {
        reportEmpty(seq, params.component)
        return false
      }
      resolved = typeof params.component === 'function'
        ? await loadLazyComponent(params.component as OverlayComponentLoader, seq)
        : unwrapComponent(params.component, seq, params.component)
      if (!resolved)
        return false
    }

    if (disposed || seq !== requestSeq || (visible.value && !canClose.value))
      return false

    // 若替换了上一个正在等待结果的异步会话，先行以 undefined 结束旧 Promise 防止悬空。
    settlePendingAsync(undefined)

    params.applyState()
    closeHandler = params.onClose
    asyncSettler = params.onAsyncSettle
    session.value = {
      id: seq,
      component: resolved,
      params: params.params,
      close: (payload?: unknown) => {
        if (session.value?.id === seq && visible.value)
          doClose(payload)
      },
    }
    visible.value = true
    return true
  }

  async function openSession(params: {
    component?: Component | OverlayComponentLoader
    componentRequired?: boolean
    params?: unknown
    onClose?: (payload: unknown) => void
    applyState: () => void
  }): Promise<void> {
    await openSessionInternal(params)
  }

  function openSessionAsync<R = unknown>(params: {
    component?: Component | OverlayComponentLoader
    componentRequired?: boolean
    params?: unknown
    applyState: () => void
  }): Promise<R | undefined> {
    return new Promise<R | undefined>((resolve) => {
      let settled = false
      const settle = (value?: unknown) => {
        if (settled)
          return
        settled = true
        resolve(value as R | undefined)
      }
      void openSessionInternal({
        ...params,
        onAsyncSettle: settle,
      }).then((opened) => {
        if (!opened)
          settle(undefined)
      })
    })
  }

  /** 以指定 payload 关闭；不传 payload 视作取消/纯关闭 */
  function doClose(payload?: unknown): void {
    if (payload === undefined && visible.value && !canClose.value)
      return
    // 即使尚未显示，也必须使正在加载的请求失效。
    requestSeq++
    if (!visible.value)
      return
    const handler = closeHandler
    const settler = asyncSettler
    visible.value = false
    closeHandler = undefined
    asyncSettler = undefined
    handler?.(payload)
    settler?.(payload)
  }

  /** 右上角 X / Esc / 点击遮罩等外部关闭路径 */
  function handleUpdateShow(show: boolean) {
    if (!show && visible.value)
      doClose()
  }

  /** 保留离场动画内容，且不清空动画期间新打开的会话。 */
  function handleAfterLeave() {
    if (!visible.value) {
      session.value = null
      options.onAfterClear?.()
    }
  }

  onBeforeUnmount(() => {
    disposed = true
    requestSeq++
    closeHandler = undefined
    settlePendingAsync(undefined)
    session.value = null
    options.onAfterClear?.()
  })

  return {
    visible,
    session,
    contentRef,
    setContentRef,
    canClose,
    openSession,
    openSessionAsync,
    doClose,
    handleUpdateShow,
    handleAfterLeave,
  }
}
