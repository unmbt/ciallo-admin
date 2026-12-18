<script setup lang="ts">
withDefaults(
  defineProps<{
    show: boolean
    title?: string
    showConfirmButton?: boolean
    closeOnClickOverlay?: boolean
  }>(),
  {
    title: '',
    showConfirmButton: true,
    closeOnClickOverlay: true,
  },
)

const emit = defineEmits<{
  'update:show': [value: boolean]
}>()
</script>

<template>
  <van-dialog
    :show="show"
    :title="title"
    :show-confirm-button="showConfirmButton"
    :close-on-click-overlay="closeOnClickOverlay"
    v-bind="$attrs"
    @update:show="emit('update:show', $event)"
  >
    <slot />
  </van-dialog>
</template>
