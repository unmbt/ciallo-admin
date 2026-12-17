<script setup lang="ts">
import { NTooltip } from 'naive-ui'
import DynamicIcon from './DynamicIcon.vue'

defineOptions({
  name: 'MetricCard',
})

withDefaults(defineProps<Props>(), {
  unit: '',
  tooltip: '',
  subtitle: '',
  icon: '',
  highlightColor: 'default',
})

interface Props {
  title: string
  value: string | number
  unit?: string
  tooltip?: string
  subtitle?: string
  icon?: string
  highlightColor?: 'primary' | 'success' | 'warning' | 'error' | 'default'
}
</script>

<template>
  <div class="border border-line rounded-xl bg-container p-4.5 shadow-sm transition-all hover:shadow-md">
    <div class="flex items-center justify-between gap-2">
      <div class="flex items-center gap-2 min-w-0">
        <DynamicIcon
          v-if="icon"
          :name="icon"
          :size="18"
          class="shrink-0"
          :class="{
            'text-primary': highlightColor === 'primary',
            'text-success': highlightColor === 'success',
            'text-warning': highlightColor === 'warning',
            'text-error': highlightColor === 'error',
            'text-text-2': highlightColor === 'default',
          }"
        />
        <span class="truncate text-sm text-text-2 font-medium">{{ title }}</span>
      </div>
      <div class="flex items-center gap-1.5 shrink-0">
        <slot name="extra" />
        <NTooltip v-if="tooltip" trigger="hover">
          <template #trigger>
            <span class="inline-flex cursor-pointer text-text-3 transition-colors hover:text-primary">
              <DynamicIcon name="i-tabler-help-circle" :size="15" />
            </span>
          </template>
          <span>{{ tooltip }}</span>
        </NTooltip>
      </div>
    </div>

    <div class="mt-2.5 flex items-baseline gap-1.5">
      <span
        class="text-2xl font-bold tracking-tight"
        :class="{
          'text-primary': highlightColor === 'primary',
          'text-success': highlightColor === 'success',
          'text-warning': highlightColor === 'warning',
          'text-error': highlightColor === 'error',
          'text-text-1': highlightColor === 'default',
        }"
      >
        {{ typeof value === 'number' ? value.toLocaleString() : value }}
      </span>
      <span v-if="unit" class="text-sm text-text-3">{{ unit }}</span>
    </div>

    <div v-if="subtitle || $slots.footer" class="mt-2 text-xs text-text-3">
      <slot name="footer">
        {{ subtitle }}
      </slot>
    </div>
  </div>
</template>
