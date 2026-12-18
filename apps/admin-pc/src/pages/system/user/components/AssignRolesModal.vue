<script setup lang="ts">
import type { RoleItem, UserDetailResp } from '@ciallo-admin/api-client'
import { api } from '@/api/client'
import { useModalForm } from '@/hooks'
import type { AssignRolesParams, AssignRolesResult } from './types'

const props = defineProps<{ params?: AssignRolesParams }>()
const emit = defineEmits<{ close: [payload?: AssignRolesResult] }>()

const { t } = useI18n()

const grantableRoles = ref<readonly RoleItem[]>(props.params?.grantableRoles ?? [])
const rolesLoading = ref(false)
const selectedRoleIds = ref<string[]>([])

async function ensureRoles(): Promise<void> {
  if (grantableRoles.value.length > 0 || !props.params)
    return
  rolesLoading.value = true
  try {
    grantableRoles.value = await props.params.ensureRoles()
  }
  finally {
    rolesLoading.value = false
  }
}

const { submit, footerProps, detailLoading, canClose } = useModalForm<UserDetailResp, AssignRolesResult | null>({
  getId: () => props.params?.userId,
  fetchDetail: userId => api.systemUser.get({
    params: { id: userId },
  }),
  onLoaded: (detail) => {
    selectedRoleIds.value = [...detail.roleIds]
  },
  onSubmit: async () => {
    const target = props.params
    if (!target)
      return null
    await api.systemUser.assignRoles({
      params: { id: target.userId },
      body: {
        roleIds: [...selectedRoleIds.value],
      },
    })
    return { userName: target.userName }
  },
  onSuccess: (result) => {
    if (result)
      emit('close', result)
  },
})

onMounted(() => {
  void ensureRoles()
})

defineExpose({ canClose })

const loading = computed(() => detailLoading.value || rolesLoading.value)
</script>

<template>
  <div>
    <NSpin :show="loading">
      <NCheckboxGroup v-model:value="selectedRoleIds">
        <div class="flex flex-col gap-2.5">
          <NCheckbox
            v-for="role in grantableRoles"
            :key="role.id"
            :value="role.id"
          >
            <div class="flex items-center gap-2">
              <span class="font-medium">{{ role.roleName }}</span>
              <span class="font-medium text-text-3">{{ role.roleCode }}</span>
            </div>
          </NCheckbox>
        </div>
      </NCheckboxGroup>
      <div
        v-if="!loading && grantableRoles.length === 0"
        class="text-sm text-[var(--ca-text-muted)] py-4 text-center"
      >
        {{ t('rbacPage.user.noGrantableRoles') }}
      </div>
    </NSpin>

    <ModalFooter
      v-bind="footerProps"
      :cancel-text="t('common.cancel')"
      :confirm-text="t('rbacPage.user.saveRoles')"
      @cancel="emit('close')"
      @confirm="submit()"
    />
  </div>
</template>
