<script setup lang="ts">
import type { PopupPosition } from 'vant'

withDefaults(
  defineProps<{
    show: boolean
    position?: PopupPosition
    round?: boolean
    closeable?: boolean
    maxHeight?: string
  }>(),
  {
    position: 'bottom',
    round: true,
    closeable: true,
    maxHeight: '75vh',
  },
)

const emit = defineEmits<{
  'update:show': [value: boolean]
  'closed': []
}>()
</script>

<template>
  <van-popup
    :show="show"
    :position="position"
    :round="round"
    :closeable="closeable"
    :style="{ maxHeight }"
    v-bind="$attrs"
    @update:show="emit('update:show', $event)"
    @closed="emit('closed')"
  >
    <slot />
  </van-popup>
</template>
