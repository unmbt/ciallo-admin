import type { FormItemRule } from 'naive-ui'

export interface TextRuleOptions {
  /** 最大字符数 */
  max?: number
  /** 最小字符数 */
  min?: number
  /** 自定义必填提示文案（默认 `请输入${label}`） */
  message?: string
  /** 触发时机（默认 `'blur'`） */
  trigger?: FormItemRule['trigger']
  /** 规则 key（用于 `validateField(key)`） */
  key?: string
}

export interface SelectRuleOptions {
  /** 最大字符数（部分字典/编码字段有服务端长度约束） */
  max?: number
  /** 自定义必选提示文案（默认 `请选择${label}`） */
  message?: string
  /** 触发时机（默认 `'change'`） */
  trigger?: FormItemRule['trigger']
  /** 规则 key（用于 `validateField(key)`） */
  key?: string
}

function buildLengthRule(
  options: Pick<TextRuleOptions, 'min' | 'max' | 'trigger' | 'key'>,
): FormItemRule | null {
  const { min, max, trigger = 'blur', key } = options
  const keyField = key
    ? { key }
    : {}
  if (min !== undefined && max !== undefined) {
    return {
      ...keyField,
      min,
      max,
      message: `长度在 ${min} 到 ${max} 个字符`,
      trigger,
    }
  }
  if (max !== undefined) {
    return {
      ...keyField,
      max,
      message: `长度不能超过 ${max} 个字符`,
      trigger,
    }
  }
  if (min !== undefined) {
    return {
      ...keyField,
      min,
      message: `长度不能少于 ${min} 个字符`,
      trigger,
    }
  }
  return null
}

/** 必填文本校验规则（默认自动拒绝纯空白输入 `whitespace: true`） */
export function requiredText(label: string, options: TextRuleOptions = {}): FormItemRule[] {
  const { message, trigger = 'blur', key } = options
  const rules: FormItemRule[] = [
    {
      ...(key
        ? { key }
        : {}),
      required: true,
      whitespace: true,
      message: message ?? `请输入${label}`,
      trigger,
    },
  ]
  const lengthRule = buildLengthRule(options)
  if (lengthRule)
    rules.push(lengthRule)
  return rules
}

/** 可选文本长度校验规则 */
export function optionalText(options: Pick<TextRuleOptions, 'min' | 'max' | 'trigger' | 'key'>): FormItemRule[] {
  const lengthRule = buildLengthRule(options)
  return lengthRule
    ? [lengthRule]
    : []
}

/** 必选下拉/单选/选择器校验规则 */
export function requiredSelect(label: string, options: SelectRuleOptions = {}): FormItemRule[] {
  const { message, trigger = 'change', key, max } = options
  const rules: FormItemRule[] = [
    {
      ...(key
        ? { key }
        : {}),
      required: true,
      message: message ?? `请选择${label}`,
      trigger,
    },
  ]
  if (max !== undefined) {
    rules.push({
      ...(key
        ? { key }
        : {}),
      max,
      message: `长度不能超过 ${max} 个字符`,
      trigger,
    })
  }
  return rules
}
