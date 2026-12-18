<script setup lang="ts">
import type { FormRules } from 'naive-ui'
import { api } from '@/api/client'
import { useModalForm } from '@/hooks'
import type { ResetPasswordParams, ResetPasswordResult } from './types'

const props = defineProps<{ params?: ResetPasswordParams }>()
const emit = defineEmits<{ close: [payload?: ResetPasswordResult] }>()

const { t } = useI18n()

const resetPwdForm = reactive({
  newPassword: '',
  confirmPassword: '',
})

const resetPwdRules = computed<FormRules>(() => ({
  newPassword: [
    {
      required: true,
      message: t('rbacPage.user.passwordRequired'),
      trigger: ['blur', 'input'],
    },
    {
      min: 6,
      message: t('rbacPage.user.passwordMin'),
      trigger: ['blur', 'input'],
    },
  ],
  confirmPassword: [
    {
      required: true,
      message: t('rbacPage.user.confirmPasswordRequired'),
      trigger: ['blur', 'input'],
    },
    {
      validator: (_rule, val: string) =>
        val === resetPwdForm.newPassword
          ? true
          : new Error(t('rbacPage.user.passwordMismatch')),
      trigger: ['blur', 'input'],
    },
  ],
}))

const { setFormRef, submit, footerProps, canClose } = useModalForm<unknown, ResetPasswordResult | null>({
  onSubmit: async () => {
    const target = props.params
    if (!target)
      return null
    await api.systemUser.resetPassword({
      params: { id: target.userId },
      body: { newPassword: resetPwdForm.newPassword },
    })
    return { userName: target.userName }
  },
  onSuccess: (result) => {
    if (result)
      emit('close', result)
  },
})

defineExpose({ canClose })
</script>

<template>
  <div>
    <NForm
      :ref="setFormRef"
      :model="resetPwdForm"
      :rules="resetPwdRules"
      label-placement="top"
    >
      <NFormItem :label="t('rbac.user.newPassword')" path="newPassword">
        <NInput
          v-model:value="resetPwdForm.newPassword"
          type="password"
          show-password-on="click"
          :placeholder="t('rbacPage.user.newPasswordPlaceholder')"
        />
      </NFormItem>
      <NFormItem :label="t('rbacPage.user.confirmPasswordLabel')" path="confirmPassword">
        <NInput
          v-model:value="resetPwdForm.confirmPassword"
          type="password"
          show-password-on="click"
          :placeholder="t('rbacPage.user.confirmPasswordPlaceholder')"
          @keyup.enter="submit()"
        />
      </NFormItem>
    </NForm>

    <ModalFooter
      v-bind="footerProps"
      :cancel-text="t('common.cancel')"
      :confirm-text="t('rbac.user.resetPassword')"
      @cancel="emit('close')"
      @confirm="submit()"
    />
  </div>
</template>
