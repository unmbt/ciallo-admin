import type { BadgeTone } from '@/utils'
import type { OverlayComponentLike, OverlayComponentLoader, OverlayParamsOf, OverlayResultOf } from '../common-modal/use-overlay-session'
import type { Component, ComponentOptions } from 'vue'

/** 详情抽屉字段定义（静态/异步描述列表模式） */
export interface DetailField {
  /** 字段名（左列标签） */
  label: string
  /** 字段值（右列内容）；空值渲染为 — */
  value?: string | number | null
  /** 等宽字体（ID / 编码 / IP / 时间） */
  mono?: boolean
  /** 语义色（如状态：success / error / warning / primary / neutral） */
  tone?: BadgeTone
  /** 是否展示一键复制按钮（非空时生效） */
  copyable?: boolean
  /** 是否保留多行换行与长文本折行 */
  multiline?: boolean
  /** 文本前置图标标识（传给 DynamicIcon） */
  icon?: string
  /** 是否展示该字段（默认 true） */
  visible?: boolean
}

export type DrawerComponentLoader = OverlayComponentLoader
/** 函数形式专用于懒加载；支持 SFC 组件对象与懒加载函数。 */
export type DrawerComponent = Component | ComponentOptions | DrawerComponentLoader

/** `doOpen` 配置项：一次详情抽屉会话的全部入参（`fields` / `loadFields` 与 `component` 互斥） */
export interface DetailDrawerConfig<
  P = Record<string, unknown>,
  R = unknown,
  C extends DrawerComponent | undefined = DrawerComponent | undefined,
> {
  /** 抽屉标题（默认「详情」） */
  title?: string
  /** 像素数值、数字字符串或 CSS 宽度，默认 520px。 */
  width?: number | string
  /**
   * 内容区留白（CSS padding），默认沿用 naive-ui 的 `16px 24px`。
   * 内容组件需要自绘整块版式（如原型抽屉）时传 `'0'`，
   * 比在内容组件里用负 margin 抵消内边距更稳定。
   */
  bodyPadding?: string
  /** 描述列表标签列宽（fields / loadFields 模式默认 120px） */
  labelWidth?: number | string
  /** 简单字段模式：直接渲染只读描述列表。 */
  fields?: DetailField[]
  /** 异步字段模式：打开时自动加载并托管 loading/failed/retry 与底部关闭按钮。 */
  loadFields?: () => Promise<DetailField[]>
  /** 异步字段加载失败提示文案 */
  errorText?: string
  /** 自定义内容模式：内容组件（组件对象或懒加载函数）。 */
  component?: C
  /** 自定义内容模式下透传给内容组件的 props.params。 */
  params?: P
  /** 显示会话关闭时调用一次；取消为 undefined，替换或未显示的请求不回调。 */
  onClose?: (payload?: R) => void
}

export interface DetailDrawerInstance {
  /** 仅最新请求生效；支持由 component 自动推导 params 与 onClose 载荷类型。 */
  doOpen: {
    <C extends OverlayComponentLike>(
      config: DetailDrawerConfig<OverlayParamsOf<C>, OverlayResultOf<C>, C> & { component: C },
    ): Promise<void>
    <P = Record<string, unknown>, R = unknown>(
      config: DetailDrawerConfig<P, R>,
    ): Promise<void>
  }
  /** 异步等待抽屉关闭结果；取消、加载失败、被替换或卸载时返回 undefined。 */
  openAsync: {
    <C extends OverlayComponentLike>(
      config: Omit<DetailDrawerConfig<OverlayParamsOf<C>, OverlayResultOf<C>, C>, 'onClose'> & { component: C },
    ): Promise<OverlayResultOf<C> | undefined>
    <P = Record<string, unknown>, R = unknown>(
      config: Omit<DetailDrawerConfig<P, R>, 'onClose'>,
    ): Promise<R | undefined>
  }
  doClose: () => void
}
