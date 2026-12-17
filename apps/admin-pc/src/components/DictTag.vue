<script setup lang="ts">
import { NTag } from 'naive-ui'
import { computed, watch } from 'vue'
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
</script>

<template>
  <span v-if="plain">{{ label }}</span>
  <NTag v-else :type="tagType" :size="size" :round="round" :bordered="false">
    {{ label }}
  </NTag>
</template>
