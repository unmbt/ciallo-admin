<script setup lang="ts">
withDefaults(
  defineProps<{
    loading?: boolean
    failed?: boolean
    errorText?: string
  }>(),
  {
    loading: false,
    failed: false,
    errorText: '数据加载失败，请重试',
  },
)

const emit = defineEmits<{
  retry: []
}>()
</script>

<template>
  <NSpin :show="loading">
    <div
      v-if="failed && !loading"
      class="flex flex-col items-center justify-center gap-3 py-8 text-sm text-text-3"
    >
      <span>{{ errorText }}</span>
      <NButton size="small" @click="emit('retry')">
        重新加载
      </NButton>
    </div>
    <slot v-else />
  </NSpin>
</template>
