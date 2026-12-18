<script setup lang="ts">
import type { FormRules, SelectOption, TreeSelectOption } from 'naive-ui'
import type {
  CreateMenuReq,
  MenuSelectNode,
  UpdateMenuReq,
} from '@ciallo-admin/api-client'
import { isValidHttpUrl, isValidSafeRoutePath } from '@web/common'
import { api } from '@/api/client'
import { useModalForm } from '@/hooks'
import type { MenuFormParams, MenuFormResult, MenuType } from './types'

const props = defineProps<{ params?: MenuFormParams }>()
const emit = defineEmits<{ close: [payload?: MenuFormResult] }>()

const { t } = useI18n()

const mode = props.params?.mode ?? 'create'
const editingRow = mode === 'edit'
  ? props.params?.row ?? null
  : null
const editingMenuId = editingRow?.id ?? null

const selectTreeNodes = ref<MenuSelectNode[]>([])

function initialType(): MenuType {
  if (editingRow) {
    return editingRow.menuType === 'DIR' || editingRow.menuType === 'BUTTON'
      ? editingRow.menuType
      : 'MENU'
  }
  return props.params?.defaultType ?? 'MENU'
}

const menuForm = reactive({
  parentId: editingRow
    ? editingRow.parentId || '0'
    : props.params?.parentId ?? '0',
  menuType: initialType(),
  menuName: editingRow?.menuName ?? '',
  routePath: editingRow?.routePath ?? '',
  permissionCode: editingRow?.permissionCode ?? '',
  icon: editingRow?.icon ?? '',
  sortOrder: editingRow?.sortOrder ?? 0,
  status: editingRow?.status ?? 1,
  visible: editingRow
    ? editingRow.visible
    : props.params?.defaultType === 'BUTTON'
      ? 0
      : 1,
  keepAlive: editingRow?.keepAlive ?? 0,
  isExternal: editingRow?.isExternal ?? 0,
  externalUrl: editingRow?.externalUrl ?? '',
  remark: editingRow?.remark ?? '',
})

const iconPresets = computed<SelectOption[]>(() => [
  {
    label: t('rbacPage.menu.iconLabels.dashboard'),
    value: 'i-tabler-layout-dashboard',
  },
  {
    label: t('rbacPage.menu.iconLabels.settings'),
    value: 'i-tabler-settings',
  },
  {
    label: t('rbacPage.menu.iconLabels.users'),
    value: 'i-tabler-id',
  },
  {
    label: t('rbacPage.menu.iconLabels.roles'),
    value: 'i-tabler-users-group',
  },
  {
    label: t('rbacPage.menu.iconLabels.menu'),
    value: 'i-tabler-menu-2',
  },
  {
    label: t('rbacPage.menu.iconLabels.dict'),
    value: 'i-tabler-book',
  },
  {
    label: t('rbacPage.menu.iconLabels.region'),
    value: 'i-tabler-map-pin',
  },
  {
    label: t('rbacPage.menu.iconLabels.files'),
    value: 'i-tabler-files',
  },
  {
    label: t('rbacPage.menu.iconLabels.logs'),
    value: 'i-tabler-history',
  },
  {
    label: t('rbacPage.menu.iconLabels.login'),
    value: 'i-tabler-login',
  },
  {
    label: t('rbacPage.menu.iconLabels.details'),
    value: 'i-tabler-list-details',
  },
  {
    label: t('rbacPage.menu.iconLabels.action'),
    value: 'i-tabler-click',
  },
  {
    label: t('rbacPage.menu.iconLabels.jobs'),
    value: 'i-tabler-clock-play',
  },
  {
    label: t('rbacPage.menu.iconLabels.api'),
    value: 'i-tabler-api',
  },
  {
    label: t('rbacPage.menu.iconLabels.server'),
    value: 'i-tabler-server',
  },
  {
    label: t('rbacPage.menu.iconLabels.route'),
    value: 'i-tabler-route',
  },
  {
    label: t('rbacPage.menu.iconLabels.schema'),
    value: 'i-tabler-braces',
  },
  {
    label: t('rbacPage.menu.iconLabels.shield'),
    value: 'i-tabler-shield-lock',
  },
])

function menuTypeLabel(menuType: string): string {
  if (menuType === 'DIR')
    return t('rbac.menu.typeDir')
  if (menuType === 'MENU')
    return t('rbac.menu.typeMenu')
  return t('rbac.menu.typeButton')
}

function toTreeSelectOptions(
  nodes: readonly MenuSelectNode[],
  excludeId: string | null,
): TreeSelectOption[] {
  const out: TreeSelectOption[] = []
  for (const node of nodes) {
    if (excludeId && node.id === excludeId)
      continue
    if (node.menuType === 'BUTTON')
      continue
    out.push({
      key: node.id,
      label: `[${menuTypeLabel(node.menuType)}] ${node.label}`,
      children:
        node.children.length > 0
          ? toTreeSelectOptions(node.children, excludeId)
          : undefined,
    })
  }
  return out
}

const parentSelectOptions = computed<TreeSelectOption[]>(() => [
  {
    key: '0',
    label: t('rbacPage.menu.rootParent'),
  },
  ...toTreeSelectOptions(selectTreeNodes.value, editingMenuId),
])

const formRules = computed<FormRules>(() => ({
  menuName: [
    {
      required: true,
      message: t('rbacPage.menu.menuNameRequired'),
      trigger: ['blur', 'input'],
    },
  ],
  routePath:
    menuForm.menuType === 'MENU' && menuForm.isExternal === 0
      ? [
          {
            required: true,
            message: t('rbacPage.menu.routeRequired'),
            trigger: ['blur', 'input'],
          },
          {
            validator: (_rule, val: string) =>
              !val || isValidSafeRoutePath(val)
                ? true
                : new Error(t('rbacPage.menu.routeInvalid')),
            trigger: ['blur', 'input'],
          },
        ]
      : [
          {
            validator: (_rule, val: string) =>
              !val?.trim() || isValidSafeRoutePath(val)
                ? true
                : new Error(t('rbacPage.menu.routeInvalid')),
            trigger: ['blur', 'input'],
          },
        ],
  externalUrl:
    menuForm.menuType === 'MENU' && menuForm.isExternal === 1
      ? [
          {
            required: true,
            message: t('rbacPage.menu.externalUrlRequired'),
            trigger: ['blur', 'input'],
          },
          {
            validator: (_rule, val: string) =>
              !val || isValidHttpUrl(val)
                ? true
                : new Error(t('rbacPage.menu.externalUrlInvalid')),
            trigger: ['blur', 'input'],
          },
        ]
      : [],
  permissionCode:
    menuForm.menuType === 'BUTTON'
      ? [
          {
            required: true,
            message: t('rbacPage.menu.permCodeRequired'),
            trigger: ['blur', 'input'],
          },
        ]
      : [],
}))

async function loadSelectTree(): Promise<void> {
  const res = await api.safe.systemMenu.selectTree({
    meta: { silent: true },
  })
  if (res.ok) {
    selectTreeNodes.value = res.data
  }
}

function buildPayload(): CreateMenuReq & UpdateMenuReq {
  const isButton = menuForm.menuType === 'BUTTON'
  const isDir = menuForm.menuType === 'DIR'
  const isExternal = !isButton && !isDir && menuForm.isExternal === 1

  return {
    parentId: menuForm.parentId || '0',
    menuType: menuForm.menuType,
    menuName: menuForm.menuName.trim(),
    routePath: isButton
      ? undefined
      : menuForm.routePath.trim() || undefined,
    permissionCode: isDir
      ? undefined
      : menuForm.permissionCode.trim() || undefined,
    icon: isButton
      ? undefined
      : menuForm.icon.trim() || undefined,
    sortOrder: menuForm.sortOrder,
    status: menuForm.status,
    visible: isButton ? 0 : menuForm.visible,
    keepAlive: isButton || isDir
      ? 0
      : menuForm.keepAlive,
    isExternal: isExternal ? 1 : 0,
    externalUrl: isExternal
      ? menuForm.externalUrl.trim() || undefined
      : undefined,
    remark: menuForm.remark.trim() || undefined,
  }
}

function renderIconOptionLabel(option: SelectOption) {
  return h('div', { class: 'flex items-center gap-2' }, [
    h(DynamicIcon, {
      name: String(option.value ?? ''),
      size: 16,
    }),
    h('span', String(option.label ?? option.value ?? '')),
  ])
}

const { setFormRef, submit, footerProps, canClose } = useModalForm<unknown, MenuFormResult | null>({
  onSubmit: async () => {
    const payload = buildPayload()
    if (mode === 'create') {
      await api.systemMenu.create({ body: payload })
      return { mode, menuName: payload.menuName }
    }
    if (editingMenuId) {
      await api.systemMenu.update({
        params: { id: editingMenuId },
        body: payload,
      })
      return { mode, menuName: payload.menuName }
    }
    return null
  },
  onSuccess: (result) => {
    if (result)
      emit('close', result)
  },
})

onMounted(() => {
  void loadSelectTree()
})

defineExpose({ canClose })
</script>

<template>
  <div>
    <NForm
      :ref="setFormRef"
      :model="menuForm"
      :rules="formRules"
      label-placement="top"
    >
      <div class="grid grid-cols-1 sm:grid-cols-2 gap-3">
        <NFormItem :label="t('rbac.menu.menuType')" path="menuType">
          <NRadioGroup v-model:value="menuForm.menuType">
            <NSpace>
              <NRadio value="DIR">
                {{ t("rbac.menu.typeDir") }}
              </NRadio>
              <NRadio value="MENU">
                {{ t("rbac.menu.typeMenu") }}
              </NRadio>
              <NRadio value="BUTTON">
                {{ t("rbac.menu.typeButton") }}
              </NRadio>
            </NSpace>
          </NRadioGroup>
        </NFormItem>

        <NFormItem :label="t('rbac.menu.parentMenu')" path="parentId">
          <NTreeSelect
            v-model:value="menuForm.parentId"
            :options="parentSelectOptions"
            default-expand-all
          />
        </NFormItem>
      </div>

      <div class="grid grid-cols-1 sm:grid-cols-2 gap-3">
        <NFormItem :label="t('rbac.menu.menuName')" path="menuName">
          <NInput v-model:value="menuForm.menuName" :placeholder="t('rbacPage.menu.menuNamePlaceholder')" />
        </NFormItem>

        <NFormItem :label="t('common.sortOrder')" path="sortOrder">
          <NInputNumber v-model:value="menuForm.sortOrder" :min="0" class="w-full" />
        </NFormItem>
      </div>

      <div
        v-if="menuForm.menuType !== 'BUTTON'"
        class="grid grid-cols-1 sm:grid-cols-2 gap-3"
      >
        <NFormItem :label="t('rbac.menu.icon')" path="icon">
          <NSelect
            v-model:value="menuForm.icon"
            :options="iconPresets"
            :render-label="renderIconOptionLabel"
            filterable
            tag
            clearable
            :placeholder="t('rbacPage.menu.iconPlaceholder')"
          />
        </NFormItem>

        <NFormItem
          v-if="menuForm.menuType === 'DIR' || menuForm.isExternal === 0"
          :label="t('rbac.menu.routePath')"
          path="routePath"
        >
          <NInput
            v-model:value="menuForm.routePath"
            :placeholder="t('rbacPage.menu.routePathPlaceholder')"
          />
        </NFormItem>

        <NFormItem
          v-else
          :label="t('rbac.menu.externalUrl')"
          path="externalUrl"
        >
          <NInput
            v-model:value="menuForm.externalUrl"
            :placeholder="t('rbacPage.menu.externalUrlPlaceholder')"
          />
        </NFormItem>
      </div>

      <NFormItem
        v-if="menuForm.menuType !== 'DIR'"
        :label="t('rbac.menu.permissionCode')"
        path="permissionCode"
      >
        <NInput
          v-model:value="menuForm.permissionCode"
          :placeholder="t('rbacPage.menu.permCodePlaceholder')"
        />
      </NFormItem>

      <div class="grid grid-cols-2 sm:grid-cols-4 gap-3">
        <NFormItem :label="t('common.status')">
          <NSwitch
            :value="menuForm.status === 1"
            @update:value="(v: boolean) => { menuForm.status = v ? 1 : 0; }"
          />
        </NFormItem>

        <NFormItem v-if="menuForm.menuType !== 'BUTTON'" :label="t('rbac.menu.visible')">
          <NSwitch
            :value="menuForm.visible === 1"
            @update:value="(v: boolean) => { menuForm.visible = v ? 1 : 0; }"
          />
        </NFormItem>

        <NFormItem v-if="menuForm.menuType === 'MENU'" :label="t('rbac.menu.keepAlive')">
          <NSwitch
            :value="menuForm.keepAlive === 1"
            @update:value="(v: boolean) => { menuForm.keepAlive = v ? 1 : 0; }"
          />
        </NFormItem>

        <NFormItem v-if="menuForm.menuType === 'MENU'" :label="t('rbac.menu.isExternal')">
          <NSwitch
            :value="menuForm.isExternal === 1"
            @update:value="(v: boolean) => { menuForm.isExternal = v ? 1 : 0; }"
          />
        </NFormItem>
      </div>

      <NFormItem :label="t('common.remark')" path="remark">
        <NInput
          v-model:value="menuForm.remark"
          type="textarea"
          :rows="2"
          :placeholder="t('rbacPage.menu.remarkPlaceholder')"
        />
      </NFormItem>
    </NForm>

    <ModalFooter
      v-bind="footerProps"
      :cancel-text="t('common.cancel')"
      :confirm-text="mode === 'create' ? t('common.create') : t('rbacPage.menu.saveChanges')"
      @cancel="emit('close')"
      @confirm="submit()"
    />
  </div>
</template>
