<script setup lang="ts">
import { useModal } from '@/hooks'
import { registerSafeAuthPrompter } from '@/api/ui-bridge'
import type { SafeAuthPromptRequest } from '@/api/ui-bridge'
import SafeAuthContent from './SafeAuthContent.vue'

defineOptions({
  name: 'SafeAuthModal',
})

const { t } = useI18n()
const modal = useModal()

async function openPrompt(req: SafeAuthPromptRequest): Promise<boolean> {
  const ok = await modal.openAsync({
    title: t('layout.safeAuthTitle'),
    width: 420,
    maskClosable: false,
    component: SafeAuthContent,
    params: { scope: req.scope, detail: req.detail },
  })
  return ok === true
}

onMounted(() => {
  registerSafeAuthPrompter(openPrompt)
})

onUnmounted(() => {
  registerSafeAuthPrompter(null)
})
</script>

<template>
  <!-- 全局单例：仅注册 SafeAuth 提示器，弹窗由 ModalHost 承载 -->
  <span hidden />
</template>
