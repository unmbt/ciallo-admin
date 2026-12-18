import type { InjectionKey } from 'vue'
import type { CommonModalConfig, CommonModalInstance } from './types'
import type { OverlayComponentLike, OverlayParamsOf, OverlayResultOf } from './use-overlay-session'

export interface ModalStackApi {
  /** 压栈打开一个弹窗（不等待结果） */
  open: CommonModalInstance['doOpen']
  /** 压栈打开一个弹窗并异步等待其关闭载荷，天然支持多层嵌套 */
  openAsync: CommonModalInstance['openAsync']
  /** 尝试关闭栈顶弹窗（受 canClose 守卫约束） */
  closeTop: () => void
  /** 尝试关闭所有弹窗 */
  closeAll: () => void
}

export type AnyModalOpenConfig = Omit<CommonModalConfig<unknown, unknown>, 'onClose'> & {
  onClose?: (payload?: unknown) => void
}

export interface TypedModalOpenFn {
  <C extends OverlayComponentLike>(
    config: CommonModalConfig<OverlayParamsOf<C>, OverlayResultOf<C>, C>,
  ): Promise<void>
  <P = Record<string, unknown>, R = unknown>(
    config: CommonModalConfig<P, R>,
  ): Promise<void>
}

export interface TypedModalOpenAsyncFn {
  <C extends OverlayComponentLike>(
    config: Omit<CommonModalConfig<OverlayParamsOf<C>, OverlayResultOf<C>, C>, 'onClose'>,
  ): Promise<OverlayResultOf<C> | undefined>
  <P = Record<string, unknown>, R = boolean>(
    config: Omit<CommonModalConfig<P, R>, 'onClose'>,
  ): Promise<R | undefined>
}

export const MODAL_STACK_INJECTION_KEY: InjectionKey<ModalStackApi> = Symbol('admin-pc:modal-stack')
