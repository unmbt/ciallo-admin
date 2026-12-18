<script setup lang="ts">
import type { FormRules, SelectOption, TreeSelectOption } from 'naive-ui'
import type { RoleTreeItem } from '@ciallo-admin/api-client'
import { isValidCodeIdentifier } from '@web/common'
import { api } from '@/api/client'
import { useModalForm } from '@/hooks'
import type { RoleFormParams, RoleFormResult } from './types'

const props = defineProps<{ params?: RoleFormParams }>()
const emit = defineEmits<{ close: [payload?: RoleFormResult] }>()

const { t } = useI18n()

const mode = props.params?.mode ?? 'create'
const editingRole = props.params?.role ?? null
const editingRoleId = mode === 'edit'
  ? editingRole?.id ?? null
  : null

const roleForm = reactive({
  parentId: mode === 'edit'
    ? editingRole?.parentId || '0'
    : props.params?.parentId ?? '0',
  roleCode: mode === 'edit'
    ? editingRole?.roleCode ?? ''
    : '',
  roleName: mode === 'edit'
    ? editingRole?.roleName ?? ''
    : '',
  sortOrder: mode === 'edit'
    ? editingRole?.sortOrder ?? 0
    : 0,
  status: mode === 'edit'
    ? editingRole?.status ?? 1
    : 1,
  dataScope: mode === 'edit'
    ? editingRole?.dataScope ?? 1
    : 1,
  remark: mode === 'edit'
    ? editingRole?.remark ?? ''
    : '',
})

const dataScopeOptions = computed<SelectOption[]>(() => [
  {
    label: t('rbacPage.role.scopeAll'),
    value: 1,
  },
  {
    label: t('rbacPage.role.scopeDeptSub'),
    value: 2,
  },
  {
    label: t('rbacPage.role.scopeDept'),
    value: 3,
  },
  {
    label: t('rbacPage.role.scopeSelf'),
    value: 4,
  },
  {
    label: t('rbacPage.role.scopeCustom'),
    value: 5,
  },
])

const roleFormRules = computed<FormRules>(() => ({
  roleCode:
    mode === 'create'
      ? [
          {
            required: true,
            message: t('rbacPage.role.roleCodeRequired'),
            trigger: ['blur', 'input'],
          },
          {
            validator: (_rule, val: string) =>
              !val || isValidCodeIdentifier(val)
                ? true
                : new Error(t('rbacPage.role.roleCodeInvalid')),
            trigger: ['blur', 'input'],
          },
        ]
      : [],
  roleName: [
    {
      required: true,
      message: t('rbacPage.role.roleNameRequired'),
      trigger: ['blur', 'input'],
    },
  ],
}))

function buildRoleSelectOptions(
  nodes: readonly RoleTreeItem[],
  excludeId: string | null,
): TreeSelectOption[] {
  const result: TreeSelectOption[] = []
  for (const node of nodes) {
    if (excludeId && node.id === excludeId)
      continue
    result.push({
      key: node.id,
      label: `${node.roleName} (${node.roleCode})`,
      children:
        node.children.length > 0
          ? buildRoleSelectOptions(node.children, excludeId)
          : undefined,
    })
  }
  return result
}

const parentRoleSelectOptions = computed<TreeSelectOption[]>(() => [
  {
    key: '0',
    label: t('rbacPage.role.rootParent'),
  },
  ...buildRoleSelectOptions(props.params?.roleTree ?? [], editingRoleId),
])

const { setFormRef, submit, footerProps, canClose } = useModalForm<unknown, RoleFormResult | null>({
  onSubmit: async () => {
    if (mode === 'create') {
      const created = await api.systemRole.create({
        body: {
          parentId: roleForm.parentId || '0',
          roleCode: roleForm.roleCode.trim(),
          roleName: roleForm.roleName.trim(),
          sortOrder: roleForm.sortOrder,
          status: roleForm.status,
          dataScope: roleForm.dataScope,
          remark: roleForm.remark.trim() || undefined,
        },
      })
      return { mode, id: created.id, roleName: created.roleName }
    }
    if (editingRoleId) {
      await api.systemRole.update({
        params: { id: editingRoleId },
        body: {
          parentId: roleForm.parentId || '0',
          roleName: roleForm.roleName.trim(),
          sortOrder: roleForm.sortOrder,
          status: roleForm.status,
          dataScope: roleForm.dataScope,
          remark: roleForm.remark.trim() || undefined,
        },
      })
      return {
        mode,
        id: editingRoleId,
        roleName: roleForm.roleName.trim(),
      }
    }
    return null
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
      :model="roleForm"
      :rules="roleFormRules"
      label-placement="top"
    >
      <NFormItem :label="t('rbacPage.role.parentHint')" path="parentId">
        <NTreeSelect
          v-model:value="roleForm.parentId"
          :options="parentRoleSelectOptions"
          default-expand-all
        />
      </NFormItem>

      <NFormItem :label="t('rbac.role.roleCode')" path="roleCode">
        <NInput
          v-model:value="roleForm.roleCode"
          :disabled="mode === 'edit'"
          :placeholder="t('rbacPage.role.roleCodePlaceholder')"
        />
      </NFormItem>

      <NFormItem :label="t('rbac.role.roleName')" path="roleName">
        <NInput v-model:value="roleForm.roleName" :placeholder="t('rbacPage.role.roleNamePlaceholder')" />
      </NFormItem>

      <div class="grid grid-cols-2 gap-3">
        <NFormItem :label="t('rbac.role.dataScope')" path="dataScope">
          <NSelect v-model:value="roleForm.dataScope" :options="dataScopeOptions" />
        </NFormItem>
        <NFormItem :label="t('common.sortOrder')" path="sortOrder">
          <NInputNumber v-model:value="roleForm.sortOrder" :min="0" class="w-full" />
        </NFormItem>
      </div>

      <NFormItem :label="t('common.status')" path="status">
        <NRadioGroup v-model:value="roleForm.status">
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
          v-model:value="roleForm.remark"
          type="textarea"
          :rows="2"
          :placeholder="t('rbacPage.role.remarkPlaceholder')"
        />
      </NFormItem>
    </NForm>

    <ModalFooter
      v-bind="footerProps"
      :cancel-text="t('common.cancel')"
      :confirm-text="mode === 'create' ? t('common.create') : t('rbacPage.role.saveChanges')"
      @cancel="emit('close')"
      @confirm="submit()"
    />
  </div>
</template>
