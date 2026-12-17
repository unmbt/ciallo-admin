<script setup lang="ts">
import { computed, h, onMounted, reactive, ref } from 'vue'
import type { VNodeChild } from 'vue'
import { useI18n } from 'vue-i18n'
import {

  NButton,
  NCard,
  NDataTable,
  NForm,
  NFormItem,
  NInput,
  NInputNumber,
  NModal,
  NPopconfirm,
  NRadio,
  NRadioGroup,
  NSelect,
  NSpace,
  NSwitch,
  NTag,
  NTreeSelect,

} from 'naive-ui'
import type { DataTableColumns, DataTableRowKey, FormInst, FormRules, SelectOption, TreeSelectOption } from 'naive-ui'
import type {
  CreateMenuReq,
  MenuSelectNode,
  MenuTreeItem,
  UpdateMenuReq,
} from '@ciallo-admin/api-client'
import {
  getExpandableTreeKeys,
  isValidHttpUrl,
  isValidSafeRoutePath,
  useLatestRequest,
  useSubmit,
} from '@web/common'
import { api } from '@/api/client'
import { showSuccessMessage } from '@/api/ui-bridge'
import DynamicIcon from '@/components/DynamicIcon.vue'
import QueryBar from '@/components/QueryBar.vue'
import { resolveMenuLabel } from '@/locales'
import { useAuthStore } from '@/stores/auth'

const authStore = useAuthStore()
const { t, locale } = useI18n()

const L = computed(() =>
  locale.value === 'zh-CN'
    ? {
        cardTitle: '菜单与权限点',
        searchPlaceholder: '搜索菜单名称、路由路径或权限标识',
        routeOrUrl: '路由 / 外链',
        shown: '显示',
        hidden: '隐藏',
        rootParent: '根节点（顶级菜单）',
        createTitle: '新增菜单 / 权限点',
        editTitlePrefix: '编辑菜单',
        menuNameRequired: '请输入菜单名称',
        routeRequired: '内部菜单必须填写路由路径',
        routeInvalid: '路径不能包含 \'..\'、\'//\' 或 \'\\\'',
        externalUrlRequired: '外链菜单必须填写外链地址',
        externalUrlInvalid: '请输入合法的 http(s) URL',
        permCodeRequired: '按钮权限必须填写权限标识',
        menuNamePlaceholder: '例如：用户管理',
        iconPlaceholder: '选择或输入 i-tabler-...',
        routePathPlaceholder: '例如：/system/user',
        externalUrlPlaceholder: 'https://example.com',
        permCodePlaceholder: '例如：system:user:create',
        remarkPlaceholder: '可选说明备注',
        saveChanges: '保存修改',
        createdMsg: (name: string) => `菜单「${name}」已创建`,
        updatedMsg: (name: string) => `菜单「${name}」已更新`,
        deletedMsg: (name: string) => `菜单「${name}」已删除`,
        deleteConfirm: (name: string) =>
          `确定删除菜单「${name}」吗？需先删除所有下级节点。`,
        iconLabels: {
          dashboard: '工作台',
          settings: '系统设置',
          users: '用户',
          roles: '角色群组',
          menu: '菜单列表',
          dict: '字典手册',
          region: '地图定位',
          files: '文件存储',
          logs: '历史日志',
          login: '登录记录',
          details: '操作详情',
          action: '行为点击',
          jobs: '定时任务',
          api: 'API 接口',
          server: '服务节点',
          route: '路由规则',
          schema: '数据结构',
          shield: '安全防护',
        },
      }
    : {
        cardTitle: 'Menus & Permission Points',
        searchPlaceholder: 'Search menu name, path, or permission',
        routeOrUrl: 'Route / URL',
        shown: 'Shown',
        hidden: 'Hidden',
        rootParent: 'Root (Top-level)',
        createTitle: 'Create Menu / Permission',
        editTitlePrefix: 'Edit',
        menuNameRequired: 'Menu name is required',
        routeRequired: 'Route path is required for internal MENU',
        routeInvalid: 'Path must not contain \'..\', \'//\', or \'\\\'',
        externalUrlRequired: 'External URL is required',
        externalUrlInvalid: 'Must be a valid http(s) URL',
        permCodeRequired: 'Permission code is required for BUTTON',
        menuNamePlaceholder: 'e.g. Users',
        iconPlaceholder: 'Select or type i-tabler-...',
        routePathPlaceholder: 'e.g. /system/user',
        externalUrlPlaceholder: 'https://example.com',
        permCodePlaceholder: 'e.g. system:user:create',
        remarkPlaceholder: 'Optional description',
        saveChanges: 'Save Changes',
        createdMsg: (name: string) => `Menu "${name}" created`,
        updatedMsg: (name: string) => `Menu "${name}" updated`,
        deletedMsg: (name: string) => `Menu "${name}" deleted`,
        deleteConfirm: (name: string) =>
          `Delete menu "${name}"? Child nodes must be removed first.`,
        iconLabels: {
          dashboard: 'Dashboard',
          settings: 'Settings',
          users: 'Users',
          roles: 'Roles',
          menu: 'Menu',
          dict: 'Book / Dict',
          region: 'Map Pin / Region',
          files: 'Files',
          logs: 'History / Logs',
          login: 'Login',
          details: 'Details',
          action: 'Click / Action',
          jobs: 'Clock / Jobs',
          api: 'API / Service',
          server: 'Server',
          route: 'Route',
          schema: 'Braces / Schema',
          shield: 'Shield',
        },
      },
)

const canCreate = computed(() => authStore.hasPerm('system:menu:create'))
const canUpdate = computed(() => authStore.hasPerm('system:menu:update'))
const canDelete = computed(() => authStore.hasPerm('system:menu:delete'))

const filters = reactive<{
  keyword: string
  status: number | null
}>({
  keyword: '',
  status: null,
})

const statusOptions = computed<SelectOption[]>(() => [
  {
    label: t('common.enabled'),
    value: 1,
  },
  {
    label: t('common.disabled'),
    value: 0,
  },
])

const iconPresets = computed<SelectOption[]>(() => [
  { label: L.value.iconLabels.dashboard, value: 'i-tabler-layout-dashboard' },
  { label: L.value.iconLabels.settings, value: 'i-tabler-settings' },
  { label: L.value.iconLabels.users, value: 'i-tabler-id' },
  { label: L.value.iconLabels.roles, value: 'i-tabler-users-group' },
  { label: L.value.iconLabels.menu, value: 'i-tabler-menu-2' },
  { label: L.value.iconLabels.dict, value: 'i-tabler-book' },
  { label: L.value.iconLabels.region, value: 'i-tabler-map-pin' },
  { label: L.value.iconLabels.files, value: 'i-tabler-files' },
  { label: L.value.iconLabels.logs, value: 'i-tabler-history' },
  { label: L.value.iconLabels.login, value: 'i-tabler-login' },
  { label: L.value.iconLabels.details, value: 'i-tabler-list-details' },
  { label: L.value.iconLabels.action, value: 'i-tabler-click' },
  { label: L.value.iconLabels.jobs, value: 'i-tabler-clock-play' },
  { label: L.value.iconLabels.api, value: 'i-tabler-api' },
  { label: L.value.iconLabels.server, value: 'i-tabler-server' },
  { label: L.value.iconLabels.route, value: 'i-tabler-route' },
  { label: L.value.iconLabels.schema, value: 'i-tabler-braces' },
  { label: L.value.iconLabels.shield, value: 'i-tabler-shield-lock' },
])

const menuTree = ref<MenuTreeItem[]>([])
const selectTreeNodes = ref<MenuSelectNode[]>([])
const expandedRowKeys = ref<DataTableRowKey[]>([])

const treeReq = useLatestRequest(async () => {
  const list = await api.systemMenu.tree({
    query: {
      keyword: filters.keyword.trim() || undefined,
      status: filters.status ?? undefined,
    },
  })
  menuTree.value = list
  if (expandedRowKeys.value.length === 0) {
    expandedRowKeys.value = getExpandableTreeKeys(list)
  }
})

async function loadSelectTree(): Promise<void> {
  const res = await api.safe.systemMenu.selectTree({
    meta: { silent: true },
  })
  if (res.ok) {
    selectTreeNodes.value = res.data
  }
}

function expandAll(): void {
  expandedRowKeys.value = getExpandableTreeKeys(menuTree.value)
}

function collapseAll(): void {
  expandedRowKeys.value = []
}

function handleSearch(): void {
  void treeReq.run()
}

function handleReset(): void {
  filters.keyword = ''
  filters.status = null
  void treeReq.run()
}

// --- Create / Edit Modal ---
const modalVisible = ref(false)
const modalMode = ref<'create' | 'edit'>('create')
const editingMenuId = ref<string | null>(null)
const formRef = ref<FormInst | null>(null)

const menuForm = reactive({
  parentId: '0',
  menuType: 'MENU' as 'DIR' | 'MENU' | 'BUTTON',
  menuName: '',
  routePath: '',
  permissionCode: '',
  icon: '',
  sortOrder: 0,
  status: 1,
  visible: 1,
  keepAlive: 0,
  isExternal: 0,
  externalUrl: '',
  remark: '',
})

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
  { key: '0', label: L.value.rootParent },
  ...toTreeSelectOptions(selectTreeNodes.value, editingMenuId.value),
])

const formRules = computed<FormRules>(() => ({
  menuName: [
    {
      required: true,
      message: L.value.menuNameRequired,
      trigger: ['blur', 'input'],
    },
  ],
  routePath:
    menuForm.menuType === 'MENU' && menuForm.isExternal === 0
      ? [
          {
            required: true,
            message: L.value.routeRequired,
            trigger: ['blur', 'input'],
          },
          {
            validator: (_rule, val: string) =>
              !val || isValidSafeRoutePath(val)
                ? true
                : new Error(L.value.routeInvalid),
            trigger: ['blur', 'input'],
          },
        ]
      : [
          {
            validator: (_rule, val: string) =>
              !val?.trim() || isValidSafeRoutePath(val)
                ? true
                : new Error(L.value.routeInvalid),
            trigger: ['blur', 'input'],
          },
        ],
  externalUrl:
    menuForm.menuType === 'MENU' && menuForm.isExternal === 1
      ? [
          {
            required: true,
            message: L.value.externalUrlRequired,
            trigger: ['blur', 'input'],
          },
          {
            validator: (_rule, val: string) =>
              !val || isValidHttpUrl(val)
                ? true
                : new Error(L.value.externalUrlInvalid),
            trigger: ['blur', 'input'],
          },
        ]
      : [],
  permissionCode:
    menuForm.menuType === 'BUTTON'
      ? [
          {
            required: true,
            message: L.value.permCodeRequired,
            trigger: ['blur', 'input'],
          },
        ]
      : [],
}))

function resetForm(): void {
  menuForm.parentId = '0'
  menuForm.menuType = 'MENU'
  menuForm.menuName = ''
  menuForm.routePath = ''
  menuForm.permissionCode = ''
  menuForm.icon = ''
  menuForm.sortOrder = 0
  menuForm.status = 1
  menuForm.visible = 1
  menuForm.keepAlive = 0
  menuForm.isExternal = 0
  menuForm.externalUrl = ''
  menuForm.remark = ''
}

async function openCreateModal(
  parentId = '0',
  defaultType: 'DIR' | 'MENU' | 'BUTTON' = 'MENU',
): Promise<void> {
  modalMode.value = 'create'
  editingMenuId.value = null
  resetForm()
  menuForm.parentId = parentId
  menuForm.menuType = defaultType
  if (defaultType === 'BUTTON') {
    menuForm.visible = 0
  }
  modalVisible.value = true
  await loadSelectTree()
}

async function openEditModal(row: MenuTreeItem): Promise<void> {
  modalMode.value = 'edit'
  editingMenuId.value = row.id
  resetForm()
  menuForm.parentId = row.parentId || '0'
  menuForm.menuType
    = row.menuType === 'DIR' || row.menuType === 'BUTTON'
      ? row.menuType
      : 'MENU'
  menuForm.menuName = row.menuName
  menuForm.routePath = row.routePath ?? ''
  menuForm.permissionCode = row.permissionCode ?? ''
  menuForm.icon = row.icon ?? ''
  menuForm.sortOrder = row.sortOrder
  menuForm.status = row.status
  menuForm.visible = row.visible
  menuForm.keepAlive = row.keepAlive
  menuForm.isExternal = row.isExternal
  menuForm.externalUrl = row.externalUrl ?? ''
  menuForm.remark = row.remark ?? ''
  modalVisible.value = true
  await loadSelectTree()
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

const saveSubmit = useSubmit(
  async () => {
    const payload = buildPayload()
    if (modalMode.value === 'create') {
      await api.systemMenu.create({ body: payload })
      showSuccessMessage(L.value.createdMsg(payload.menuName))
    }
    else if (editingMenuId.value) {
      await api.systemMenu.update({
        params: { id: editingMenuId.value },
        body: payload,
      })
      showSuccessMessage(L.value.updatedMsg(payload.menuName))
    }
    modalVisible.value = false
    await Promise.all([
      treeReq.run(),
      authStore.refreshNavMenus(),
    ])
  },
  {
    validate: async () => {
      if (!formRef.value)
        return
      await formRef.value.validate()
    },
  },
)

async function handleDelete(row: MenuTreeItem): Promise<void> {
  try {
    await api.systemMenu.delete({
      params: { id: row.id },
    })
    showSuccessMessage(L.value.deletedMsg(row.menuName))
    await Promise.all([
      treeReq.run(),
      authStore.refreshNavMenus(),
    ])
  }
  catch {
    // Handled globally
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

const columns = computed<DataTableColumns<MenuTreeItem>>(() => [
  {
    title: t('rbac.menu.menuName'),
    key: 'menuName',
    width: 240,
    render: (row) => {
      const displayName = resolveMenuLabel(row.routePath, row.menuName, t)
      return h('div', { class: 'inline-flex items-center gap-2 align-middle' }, [
        row.icon
          ? h(DynamicIcon, { name: row.icon, size: 16 })
          : null,
        h('span', { class: 'font-medium' }, displayName),
      ])
    },
  },
  {
    title: t('rbac.menu.menuType'),
    key: 'menuType',
    width: 100,
    render: (row) => {
      const tone
        = row.menuType === 'DIR'
          ? 'info'
          : row.menuType === 'MENU'
            ? 'primary'
            : 'warning'
      return h(
        NTag,
        { size: 'small', bordered: false, type: tone },
        () => menuTypeLabel(row.menuType),
      )
    },
  },
  {
    title: L.value.routeOrUrl,
    key: 'routePath',
    width: 220,
    ellipsis: { tooltip: true },
    render: (row) => {
      if (row.isExternal === 1 && row.externalUrl) {
        return h('span', { class: 'text-sm text-blue-600' }, row.externalUrl)
      }
      return row.routePath
        ? h('code', { class: 'text-sm' }, row.routePath)
        : '-'
    },
  },
  {
    title: t('rbac.menu.permissionCode'),
    key: 'permissionCode',
    width: 220,
    ellipsis: { tooltip: true },
    render: row =>
      row.permissionCode
        ? h('code', { class: 'text-sm' }, row.permissionCode)
        : '-',
  },
  {
    title: t('common.sortOrder'),
    key: 'sortOrder',
    width: 72,
  },
  {
    title: t('rbac.menu.visible'),
    key: 'visible',
    width: 90,
    render: row =>
      row.menuType === 'BUTTON'
        ? '-'
        : h(
            NTag,
            {
              size: 'small',
              bordered: false,
              type: row.visible === 1
                ? 'success'
                : 'default',
            },
            () => (row.visible === 1
              ? L.value.shown
              : L.value.hidden),
          ),
  },
  {
    title: t('common.status'),
    key: 'status',
    width: 90,
    render: row =>
      h(
        NTag,
        {
          size: 'small',
          bordered: false,
          type: row.status === 1
            ? 'success'
            : 'warning',
        },
        () => (row.status === 1
          ? t('common.enabled')
          : t('common.disabled')),
      ),
  },
  {
    title: t('common.actions'),
    key: 'actions',
    width: 250,
    fixed: 'right',
    render: (row) => {
      const actions: VNodeChild[] = []
      if (canCreate.value && row.menuType !== 'BUTTON') {
        actions.push(
          h(
            NButton,
            {
              size: 'small',
              secondary: true,
              onClick: () =>
                void openCreateModal(
                  row.id,
                  row.menuType === 'DIR'
                    ? 'MENU'
                    : 'BUTTON',
                ),
            },
            () => t('rbac.menu.addChild'),
          ),
        )
      }
      if (canUpdate.value) {
        actions.push(
          h(
            NButton,
            {
              size: 'small',
              secondary: true,
              type: 'primary',
              onClick: () => void openEditModal(row),
            },
            () => t('common.edit'),
          ),
        )
      }
      if (canDelete.value) {
        actions.push(
          h(
            NPopconfirm,
            {
              onPositiveClick: () => void handleDelete(row),
            },
            {
              trigger: () =>
                h(
                  NButton,
                  { size: 'small', secondary: true, type: 'error' },
                  () => t('common.delete'),
                ),
              default: () => L.value.deleteConfirm(row.menuName),
            },
          ),
        )
      }
      return h(NSpace, { size: 6 }, () => actions)
    },
  },
])

onMounted(() => {
  void treeReq.run()
})
</script>

<template>
  <div class="flex flex-col gap-4">
    <QueryBar
      :loading="treeReq.loading.value"
      @search="handleSearch"
      @reset="handleReset"
    >
      <NInput
        v-model:value="filters.keyword"
        :placeholder="L.searchPlaceholder"
        clearable
        class="w-280px"
        @clear="handleSearch"
      />
      <NSelect
        v-model:value="filters.status"
        :options="statusOptions"
        :placeholder="t('common.status')"
        clearable
        class="w-140px"
        @update:value="handleSearch"
      />
    </QueryBar>

    <NCard :bordered="false" class="shadow-sm" content-style="padding: 16px;">
      <div class="flex items-center justify-between flex-wrap gap-3 mb-4">
        <div class="flex items-center flex-wrap gap-2">
          <span class="text-base font-semibold mr-2">{{ L.cardTitle }}</span>
          <NButton
            v-if="canCreate"
            type="primary"
            size="small"
            @click="openCreateModal('0', 'DIR')"
          >
            <template #icon>
              <DynamicIcon name="i-tabler-plus" :size="15" />
            </template>
            {{ t("rbac.menu.createMenu") }}
          </NButton>
          <NButton size="small" secondary @click="expandAll">
            {{ t("common.expandAll") }}
          </NButton>
          <NButton size="small" secondary @click="collapseAll">
            {{ t("common.collapseAll") }}
          </NButton>
        </div>

        <NButton quaternary circle size="small" @click="treeReq.run()">
          <template #icon>
            <DynamicIcon name="i-tabler-refresh" :size="16" />
          </template>
        </NButton>
      </div>

      <NDataTable
        v-model:expanded-row-keys="expandedRowKeys"
        :columns="columns"
        :data="menuTree"
        :loading="treeReq.loading.value"
        :row-key="(row: MenuTreeItem) => row.id"
        children-key="children"
        :pagination="false"
        :scroll-x="1280"
        :bordered="false"
        :single-line="false"
      />
    </NCard>

    <!-- Create / Edit Menu Modal -->
    <NModal
      v-model:show="modalVisible"
      preset="card"
      :title="
        modalMode === 'create'
          ? L.createTitle
          : `${L.editTitlePrefix} · ${menuForm.menuName}`
      "
      style="width: 580px; max-width: calc(100vw - 32px)"
      :mask-closable="!saveSubmit.busy.value"
    >
      <NForm
        ref="formRef"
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
            <NInput v-model:value="menuForm.menuName" :placeholder="L.menuNamePlaceholder" />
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
              :placeholder="L.iconPlaceholder"
            />
          </NFormItem>

          <NFormItem
            v-if="menuForm.menuType === 'DIR' || menuForm.isExternal === 0"
            :label="t('rbac.menu.routePath')"
            path="routePath"
          >
            <NInput
              v-model:value="menuForm.routePath"
              :placeholder="L.routePathPlaceholder"
            />
          </NFormItem>

          <NFormItem
            v-else
            :label="t('rbac.menu.externalUrl')"
            path="externalUrl"
          >
            <NInput
              v-model:value="menuForm.externalUrl"
              :placeholder="L.externalUrlPlaceholder"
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
            :placeholder="L.permCodePlaceholder"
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
            :placeholder="L.remarkPlaceholder"
          />
        </NFormItem>
      </NForm>

      <template #footer>
        <NSpace justify="end">
          <NButton
            size="small"
            :disabled="saveSubmit.busy.value"
            @click="modalVisible = false"
          >
            {{ t("common.cancel") }}
          </NButton>
          <NButton
            type="primary"
            size="small"
            :loading="saveSubmit.busy.value"
            @click="saveSubmit.submit()"
          >
            {{ modalMode === "create" ? t("common.create") : L.saveChanges }}
          </NButton>
        </NSpace>
      </template>
    </NModal>
  </div>
</template>
