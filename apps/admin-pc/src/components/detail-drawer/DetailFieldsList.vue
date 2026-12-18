<script setup lang="ts">
import type { BadgeTone } from '@/utils'
import type { CSSProperties } from 'vue'
import type { DetailField } from './types'

defineOptions({ name: 'DetailFieldsList' })

defineProps<{
  fields: DetailField[]
  labelStyle: CSSProperties
}>()

const emit = defineEmits<{
  copy: [field: DetailField]
}>()

const FIELD_TONE_CLASSES: Record<BadgeTone, string> = {
  primary: 'text-primary font-medium',
  success: 'text-success font-medium',
  warning: 'text-warning font-medium',
  error: 'text-error font-medium',
  info: 'text-info font-medium',
  neutral: 'text-text-3 font-medium',
}

function formatFieldText(field: DetailField): string {
  if (field.value === null || field.value === undefined || field.value === '')
    return '—'
  return String(field.value)
}

function hasFieldValue(field: DetailField): boolean {
  return field.value !== null && field.value !== undefined && String(field.value) !== ''
}
</script>

<template>
  <NDescriptions :column="1" bordered label-placement="left" size="small" :label-style="labelStyle">
    <NDescriptionsItem v-for="field in fields" :key="field.label" :label="field.label">
      <div class="flex items-start justify-between gap-2">
        <div
          class="min-w-0 flex-1 text-sm"
          :class="[
            field.tone ? FIELD_TONE_CLASSES[field.tone] : 'text-text-2',
            field.mono ? 'font-mono' : '',
            field.multiline ? 'whitespace-pre-wrap break-all' : 'break-all',
            field.icon ? 'inline-flex items-center gap-2 text-text-1 font-medium' : '',
          ]"
        >
          <DynamicIcon v-if="field.icon" :icon="field.icon" class="shrink-0 text-base text-primary" />
          <span>{{ formatFieldText(field) }}</span>
        </div>
        <NButton
          v-if="field.copyable && hasFieldValue(field)"
          text
          size="small"
          type="primary"
          class="shrink-0"
          @click="emit('copy', field)"
        >
          复制
        </NButton>
      </div>
    </NDescriptionsItem>
  </NDescriptions>
</template>
