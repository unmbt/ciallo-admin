import type { OverlayComponentLike, OverlayComponentLoader, OverlayParamsOf, OverlayResultOf } from './use-overlay-session'
import type { Component, ComponentOptions } from 'vue'

/** 懒加载业务内容组件，返回包含 default 组件的模块或组件本身。 */
export type ModalComponentLoader = OverlayComponentLoader
/** 函数形式专用于懒加载；支持 SFC 组件对象与懒加载函数。 */
export type ModalComponent = Component | ComponentOptions | ModalComponentLoader

/** 命令式弹窗配置，泛型 P 为业务内容的 params 类型，R 为关闭结果载荷类型。 */
export interface CommonModalConfig<
  P = Record<string, unknown>,
  R = unknown,
  C extends ModalComponent = ModalComponent,
> {
  /** 弹窗标题，默认不显示。 */
  title?: string
  /** 像素数值、数字字符串或 CSS 宽度，默认 680px。 */
  width?: number | string
  /** 像素数值、数字字符串或 CSS 高度；不传则高度随内容自适应（最高 calc(100vh - 64px)）。 */
  height?: number | string
  /** 业务内容组件，不包含弹窗外壳。 */
  component: C
  /** 透传给内容组件的 props.params。 */
  params?: P
  /** 默认 false。 */
  maskClosable?: boolean
  /** 默认 true。 */
  closeOnEsc?: boolean
  /** 显示会话关闭时调用一次；取消为 undefined，替换或未显示的请求不回调。 */
  onClose?: (payload?: R) => void
}

/** 宿主通过组件 ref 调用的公共方法。 */
export interface CommonModalInstance {
  /** 仅最新请求生效；支持由 component 自动推导 params 与 onClose 载荷类型。 */
  doOpen: {
    <C extends OverlayComponentLike>(
      config: CommonModalConfig<OverlayParamsOf<C>, OverlayResultOf<C>, C>,
    ): Promise<void>
    <P = Record<string, unknown>, R = unknown>(
      config: CommonModalConfig<P, R>,
    ): Promise<void>
  }
  /** 异步等待弹窗关闭结果；取消、加载失败、被替换或卸载时返回 undefined。 */
  openAsync: {
    <C extends OverlayComponentLike>(
      config: Omit<CommonModalConfig<OverlayParamsOf<C>, OverlayResultOf<C>, C>, 'onClose'>,
    ): Promise<OverlayResultOf<C> | undefined>
    <P = Record<string, unknown>, R = boolean>(
      config: Omit<CommonModalConfig<P, R>, 'onClose'>,
    ): Promise<R | undefined>
  }
  /** 请求取消关闭；内容组件正在提交时由 canClose 拦截。 */
  doClose: () => void
}

/** 内容组件可选暴露的关闭守卫；默认允许关闭。 */
export interface CommonModalContentInstance {
  /** 返回 false 时拦截取消、外部关闭和替换会话；成功携带结果关闭不受影响。 */
  canClose?: () => boolean
}
