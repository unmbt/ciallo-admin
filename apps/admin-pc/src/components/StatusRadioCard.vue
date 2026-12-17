<script setup lang="ts">
import { NRadioButton, NRadioGroup } from 'naive-ui'
import { computed } from 'vue'

defineOptions({
  name: 'StatusRadioCard',
})

const props = withDefaults(
  defineProps<{
    modelValue?: RadioCardValue
    label?: string
    required?: boolean
    options?: (string | RadioCardOption)[]
    size?: RadioCardSize
    disabled?: boolean
    layout?: RadioCardLayout
  }>(),
  {
    modelValue: '',
    label: '',
    required: false,
    options: () => [],
    size: 'small',
    disabled: false,
    layout: 'horizontal',
  },
)
const emit = defineEmits<{
  'update:modelValue': [value: RadioCardValue]
  'change': [value: RadioCardValue]
}>()
export type RadioCardValue = string | number | boolean
export type RadioCardLayout = 'horizontal' | 'vertical'
export type RadioCardSize = 'small' | 'medium' | 'large'

export interface RadioCardOption {
  label: string
  value: RadioCardValue
  disabled?: boolean
}

const normalizedOptions = computed<RadioCardOption[]>(() => {
  return (props.options || []).map((opt) => {
    if (typeof opt === 'string') {
      return { label: opt, value: opt }
    }
    return opt
  })
})

function handleValueChange(val: string | number | boolean): void {
  emit('update:modelValue', val)
  emit('change', val)
}
</script>

<template>
  <div
    class="border border-line rounded-xl bg-fill/40 transition-all hover:border-primary/40 hover:bg-fill/70"
    :class="layout === 'vertical' ? 'p-3.5 space-y-2.5' : 'px-4 py-3 flex items-center justify-between gap-3'"
  >
    <div v-if="label || $slots.label" class="flex shrink-0 items-center gap-1">
      <span v-if="required" class="text-error font-bold">*</span>
      <slot name="label">
        <label class="text-sm text-text-2 font-medium">{{ label }}</label>
      </slot>
    </div>

    <div class="flex items-center">
      <NRadioGroup
        :value="modelValue"
        :size="size"
        :disabled="disabled"
        @update:value="handleValueChange"
      >
        <NRadioButton
          v-for="opt in normalizedOptions"
          :key="String(opt.value)"
          :value="opt.value"
          :disabled="opt.disabled"
        >
          {{ opt.label }}
        </NRadioButton>
      </NRadioGroup>
    </div>
  </div>
</template>
