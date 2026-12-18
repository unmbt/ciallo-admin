/**
 * admin-pc 表格渲染助手
 *
 * 统一收敛列表页 `h(...)` 的状态文案、轻量徽章、行内操作按钮与二次确认操作，
 * 避免各页面重复书写 NButton / NPopconfirm / NSpace 样板代码。
 */

import type { ButtonProps, DataTableBaseColumn } from 'naive-ui'
import type { VNodeChild } from 'vue'

export type BadgeTone = 'primary' | 'success' | 'warning' | 'error' | 'info' | 'neutral'

const BADGE_TONE_CLASSES: Record<BadgeTone, string> = {
  primary: 'bg-primary/10 text-primary',
  success: 'bg-success/10 text-success',
  warning: 'bg-warning/10 text-warning',
  error: 'bg-error/10 text-error',
  info: 'bg-info/10 text-info',
  neutral: 'bg-fill text-text-2',
}

const SEMANTIC_TEXT_CLASSES: Record<BadgeTone, string> = {
  primary: 'text-primary',
  success: 'text-success',
  warning: 'text-warning',
  error: 'text-error',
  info: 'text-info',
  neutral: 'text-text-3',
}

export interface TableActionItem {
  /** 按钮文案 */
  label: string
  /** 按钮色，默认 primary */
  type?: NonNullable<ButtonProps['type']>
  /** 是否展示该操作（常用于权限或行状态控制），默认 true */
  visible?: boolean
  /** 是否禁用 */
  disabled?: boolean
  /** 点击回调；配置 confirm 时在确认后触发（返回 false 可保持确认框不关闭） */
  onClick: () => unknown
  /** 配置后自动使用 NPopconfirm 包裹 */
  confirm?: string
}

export interface TextCellOptions {
  /** 文本色阶：default(text-text-2) / primary(text-text-1) / muted(text-text-3) */
  tone?: 'default' | 'primary' | 'muted'
  /** 字重 */
  weight?: 'normal' | 'medium' | 'semibold'
  /** 是否等宽字体（ID / 编码 / 时间 / IP） */
  mono?: boolean
  /** 空值占位符，默认 '-' */
  fallback?: string
}

const TEXT_CELL_TONE_CLASSES: Record<NonNullable<TextCellOptions['tone']>, string> = {
  default: 'text-text-2',
  primary: 'text-text-1',
  muted: 'text-text-3',
}

const TEXT_CELL_WEIGHT_CLASSES: Record<NonNullable<TextCellOptions['weight']>, string> = {
  normal: '',
  medium: 'font-medium',
  semibold: 'font-semibold',
}

/**
 * 表格普通文本单元格渲染助手，统一 14px 字号、空值占位与等宽/字重样式。
 */
export function renderTextCell(
  value: string | number | null | undefined,
  options: TextCellOptions = {},
) {
  const { tone = 'default', weight = 'normal', mono = false, fallback = '-' } = options
  const text = value === null || value === undefined || value === ''
    ? fallback
    : String(value)
  return h('span', {
    class: [
      'text-sm',
      TEXT_CELL_TONE_CLASSES[tone],
      TEXT_CELL_WEIGHT_CLASSES[weight],
      mono ? 'font-mono' : '',
    ],
  }, text)
}

/**
 * 多态纯语义状态文本（支持运行中/停止/异常/空态等多态语义，不使用被禁用的 NTag）
 */
export function renderSemanticText(label: string, tone: BadgeTone = 'neutral') {
  return h('span', {
    class: [
      'text-sm font-medium',
      SEMANTIC_TEXT_CLASSES[tone],
    ],
  }, label)
}

/**
 * 启停状态文本（符合项目视觉规范，不使用被禁用的 NTag）
 */
export function renderStatusText(active: boolean, activeText = '启用', inactiveText = '禁用') {
  return renderSemanticText(active ? activeText : inactiveText, active ? 'success' : 'error')
}

/**
 * 树节点名称文本（统一失效删除线与加粗样式）
 */
export function renderTreeNodeLabel(
  label: string,
  options: { invalid?: boolean, bold?: boolean } = {},
) {
  return h('span', {
    class: [
      'text-sm',
      options.invalid ? 'text-error line-through' : 'text-text-1',
      options.bold ? 'font-semibold' : '',
    ],
  }, label)
}

/**
 * 表格/树节点轻量语义徽章
 */
export function renderBadge(label: string, tone: BadgeTone = 'primary') {
  return h(
    'span',
    { class: `inline-flex items-center px-1.5 py-0.5 rounded text-sm font-medium ${BADGE_TONE_CLASSES[tone]}` },
    label,
  )
}

/**
 * 表格行内文字按钮
 */
export function renderActionButton(
  label: string,
  type: NonNullable<ButtonProps['type']>,
  onClick: () => unknown,
  options: Pick<ButtonProps, 'disabled'> = {},
) {
  return h(NButton, {
    size: 'small',
    text: true,
    type,
    onClick: () => void onClick(),
    ...options,
  }, {
    default: () => label,
  })
}

/**
 * 表格操作列统一渲染（支持权限/条件过滤与 NPopconfirm 二次确认）
 */
export function renderTableActions(actions: TableActionItem[], size = 8): VNodeChild {
  const visibleActions = actions.filter(action => action.visible !== false)
  return h(NSpace, { size }, () => visibleActions.map((action) => {
    const type = action.type ?? 'primary'
    if (action.confirm) {
      return h(NPopconfirm, {
        onPositiveClick: () => action.onClick() as Promise<boolean | undefined> | boolean | undefined,
      }, {
        trigger: () => h(NButton, {
          size: 'small',
          text: true,
          type,
          disabled: action.disabled,
        }, {
          default: () => action.label,
        }),
        default: () => action.confirm,
      })
    }
    return renderActionButton(action.label, type, action.onClick, { disabled: action.disabled })
  }))
}

export interface TreeActionItem {
  /** UnoCSS 图标类名，如 'i-tabler-plus' */
  icon: string
  /** 无障碍标签与悬浮提示文案 */
  ariaLabel: string
  /** 按钮语义色，默认 primary */
  type?: NonNullable<ButtonProps['type']>
  /** 是否展示该操作，默认 true */
  visible?: boolean
  /** 是否禁用 */
  disabled?: boolean
  /** 配置后自动使用 NPopconfirm 包裹 */
  confirm?: string
  /** 点击回调 */
  onClick: () => unknown
}

/**
 * 树节点操作按钮组（统一阻止点击冒泡、small 尺寸、aria-label/title 及 NPopconfirm）
 */
export function renderTreeActions(actions: TreeActionItem[]): VNodeChild {
  const visibleActions = actions.filter(action => action.visible !== false)
  if (visibleActions.length === 0)
    return null
  return h('div', {
    class: 'inline-flex items-center gap-1',
    onClick: (event: MouseEvent) => event.stopPropagation(),
  }, visibleActions.map((action) => {
    const type = action.type ?? 'primary'
    const buttonProps = {
      'size': 'small' as const,
      'quaternary': true,
      type,
      'disabled': action.disabled,
      'aria-label': action.ariaLabel,
      'title': action.ariaLabel,
    }
    const iconSlot = () => h('div', { class: `${action.icon} text-sm` })
    if (action.confirm) {
      return h(NPopconfirm, {
        onPositiveClick: () => action.onClick() as Promise<boolean | undefined> | boolean | undefined,
      }, {
        trigger: () => h(NButton, buttonProps, { icon: iconSlot }),
        default: () => action.confirm,
      })
    }
    return h(NButton, {
      ...buttonProps,
      onClick: () => void action.onClick(),
    }, { icon: iconSlot })
  }))
}

/**
 * 「序号」列（宽度 70、居中、首条序号为 1，默认左固定）
 */
export function createIndexColumn<T>(options: { fixed?: 'left' | false } = {}): DataTableBaseColumn<T> {
  const { fixed = 'left' } = options
  return {
    title: '序号',
    key: 'index',
    width: 70,
    align: 'center',
    ...(fixed
      ? { fixed }
      : {}),
    render: (_row: T, index: number) => h('span', { class: 'text-14 font-mono text-text-3' }, index + 1),
  }
}
