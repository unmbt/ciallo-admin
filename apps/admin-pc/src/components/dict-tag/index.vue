<script setup lang="ts">
import { useDictStore } from '@/stores/dict'

defineOptions({
  name: 'DictTag',
})

const props = withDefaults(
  defineProps<{
    code: string
    value: string | number | null | undefined
    plain?: boolean
    size?: 'small' | 'medium' | 'large'
    round?: boolean
    typeMap?: Record<string, TagTone>
    fallback?: string
  }>(),
  {
    plain: false,
    size: 'small',
    round: false,
    fallback: '-',
  },
)

export type TagTone = 'default' | 'primary' | 'info' | 'success' | 'warning' | 'error'

const dictStore = useDictStore()

watch(
  () => props.code,
  (nextCode) => {
    if (nextCode) {
      void dictStore.getDict(nextCode).catch(() => {})
    }
  },
  { immediate: true },
)

const normalizedValue = computed(() =>
  props.value === null || props.value === undefined
    ? ''
    : String(props.value),
)

const label = computed(() => {
  if (!normalizedValue.value)
    return props.fallback
  return dictStore.getLabel(props.code, normalizedValue.value, props.fallback)
})

const DEFAULT_TONES: Readonly<Record<string, TagTone>> = {
  1: 'success',
  0: 'warning',
  SUCCESS: 'success',
  FAILURE: 'error',
  FAILED: 'error',
  RUNNING: 'info',
  SKIPPED: 'default',
  ENABLED: 'success',
  DISABLED: 'warning',
}

const tagType = computed<TagTone>(() => {
  const val = normalizedValue.value
  if (props.typeMap && Object.hasOwn(props.typeMap, val)) {
    return props.typeMap[val] ?? 'default'
  }
  return DEFAULT_TONES[val] ?? 'default'
})

const TONE_CLASSES: Readonly<Record<TagTone, string>> = {
  default: 'text-text-3',
  primary: 'text-primary',
  info: 'text-info',
  success: 'text-success',
  warning: 'text-warning',
  error: 'text-error',
}

const toneClass = computed(() => TONE_CLASSES[tagType.value])
</script>

<template>
  <span v-if="plain">{{ label }}</span>
  <span v-else class="font-medium" :class="toneClass">{{ label }}</span>
</template>
