<script setup lang="ts">
import { isValidEmail, isValidPhoneCN, isValidUsername } from '@web/common'
import { api } from '@/api/client'
import { useModalForm } from '@/hooks'
import { useAuthStore } from '@/stores/auth'
import type { UpdateUserReq, UserDetailResp } from '@ciallo-admin/api-client'
import type { FormRules } from 'naive-ui'
import type { UserFormParams, UserFormResult } from './types'

const props = defineProps<{ params?: UserFormParams }>()
const emit = defineEmits<{ close: [payload?: UserFormResult] }>()

const authStore = useAuthStore()
const { t } = useI18n()

const mode = props.params?.mode ?? 'create'
const editingUserId = mode === 'edit'
  ? props.params?.userId ?? null
  : null
const grantableRoles = props.params?.grantableRoles ?? []
const editingIsAdmin = ref(false)

const canChangeStatus = computed(() => authStore.hasPerm('system:user:changeStatus'))
const canAssignRole = computed(() => authStore.hasPerm('system:user:assignRole'))

const userForm = reactive({
  userName: '',
  nickName: '',
  password: '',
  phone: '',
  email: '',
  gender: 0,
  status: 1,
  deptId: '',
  remark: '',
  roleIds: [] as string[],
})

const userFormRules = computed<FormRules>(() => ({
  userName:
    mode === 'create'
      ? [
          {
            required: true,
            message: t('rbacPage.user.usernameRequired'),
            trigger: ['blur', 'input'],
          },
          {
            validator: (_rule, val: string) =>
              !val || isValidUsername(val)
                ? true
                : new Error(t('rbacPage.user.usernameInvalid')),
            trigger: ['blur', 'input'],
          },
        ]
      : [],
  nickName: [
    {
      required: true,
      message: t('rbacPage.user.nickNameRequired'),
      trigger: ['blur', 'input'],
    },
  ],
  password:
    mode === 'create'
      ? [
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
        ]
      : [],
  email: [
    {
      validator: (_rule, val: string) =>
        !val?.trim() || isValidEmail(val)
          ? true
          : new Error(t('rbacPage.user.emailInvalid')),
      trigger: ['blur'],
    },
  ],
  phone: [
    {
      validator: (_rule, val: string) =>
        !val?.trim() || isValidPhoneCN(val)
          ? true
          : new Error(t('rbacPage.user.phoneInvalid')),
      trigger: ['blur'],
    },
  ],
}))

const {
  setFormRef,
  submit,
  footerProps,
  detailLoading,
  canClose,
} = useModalForm<UserDetailResp, UserFormResult>({
  getId: () => editingUserId,
  fetchDetail: userId => api.systemUser.get({
    params: { id: userId },
  }),
  immediate: mode === 'edit',
  onLoaded: (detail) => {
    editingIsAdmin.value = detail.isAdmin
    userForm.userName = detail.userName
    userForm.nickName = detail.nickName
    userForm.phone = detail.phone ?? ''
    userForm.email = detail.email ?? ''
    userForm.gender = detail.gender
    userForm.status = detail.status
    userForm.deptId = detail.deptId ?? ''
    userForm.remark = detail.remark ?? ''
    userForm.roleIds = [...detail.roleIds]
  },
  onSubmit: async () => {
    if (mode === 'create') {
      const created = await api.systemUser.create({
        body: {
          userName: userForm.userName.trim(),
          nickName: userForm.nickName.trim(),
          password: userForm.password,
          deptId: userForm.deptId.trim() || undefined,
        },
      })
      if (canAssignRole.value && userForm.roleIds.length > 0) {
        await api.systemUser.assignRoles({
          params: { id: created.userId },
          body: { roleIds: userForm.roleIds },
        })
      }
      return { mode, userName: created.userName }
    }
    const body: UpdateUserReq = {
      nickName: userForm.nickName.trim(),
      phone: userForm.phone.trim() || undefined,
      email: userForm.email.trim() || undefined,
      gender: userForm.gender,
      deptId: userForm.deptId.trim() || undefined,
      remark: userForm.remark.trim() || undefined,
    }
    if (canChangeStatus.value && !editingIsAdmin.value) {
      body.status = userForm.status
    }
    if (canAssignRole.value) {
      body.roleIds = [...userForm.roleIds]
    }
    if (editingUserId) {
      await api.systemUser.update({
        params: { id: editingUserId },
        body,
      })
    }
    return { mode, userName: userForm.userName }
  },
  onSuccess: result => emit('close', result),
})

defineExpose({ canClose })
</script>

<template>
  <div>
    <NSpin :show="detailLoading">
      <NForm
        :ref="setFormRef"
        :model="userForm"
        :rules="userFormRules"
        label-placement="top"
      >
        <NFormItem :label="t('rbac.user.userName')" path="userName">
          <NInput
            v-model:value="userForm.userName"
            :disabled="mode === 'edit'"
            :placeholder="t('rbacPage.user.usernamePlaceholder')"
          />
        </NFormItem>

        <NFormItem :label="t('rbac.user.nickName')" path="nickName">
          <NInput
            v-model:value="userForm.nickName"
            :placeholder="t('rbacPage.user.nickNamePlaceholder')"
          />
        </NFormItem>

        <NFormItem
          v-if="mode === 'create'"
          :label="t('rbac.user.password')"
          path="password"
        >
          <NInput
            v-model:value="userForm.password"
            type="password"
            show-password-on="click"
            :placeholder="t('rbacPage.user.passwordPlaceholder')"
          />
        </NFormItem>

        <template v-if="mode === 'edit'">
          <NFormItem :label="t('rbac.user.phone')" path="phone">
            <NInput v-model:value="userForm.phone" :placeholder="t('rbacPage.user.phonePlaceholder')" />
          </NFormItem>

          <NFormItem :label="t('rbac.user.email')" path="email">
            <NInput v-model:value="userForm.email" :placeholder="t('rbacPage.user.emailPlaceholder')" />
          </NFormItem>

          <NFormItem :label="t('rbac.user.gender')" path="gender">
            <NRadioGroup v-model:value="userForm.gender">
              <NSpace>
                <NRadio :value="0">
                  {{ t('rbacPage.user.genderUnknown') }}
                </NRadio>
                <NRadio :value="1">
                  {{ t('rbacPage.user.genderMale') }}
                </NRadio>
                <NRadio :value="2">
                  {{ t('rbacPage.user.genderFemale') }}
                </NRadio>
              </NSpace>
            </NRadioGroup>
          </NFormItem>

          <NFormItem
            v-if="canChangeStatus && !editingIsAdmin"
            :label="t('rbacPage.user.accountStatus')"
            path="status"
          >
            <NRadioGroup v-model:value="userForm.status">
              <NSpace>
                <NRadio :value="1">
                  {{ t("common.enabled") }}
                </NRadio>
                <NRadio :value="0">
                  {{ t("common.disabled") }}
                </NRadio>
              </NSpace>
            </NRadioGroup>
          </NFormItem>

          <NFormItem :label="t('common.remark')" path="remark">
            <NInput
              v-model:value="userForm.remark"
              type="textarea"
              :rows="2"
              :placeholder="t('rbacPage.user.remarkPlaceholder')"
            />
          </NFormItem>
        </template>

        <NFormItem
          v-if="canAssignRole && grantableRoles.length > 0"
          :label="t('rbac.user.roles')"
        >
          <NCheckboxGroup v-model:value="userForm.roleIds">
            <NSpace>
              <NCheckbox
                v-for="role in grantableRoles"
                :key="role.id"
                :value="role.id"
                :label="`${role.roleName} (${role.roleCode})`"
              />
            </NSpace>
          </NCheckboxGroup>
        </NFormItem>
      </NForm>
    </NSpin>

    <ModalFooter
      v-bind="footerProps"
      :cancel-text="t('common.cancel')"
      :confirm-text="mode === 'create' ? t('common.create') : t('rbacPage.user.saveChanges')"
      @cancel="emit('close')"
      @confirm="submit()"
    />
  </div>
</template>
