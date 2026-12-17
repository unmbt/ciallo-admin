<script setup lang="ts">
import {
  useDialog,
  useLoadingBar,
  useMessage,
  useNotification,
} from 'naive-ui'
import { setNaiveUiBridge } from '@/api/ui-bridge'

setNaiveUiBridge({
  message: useMessage(),
  dialog: useDialog(),
  notification: useNotification(),
  loadingBar: useLoadingBar(),
})
</script>

<template>
  <slot />
</template>
