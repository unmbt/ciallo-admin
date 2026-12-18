<script setup lang="ts">
import { extractProblemMessage } from '@ciallo-admin/api-client'
import { api } from '@/api/client'
import { showSuccessMessage } from '@/api/ui-bridge'

defineOptions({
  name: 'SafeAuthContent',
})

const props = defineProps<{
  params?: {
    /** 校验范围 */
    scope?: string
    /** 提示文案 */
    detail?: string
  }
}>()

const emit = defineEmits<{
  /** 校验成功时携带 true；取消不传参 */
  close: [payload?: boolean]
}>()

const { t } = useI18n()

const password = ref('')
const errorMsg = ref<string>('')
const submitting = ref(false)

const scope = computed(() => props.params?.scope)
const detailText = computed(() => props.params?.detail || t('layout.safeAuthDescription'))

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
    emit('close', true)
  }
  finally {
    submitting.value = false
  }
}

function handleCancel(): void {
  if (submitting.value)
    return
  emit('close')
}

defineExpose({
  canClose: () => !submitting.value,
})
</script>

<template>
  <div class="flex flex-col gap-3">
    <div class="flex flex-col gap-3">
      <NAlert type="warning" :bordered="false">
        {{ detailText }}
        <div v-if="scope" class="mt-1 text-xs opacity-80">
          {{ t('components.safeAuth.scopeLabel') }}: <code>{{ scope }}</code>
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
    <ModalFooter
      :loading="submitting"
      :confirm-text="t('layout.safeAuthVerifyBtn')"
      @cancel="handleCancel"
      @confirm="handleConfirm"
    />
  </div>
</template>
