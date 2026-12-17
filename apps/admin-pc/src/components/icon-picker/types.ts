export type IconStyle = 'all' | 'outline' | 'filled'

export interface IconCategory {
  key: string
  labelZh: string
  labelEn: string
  icon?: string
  keywords?: string[]
}

export interface IconPickerProps {
  /** Bound icon value (`v-model`), e.g. `i-tabler-layout-dashboard` or `tabler:layout-dashboard` */
  modelValue?: string
  /** Alias for Naive UI `v-model:value` conventions */
  value?: string
  placeholder?: string
  disabled?: boolean
  clearable?: boolean
  format?: 'class' | 'colon'
}

export interface IconPickerModalParams {
  currentIcon?: string
  format?: 'class' | 'colon'
}
