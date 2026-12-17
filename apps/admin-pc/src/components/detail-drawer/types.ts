import type { Component, ComponentOptions } from 'vue'

/** Read-only field item for `DetailDrawer` simple field mode. */
export interface DetailField {
  label: string
  value?: string | number | null
}

export type DrawerComponentLoader = () => Promise<{ default: Component }>
export type DrawerComponent = Component | ComponentOptions | DrawerComponentLoader

export interface DetailDrawerConfig<P = Record<string, unknown>> {
  title?: string
  width?: number | string
  fields?: DetailField[]
  component?: DrawerComponent
  params?: P
  onClose?: (payload: unknown) => void
}

export interface DetailDrawerInstance {
  doOpen: <P = Record<string, unknown>>(config: DetailDrawerConfig<P>) => Promise<void>
  doClose: () => void
}
