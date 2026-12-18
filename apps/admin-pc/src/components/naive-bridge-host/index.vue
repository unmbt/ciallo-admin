<script setup lang="ts">
import { setNaiveUiBridge } from '@/api/ui-bridge'
import ModalHost from '../common-modal/ModalHost.vue'

setNaiveUiBridge({
  message: useMessage(),
  dialog: useDialog(),
  notification: useNotification(),
  loadingBar: useLoadingBar(),
})
</script>

<template>
  <ModalHost>
    <slot />
  </ModalHost>
</template>
