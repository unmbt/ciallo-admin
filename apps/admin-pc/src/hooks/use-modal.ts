import { MODAL_STACK_INJECTION_KEY } from '@/components/common-modal/modal-context'
import type { ModalStackApi } from '@/components/common-modal/modal-context'

export type { ModalStackApi }

function createMissingHostApi(): ModalStackApi {
  const fail = () => {
    throw new Error('[useModal] 未检测到 ModalHost 上下文，请确保组件位于 AppProvider / ModalHost 内')
  }
  return {
    open: (() => Promise.reject(new Error('[useModal] 未检测到 ModalHost 上下文'))) as ModalStackApi['open'],
    openAsync: (() => Promise.reject(new Error('[useModal] 未检测到 ModalHost 上下文'))) as ModalStackApi['openAsync'],
    closeTop: fail,
    closeAll: fail,
  }
}

/**
 * 获取应用根级栈式弹窗控制器，支持任意层级嵌套弹窗而无需在模板中挂载 `<CommonModal ref="..." />`。
 */
export function useModal(): ModalStackApi {
  return inject(MODAL_STACK_INJECTION_KEY, null) ?? createMissingHostApi()
}
