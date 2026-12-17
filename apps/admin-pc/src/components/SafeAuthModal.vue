<script setup lang="ts">
import { extractProblemMessage } from '@ciallo-admin/api-client'
import { NAlert, NButton, NForm, NFormItem, NInput, NModal, NSpace } from 'naive-ui'
import { onMounted, onUnmounted, ref } from 'vue'
import { useI18n } from 'vue-i18n'
import { api } from '@/api/client'
import { registerSafeAuthPrompter, showSuccessMessage } from '@/api/ui-bridge'
import DynamicIcon from './DynamicIcon.vue'
import type { SafeAuthPromptRequest } from '@/api/ui-bridge'

defineOptions({
  name: 'SafeAuthModal',
})

const { t, locale } = useI18n()

const visible = ref(false)
const password = ref('')
const scope = ref<string | undefined>(undefined)
const detailText = ref<string>('')
const errorMsg = ref<string>('')
const submitting = ref(false)

let resolver: ((ok: boolean) => void) | null = null

function openPrompt(req: SafeAuthPromptRequest): Promise<boolean> {
  scope.value = req.scope
  detailText.value = req.detail || t('layout.safeAuthDescription')
  password.value = ''
  errorMsg.value = ''
  visible.value = true

  return new Promise<boolean>((resolve) => {
    resolver = resolve
  })
}

function finish(ok: boolean): void {
  visible.value = false
  password.value = ''
  errorMsg.value = ''
  const cb = resolver
  resolver = null
  cb?.(ok)
}

async function handleConfirm(): Promise<void> {
  if (submitting.value)
    return
  if (!password.value.trim()) {
    errorMsg.value = t('layout.safeAuthInvalidPassword')
    return
  }
  submitting.value = true
  errorMsg.value = ''
  try {
    const res = await api.safe.auth.openSafe(
      {
        body: {
          password: password.value,
          scope: scope.value,
        },
      },
      {
        meta: { silent: true },
      },
    )
    if (!res.ok) {
      errorMsg.value = extractProblemMessage(
        res.problem,
        t('common.operationFailed'),
      )
      return
    }
    showSuccessMessage(t('layout.safeAuthSuccess'))
    finish(true)
  }
  finally {
    submitting.value = false
  }
}

function handleCancel(): void {
  if (submitting.value)
    return
  finish(false)
}

onMounted(() => {
  registerSafeAuthPrompter(openPrompt)
})

onUnmounted(() => {
  registerSafeAuthPrompter(null)
  if (resolver) {
    finish(false)
  }
})
</script>

<template>
  <NModal
    :show="visible"
    preset="card"
    :mask-closable="false"
    :closable="!submitting"
    style="width: 420px; max-width: calc(100vw - 32px)"
    @update:show="(val: boolean) => { if (!val) handleCancel() }"
  >
    <template #header>
      <div class="flex items-center gap-2">
        <DynamicIcon name="i-tabler-shield-lock" :size="20" class="text-primary" />
        <span>{{ t('layout.safeAuthTitle') }}</span>
      </div>
    </template>

    <div class="flex flex-col gap-3">
      <NAlert type="warning" :bordered="false">
        {{ detailText }}
        <div v-if="scope" class="mt-1 text-xs opacity-80">
          {{ locale === 'zh-CN' ? '校验范围' : 'Scope' }}: <code>{{ scope }}</code>
        </div>
      </NAlert>

      <NForm @submit.prevent="handleConfirm">
        <NFormItem
          :label="t('layout.safeAuthPasswordLabel')"
          :validation-status="errorMsg ? 'error' : undefined"
          :feedback="errorMsg || undefined"
        >
          <NInput
            v-model:value="password"
            type="password"
            show-password-on="click"
            :placeholder="t('layout.safeAuthPasswordPlaceholder')"
            :disabled="submitting"
            autofocus
            @keyup.enter="handleConfirm"
          />
        </NFormItem>
      </NForm>
    </div>

    <template #footer>
      <NSpace justify="end">
        <NButton :disabled="submitting" @click="handleCancel">
          {{ t('common.cancel') }}
        </NButton>
        <NButton type="primary" :loading="submitting" @click="handleConfirm">
          {{ t('layout.safeAuthVerifyBtn') }}
        </NButton>
      </NSpace>
    </template>
  </NModal>
</template>
