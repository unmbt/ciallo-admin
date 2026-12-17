import type { Component, ComponentOptions } from 'vue'

/** Lazy component loader returning a module with a default Vue component export. */
export type ModalComponentLoader = () => Promise<{ default: Component }>

/** Supported content component input: SFC component object or lazy loader function. */
export type ModalComponent = Component | ComponentOptions | ModalComponentLoader

/** Imperative modal config; generic P types the content component's `params` prop. */
export interface CommonModalConfig<P = Record<string, unknown>> {
  title?: string
  width?: number | string
  height?: number | string
  component: ModalComponent
  params?: P
  maskClosable?: boolean
  closeOnEsc?: boolean
  onClose?: (payload: unknown) => void
}

/** Public methods exposed via template ref on `CommonModal`. */
export interface CommonModalInstance {
  doOpen: <P = Record<string, unknown>>(config: CommonModalConfig<P>) => Promise<void>
  doClose: () => void
}

/** Optional close guard exposed by content components (return `false` to block cancellation). */
export interface CommonModalContentInstance {
  canClose?: () => boolean
}
