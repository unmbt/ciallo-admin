<script setup lang="ts">
import { NButton, NCard, NSpace } from 'naive-ui'
import { computed } from 'vue'
import { useI18n } from 'vue-i18n'
import DynamicIcon from './DynamicIcon.vue'

defineOptions({
  name: 'QueryBar',
})

const props = withDefaults(
  defineProps<{
    loading?: boolean
    searchText?: string
    resetText?: string
  }>(),
  {
    loading: false,
    searchText: undefined,
    resetText: undefined,
  },
)

const emit = defineEmits<{
  (e: 'search'): void
  (e: 'reset'): void
}>()

const { t } = useI18n()

const resolvedSearchText = computed(() => props.searchText || t('common.search'))
const resolvedResetText = computed(() => props.resetText || t('common.reset'))
</script>

<template>
  <NCard :bordered="false" class="shadow-sm" content-style="padding: 16px;">
    <form
      class="flex flex-wrap items-end justify-between gap-3"
      @submit.prevent="emit('search')"
    >
      <div class="min-w-0 flex flex-1 flex-wrap items-end gap-3">
        <slot />
      </div>
      <NSpace :size="8" class="shrink-0">
        <NButton type="primary" attr-type="submit" :loading="loading">
          <template #icon>
            <DynamicIcon name="i-tabler-search" :size="15" />
          </template>
          {{ resolvedSearchText }}
        </NButton>
        <NButton :disabled="loading" @click="emit('reset')">
          {{ resolvedResetText }}
        </NButton>
        <slot name="extra" />
      </NSpace>
    </form>
  </NCard>
</template>
