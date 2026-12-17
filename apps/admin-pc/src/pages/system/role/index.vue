<script setup lang="ts">
import { computed, h, onMounted, reactive, ref, watch } from 'vue'
import { useI18n } from 'vue-i18n'
import {

  NAlert,
  NButton,
  NCard,
  NEmpty,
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
  NSpin,
  NSwitch,
  NTabPane,
  NTabs,
  NTag,
  NTree,
  NTreeSelect,

} from 'naive-ui'
import type { DataTableColumns, DataTableRowKey, FormInst, FormRules, SelectOption, TreeOption, TreeSelectOption } from 'naive-ui'
import type {
  MenuTreeItem,
  RoleTreeItem,
  UserItem,
} from '@ciallo-admin/api-client'
import {
  findTreeNode,
  flattenTree,
  formatDateTime,
  getExpandableTreeKeys,
  isValidCodeIdentifier,
  useLatestRequest,
  usePagination,
  useSubmit,
} from '@web/common'
import { api } from '@/api/client'
import { showSuccessMessage } from '@/api/ui-bridge'
import DataTable from '@/components/DataTable.vue'
import DynamicIcon from '@/components/DynamicIcon.vue'
import { resolveMenuLabel } from '@/locales'
import { useAuthStore } from '@/stores/auth'

const authStore = useAuthStore()
const { t, locale } = useI18n()

const L = computed(() =>
  locale.value === 'zh-CN'
    ? {
        filterRoles: '筛选角色...',
        noRoles: '暂无角色数据',
        usersCount: (n: string | number) => `${n} 人`,
        rootParent: '根节点（顶级角色）',
        parentHint: '上级角色（仅用于层级展示）',
        roleCodeRequired: '请输入角色编码',
        roleCodeInvalid: '仅支持字母、数字、:、_、-（最多 64 位）',
        roleNameRequired: '请输入角色名称',
        roleCodePlaceholder: '例如 ROLE_AUDITOR',
        roleNamePlaceholder: '请输入角色显示名称',
        remarkPlaceholder: '可选角色说明',
        scopeAll: '全部数据',
        scopeDeptSub: '本部门及子部门',
        scopeDept: '仅本部门',
        scopeSelf: '仅本人',
        scopeCustom: '自定义范围',
        scopeFallback: (v: number) => `范围 ${v}`,
        noMenuPerm: '当前账号缺少 system:role:assignMenus 权限，无法修改角色菜单授权。',
        noMemberPerm: '当前账号缺少 system:role:assignUsers 权限，无法管理角色成员。',
        filterMenuTree: '搜索菜单树...',
        noGrantableMenus: '暂无可授权菜单',
        searchMembers: '搜索成员用户名或昵称...',
        searchCandidates: '按用户名或昵称搜索用户...',
        addMembersTo: (name: string) => `添加成员至「${name}」`,
        addSelected: (n: number) => `添加已选 (${n})`,
        saveChanges: '保存修改',
        createdMsg: (name: string) => `角色「${name}」已创建`,
        deletedMsg: (name: string) => `角色「${name}」已删除`,
        menusSavedMsg: (name: string) => `已保存角色「${name}」的菜单权限`,
        memberRemovedMsg: (name: string) => `已移除成员「${name}」`,
        membersAddedMsg: (count: number, role: string) =>
          `已向角色「${role}」添加 ${count} 名成员`,
        deleteRoleConfirm: (name: string) =>
          `确定删除角色「${name}」吗？需先删除所有子角色。`,
        removeMemberConfirm: (name: string) =>
          `确定从当前角色移除「${name}」吗？`,
      }
    : {
        filterRoles: 'Filter roles...',
        noRoles: 'No roles found',
        usersCount: (n: string | number) => `${n} users`,
        rootParent: 'Root (Top-level Role)',
        parentHint: 'Parent Role (display hierarchy only)',
        roleCodeRequired: 'Role code is required',
        roleCodeInvalid: 'Use letters, digits, :, _, - (max 64 chars)',
        roleNameRequired: 'Role name is required',
        roleCodePlaceholder: 'e.g. ROLE_AUDITOR',
        roleNamePlaceholder: 'Display name',
        remarkPlaceholder: 'Optional description',
        scopeAll: 'All Data',
        scopeDeptSub: 'Dept & Sub-Depts',
        scopeDept: 'Dept Only',
        scopeSelf: 'Self Only',
        scopeCustom: 'Custom Scope',
        scopeFallback: (v: number) => `Scope ${v}`,
        noMenuPerm: 'You do not have `system:role:assignMenus` permission to edit role menu grants.',
        noMemberPerm: 'You do not have `system:role:assignUsers` permission to manage role members.',
        filterMenuTree: 'Filter menu tree...',
        noGrantableMenus: 'No grantable menus available',
        searchMembers: 'Search members...',
        searchCandidates: 'Search users by username or display name...',
        addMembersTo: (name: string) => `Add Members to ${name}`,
        addSelected: (n: number) => `Add Selected (${n})`,
        saveChanges: 'Save Changes',
        createdMsg: (name: string) => `Role "${name}" created`,
        deletedMsg: (name: string) => `Role "${name}" deleted`,
        menusSavedMsg: (name: string) => `Menu permissions saved for "${name}"`,
        memberRemovedMsg: (name: string) => `Removed "${name}" from role`,
        membersAddedMsg: (count: number, role: string) =>
          `Added ${count} member(s) to "${role}"`,
        deleteRoleConfirm: (name: string) =>
          `Delete role "${name}"? Child roles must be removed first.`,
        removeMemberConfirm: (name: string) =>
          `Remove "${name}" from this role?`,
      },
)

const canCreate = computed(() => authStore.hasPerm('system:role:create'))
const canUpdate = computed(() => authStore.hasPerm('system:role:update'))
const canDelete = computed(() => authStore.hasPerm('system:role:delete'))
const canAssignMenus = computed(() =>
  authStore.hasPerm('system:role:assignMenus'),
)
const canAssignUsers = computed(() =>
  authStore.hasPerm('system:role:assignUsers'),
)

const dataScopeOptions = computed<SelectOption[]>(() => [
  { label: L.value.scopeAll, value: 1 },
  { label: L.value.scopeDeptSub, value: 2 },
  { label: L.value.scopeDept, value: 3 },
  { label: L.value.scopeSelf, value: 4 },
  { label: L.value.scopeCustom, value: 5 },
])

const dataScopeLabels = computed<Record<number, string>>(() => ({
  1: L.value.scopeAll,
  2: L.value.scopeDeptSub,
  3: L.value.scopeDept,
  4: L.value.scopeSelf,
  5: L.value.scopeCustom,
}))

const statusFilterOptions = computed<SelectOption[]>(() => [
  {
    label: t('common.enabled'),
    value: 1,
  },
  {
    label: t('common.disabled'),
    value: 0,
  },
])

// --- Left Pane: Role Tree ---
const roleKeyword = ref('')
const roleStatusFilter = ref<number | null>(null)
const roleTree = ref<RoleTreeItem[]>([])
const selectedRoleId = ref<string | null>(null)
const expandedRoleKeys = ref<string[]>([])
const activeTab = ref<'menus' | 'members'>('menus')

const selectedRole = computed<RoleTreeItem | null>(() => {
  if (!selectedRoleId.value)
    return null
  return findTreeNode(roleTree.value, selectedRoleId.value) ?? null
})

function toRoleTreeOptions(nodes: readonly RoleTreeItem[]): TreeOption[] {
  return nodes.map(node => ({
    key: node.id,
    label: node.roleName,
    role: node,
    children: node.children.length > 0
      ? toRoleTreeOptions(node.children)
      : undefined,
  }))
}

const roleTreeOptions = computed<TreeOption[]>(() =>
  toRoleTreeOptions(roleTree.value),
)

function renderRoleSuffix({ option }: { option: TreeOption }) {
  const role = option.role as RoleTreeItem | undefined
  if (!role)
    return null
  return h(
    NSpace,
    { size: 4, align: 'center' },
    () => [
      h(
        NTag,
        {
          size: 'small',
          bordered: false,
          type: role.status === 1
            ? 'info'
            : 'warning',
        },
        () => L.value.usersCount(role.userCount),
      ),
    ],
  )
}

const roleTreeReq = useLatestRequest(async () => {
  const list = await api.systemRole.tree({
    query: {
      keyword: roleKeyword.value.trim() || undefined,
      status: roleStatusFilter.value ?? undefined,
    },
  })
  roleTree.value = list
  expandedRoleKeys.value = getExpandableTreeKeys(list).map(String)

  if (selectedRoleId.value && !findTreeNode(list, selectedRoleId.value)) {
    selectedRoleId.value = list[0]?.id ?? null
  }
  else if (!selectedRoleId.value && list[0]) {
    selectedRoleId.value = list[0].id
  }
})

function handleSelectRole(keys: Array<string | number>): void {
  const first = keys[0]
  selectedRoleId.value = first !== undefined
    ? String(first)
    : null
}

// --- Create / Edit Role Modal ---
const roleModalVisible = ref(false)
const roleModalMode = ref<'create' | 'edit'>('create')
const editingRoleId = ref<string | null>(null)
const roleFormRef = ref<FormInst | null>(null)

const roleForm = reactive({
  parentId: '0',
  roleCode: '',
  roleName: '',
  sortOrder: 0,
  status: 1,
  dataScope: 1,
  remark: '',
})

const roleFormRules = computed<FormRules>(() => ({
  roleCode:
    roleModalMode.value === 'create'
      ? [
          {
            required: true,
            message: L.value.roleCodeRequired,
            trigger: ['blur', 'input'],
          },
          {
            validator: (_rule, val: string) =>
              !val || isValidCodeIdentifier(val)
                ? true
                : new Error(L.value.roleCodeInvalid),
            trigger: ['blur', 'input'],
          },
        ]
      : [],
  roleName: [
    {
      required: true,
      message: L.value.roleNameRequired,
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
  { key: '0', label: L.value.rootParent },
  ...buildRoleSelectOptions(roleTree.value, editingRoleId.value),
])

function openCreateRoleModal(parentId = '0'): void {
  roleModalMode.value = 'create'
  editingRoleId.value = null
  roleForm.parentId = parentId
  roleForm.roleCode = ''
  roleForm.roleName = ''
  roleForm.sortOrder = 0
  roleForm.status = 1
  roleForm.dataScope = 1
  roleForm.remark = ''
  roleModalVisible.value = true
}

function openEditRoleModal(role: RoleTreeItem): void {
  roleModalMode.value = 'edit'
  editingRoleId.value = role.id
  roleForm.parentId = role.parentId || '0'
  roleForm.roleCode = role.roleCode
  roleForm.roleName = role.roleName
  roleForm.sortOrder = role.sortOrder
  roleForm.status = role.status
  roleForm.dataScope = role.dataScope
  roleForm.remark = role.remark ?? ''
  roleModalVisible.value = true
}

const saveRoleSubmit = useSubmit(
  async () => {
    if (roleModalMode.value === 'create') {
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
      showSuccessMessage(L.value.createdMsg(created.roleName))
      selectedRoleId.value = created.id
    }
    else if (editingRoleId.value) {
      await api.systemRole.update({
        params: { id: editingRoleId.value },
        body: {
          parentId: roleForm.parentId || '0',
          roleName: roleForm.roleName.trim(),
          sortOrder: roleForm.sortOrder,
          status: roleForm.status,
          dataScope: roleForm.dataScope,
          remark: roleForm.remark.trim() || undefined,
        },
      })
      showSuccessMessage(t('common.updateSuccess'))
    }
    roleModalVisible.value = false
    await roleTreeReq.run()
  },
  {
    validate: async () => {
      if (!roleFormRef.value)
        return
      await roleFormRef.value.validate()
    },
  },
)

async function handleDeleteRole(role: RoleTreeItem): Promise<void> {
  try {
    await api.systemRole.delete({
      params: { id: role.id },
    })
    showSuccessMessage(L.value.deletedMsg(role.roleName))
    if (selectedRoleId.value === role.id) {
      selectedRoleId.value = null
    }
    await roleTreeReq.run()
  }
  catch {
    // Handled globally
  }
}

// --- Right Pane Tab 1: Assigned Menus ---
const grantableMenus = ref<MenuTreeItem[]>([])
const checkedMenuIds = ref<string[]>([])
const expandedMenuKeys = ref<string[]>([])
const menuSearchPattern = ref('')
const cascadeMenuCheck = ref(false)

const allGrantableMenuIds = computed(() =>
  flattenTree(grantableMenus.value).map(m => m.id),
)

function toMenuTreeOptions(nodes: readonly MenuTreeItem[]): TreeOption[] {
  return nodes.map((node) => {
    const displayName = resolveMenuLabel(node.routePath, node.menuName, t)
    return {
      key: node.id,
      label: node.permissionCode
        ? `${displayName} (${node.permissionCode})`
        : displayName,
      menu: node,
      children: node.children.length > 0
        ? toMenuTreeOptions(node.children)
        : undefined,
    }
  })
}

const menuTreeOptions = computed<TreeOption[]>(() =>
  toMenuTreeOptions(grantableMenus.value),
)

function menuTypeLabel(menuType: string): string {
  if (menuType === 'DIR')
    return t('rbac.menu.typeDir')
  if (menuType === 'MENU')
    return t('rbac.menu.typeMenu')
  return t('rbac.menu.typeButton')
}

function renderMenuPrefix({ option }: { option: TreeOption }) {
  const menu = option.menu as MenuTreeItem | undefined
  if (!menu)
    return null
  const tagType
    = menu.menuType === 'DIR'
      ? 'info'
      : menu.menuType === 'MENU'
        ? 'primary'
        : 'warning'
  return h(
    NTag,
    { size: 'small', bordered: false, type: tagType },
    () => menuTypeLabel(menu.menuType),
  )
}

const roleMenusReq = useLatestRequest(async (roleId: string) => {
  if (!canAssignMenus.value)
    return
  const [menus, grantedIds] = await Promise.all([
    grantableMenus.value.length > 0
      ? Promise.resolve(grantableMenus.value)
      : api.systemAuthz.menus(),
    api.systemRole.menuIds({
      params: { id: roleId },
    }),
  ])
  grantableMenus.value = menus
  if (expandedMenuKeys.value.length === 0) {
    expandedMenuKeys.value = getExpandableTreeKeys(menus).map(String)
  }
  checkedMenuIds.value = [...grantedIds]
})

const saveMenusSubmit = useSubmit(async () => {
  if (!selectedRole.value)
    return
  await api.systemRole.assignMenus({
    params: { id: selectedRole.value.id },
    body: {
      menuIds: [...checkedMenuIds.value],
    },
  })
  showSuccessMessage(L.value.menusSavedMsg(selectedRole.value.roleName))
})

// --- Right Pane Tab 2: Role Members ---
const memberPagination = usePagination({ initialPageSize: 10 })
const memberKeyword = ref('')
const memberRows = ref<UserItem[]>([])

const membersReq = useLatestRequest(async (roleId: string) => {
  if (!canAssignUsers.value)
    return
  const res = await api.systemAuthz.users({
    query: {
      pageNum: memberPagination.pageNum.value,
      pageSize: memberPagination.pageSize.value,
      keyword: memberKeyword.value.trim() || undefined,
      roleId,
    },
  })
  memberRows.value = memberPagination.applyPageResult(res)
})

async function handleRemoveMember(user: UserItem): Promise<void> {
  if (!selectedRole.value)
    return
  try {
    await api.systemRole.removeUser({
      params: { id: selectedRole.value.id, userId: user.userId },
    })
    showSuccessMessage(L.value.memberRemovedMsg(user.userName))
    await Promise.all([
      membersReq.run(selectedRole.value.id),
      roleTreeReq.run(),
    ])
  }
  catch {
    // Handled globally
  }
}

const memberColumns = computed<DataTableColumns<UserItem>>(() => [
  {
    title: t('rbac.user.userName'),
    key: 'userName',
    width: 150,
  },
  {
    title: t('rbac.user.nickName'),
    key: 'nickName',
    width: 160,
  },
  {
    title: t('common.status'),
    key: 'status',
    width: 100,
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
    title: t('common.createdAt'),
    key: 'createdAt',
    width: 170,
    render: row => formatDateTime(row.createdAt),
  },
  {
    title: t('common.actions'),
    key: 'actions',
    width: 110,
    render: row =>
      canAssignUsers.value
        ? h(
            NPopconfirm,
            {
              onPositiveClick: () => void handleRemoveMember(row),
            },
            {
              trigger: () =>
                h(
                  NButton,
                  { size: 'small', secondary: true, type: 'error' },
                  () => t('rbac.role.removeMember'),
                ),
              default: () => L.value.removeMemberConfirm(row.userName),
            },
          )
        : null,
  },
])

// --- Add Members Modal ---
const addMembersVisible = ref(false)
const candidatePagination = usePagination({ initialPageSize: 10 })
const candidateKeyword = ref('')
const candidateRows = ref<UserItem[]>([])
const selectedCandidateIds = ref<DataTableRowKey[]>([])

const candidatesReq = useLatestRequest(async () => {
  const res = await api.systemAuthz.users({
    query: {
      pageNum: candidatePagination.pageNum.value,
      pageSize: candidatePagination.pageSize.value,
      keyword: candidateKeyword.value.trim() || undefined,
    },
  })
  candidateRows.value = candidatePagination.applyPageResult(res)
})

function openAddMembersModal(): void {
  candidateKeyword.value = ''
  selectedCandidateIds.value = []
  candidatePagination.setPage(1)
  addMembersVisible.value = true
  void candidatesReq.run()
}

const addMembersSubmit = useSubmit(async () => {
  if (!selectedRole.value || selectedCandidateIds.value.length === 0)
    return
  await api.systemRole.addUsers({
    params: { id: selectedRole.value.id },
    body: {
      userIds: selectedCandidateIds.value.map(String),
    },
  })
  showSuccessMessage(
    L.value.membersAddedMsg(selectedCandidateIds.value.length, selectedRole.value.roleName),
  )
  addMembersVisible.value = false
  await Promise.all([
    membersReq.run(selectedRole.value.id),
    roleTreeReq.run(),
  ])
})

const candidateColumns = computed<DataTableColumns<UserItem>>(() => [
  { type: 'selection' },
  {
    title: t('rbac.user.userName'),
    key: 'userName',
    width: 150,
  },
  {
    title: t('rbac.user.nickName'),
    key: 'nickName',
  },
  {
    title: t('common.status'),
    key: 'status',
    width: 100,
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
])

watch(selectedRoleId, (roleId) => {
  if (!roleId) {
    checkedMenuIds.value = []
    memberRows.value = []
    return
  }
  memberPagination.setPage(1)
  memberKeyword.value = ''
  void roleMenusReq.run(roleId)
  void membersReq.run(roleId)
})

onMounted(() => {
  void roleTreeReq.run()
})
</script>

<template>
  <div class="grid grid-cols-1 lg:grid-cols-12 gap-4 min-h-0">
    <!-- Left Pane: Searchable Role Tree -->
    <NCard
      :bordered="false"
      class="lg:col-span-4 shadow-sm"
      content-style="padding: 16px; display: flex; flex-direction: column; gap: 12px;"
    >
      <div class="flex items-center justify-between gap-2">
        <span class="text-base font-semibold">{{ t("rbac.role.roleTree") }}</span>
        <NSpace :size="6">
          <NButton
            v-if="canCreate"
            type="primary"
            size="small"
            @click="openCreateRoleModal('0')"
          >
            <template #icon>
              <DynamicIcon name="i-tabler-plus" :size="14" />
            </template>
            {{ t("rbac.role.createRole") }}
          </NButton>
          <NButton quaternary circle size="small" @click="roleTreeReq.run()">
            <template #icon>
              <DynamicIcon name="i-tabler-refresh" :size="15" />
            </template>
          </NButton>
        </NSpace>
      </div>

      <div class="flex gap-2">
        <NInput
          v-model:value="roleKeyword"
          :placeholder="L.filterRoles"
          clearable
          size="small"
          @keyup.enter="roleTreeReq.run()"
          @clear="roleTreeReq.run()"
        />
        <NSelect
          v-model:value="roleStatusFilter"
          :options="statusFilterOptions"
          :placeholder="t('common.status')"
          clearable
          size="small"
          class="w-110px shrink-0"
          @update:value="roleTreeReq.run()"
        />
      </div>

      <NSpin :show="roleTreeReq.loading.value">
        <div class="min-h-360px max-h-65vh overflow-y-auto">
          <NTree
            v-if="roleTreeOptions.length > 0"
            v-model:expanded-keys="expandedRoleKeys"
            block-line
            selectable
            :data="roleTreeOptions"
            :selected-keys="selectedRoleId ? [selectedRoleId] : []"
            :render-suffix="renderRoleSuffix"
            @update:selected-keys="handleSelectRole"
          />
          <NEmpty v-else :description="L.noRoles" class="py-12" />
        </div>
      </NSpin>
    </NCard>

    <!-- Right Pane: Role Detail, Assigned Menus, and Role Members -->
    <div class="lg:col-span-8 flex flex-col gap-4 min-w-0">
      <NCard v-if="!selectedRole" :bordered="false" class="shadow-sm">
        <NEmpty :description="t('rbac.role.selectRoleHint')" class="py-16" />
      </NCard>

      <template v-else>
        <NCard :bordered="false" class="shadow-sm" content-style="padding: 16px;">
          <div class="flex items-center justify-between flex-wrap gap-3">
            <div>
              <div class="flex items-center gap-2 flex-wrap">
                <span class="text-base font-semibold">{{ selectedRole.roleName }}</span>
                <NTag size="small" :bordered="false">
                  {{ selectedRole.roleCode }}
                </NTag>
                <NTag
                  size="small"
                  :bordered="false"
                  :type="selectedRole.status === 1 ? 'success' : 'warning'"
                >
                  {{ selectedRole.status === 1 ? t("common.enabled") : t("common.disabled") }}
                </NTag>
                <NTag size="small" :bordered="false" type="info">
                  {{
                    dataScopeLabels[selectedRole.dataScope]
                      ?? L.scopeFallback(selectedRole.dataScope)
                  }}
                </NTag>
              </div>
              <div
                v-if="selectedRole.remark"
                class="text-sm text-[var(--ca-text-muted)] mt-1"
              >
                {{ selectedRole.remark }}
              </div>
            </div>

            <NSpace :size="8">
              <NButton
                v-if="canCreate"
                size="small"
                secondary
                @click="openCreateRoleModal(selectedRole.id)"
              >
                {{ t("rbac.role.addChild") }}
              </NButton>
              <NButton
                v-if="canUpdate"
                size="small"
                secondary
                type="primary"
                @click="openEditRoleModal(selectedRole)"
              >
                {{ t("rbac.role.editRole") }}
              </NButton>
              <NPopconfirm
                v-if="canDelete"
                @positive-click="handleDeleteRole(selectedRole)"
              >
                <template #trigger>
                  <NButton size="small" secondary type="error">
                    {{ t("common.delete") }}
                  </NButton>
                </template>
                {{ L.deleteRoleConfirm(selectedRole.roleName) }}
              </NPopconfirm>
            </NSpace>
          </div>
        </NCard>

        <NCard :bordered="false" class="shadow-sm" content-style="padding: 16px;">
          <NTabs v-model:value="activeTab" type="line" animated>
            <NTabPane name="menus" :tab="t('rbac.role.assignedMenus')">
              <NAlert
                v-if="!canAssignMenus"
                type="info"
                :bordered="false"
              >
                {{ L.noMenuPerm }}
              </NAlert>
              <template v-else>
                <div class="flex items-center justify-between flex-wrap gap-2 mb-3">
                  <div class="flex items-center flex-wrap gap-2">
                    <NInput
                      v-model:value="menuSearchPattern"
                      :placeholder="L.filterMenuTree"
                      clearable
                      size="small"
                      class="w-220px"
                    />
                    <NButton
                      size="small"
                      quaternary
                      @click="expandedMenuKeys = getExpandableTreeKeys(grantableMenus).map(String)"
                    >
                      {{ t("common.expandAll") }}
                    </NButton>
                    <NButton size="small" quaternary @click="expandedMenuKeys = []">
                      {{ t("common.collapseAll") }}
                    </NButton>
                    <NButton
                      size="small"
                      quaternary
                      @click="checkedMenuIds = [...allGrantableMenuIds]"
                    >
                      {{ t("common.selectAll") }}
                    </NButton>
                    <NButton size="small" quaternary @click="checkedMenuIds = []">
                      {{ t("common.clear") }}
                    </NButton>
                    <div class="flex items-center gap-1.5 text-sm text-[var(--ca-text-muted)]">
                      <span>{{ t("rbac.role.cascadeCheck") }}</span>
                      <NSwitch v-model:value="cascadeMenuCheck" size="small" />
                    </div>
                  </div>
                  <NButton
                    type="primary"
                    size="small"
                    :loading="saveMenusSubmit.busy.value"
                    @click="saveMenusSubmit.submit()"
                  >
                    {{ t("rbac.role.saveMenus") }} ({{ checkedMenuIds.length }})
                  </NButton>
                </div>

                <NSpin :show="roleMenusReq.loading.value">
                  <div
                    class="max-h-52vh overflow-y-auto border border-[var(--ca-border-color)] rounded p-3"
                  >
                    <NTree
                      v-if="menuTreeOptions.length > 0"
                      v-model:checked-keys="checkedMenuIds"
                      v-model:expanded-keys="expandedMenuKeys"
                      block-line
                      checkable
                      :cascade="cascadeMenuCheck"
                      check-strategy="all"
                      :data="menuTreeOptions"
                      :pattern="menuSearchPattern"
                      :show-irrelevant-nodes="false"
                      :render-prefix="renderMenuPrefix"
                    />
                    <NEmpty v-else :description="L.noGrantableMenus" class="py-8" />
                  </div>
                </NSpin>
              </template>
            </NTabPane>

            <NTabPane
              name="members"
              :tab="`${t('rbac.role.roleMembers')} (${selectedRole.userCount})`"
            >
              <NAlert
                v-if="!canAssignUsers"
                type="info"
                :bordered="false"
              >
                {{ L.noMemberPerm }}
              </NAlert>
              <template v-else>
                <div class="flex items-center justify-between flex-wrap gap-2 mb-3">
                  <div class="flex items-center gap-2">
                    <NInput
                      v-model:value="memberKeyword"
                      :placeholder="L.searchMembers"
                      clearable
                      size="small"
                      class="w-220px"
                      @keyup.enter="
                        memberPagination.setPage(1);
                        selectedRole && membersReq.run(selectedRole.id);
                      "
                      @clear="
                        memberPagination.setPage(1);
                        selectedRole && membersReq.run(selectedRole.id);
                      "
                    />
                    <NButton
                      size="small"
                      @click="
                        memberPagination.setPage(1);
                        selectedRole && membersReq.run(selectedRole.id);
                      "
                    >
                      {{ t("common.search") }}
                    </NButton>
                  </div>

                  <NButton type="primary" size="small" @click="openAddMembersModal">
                    <template #icon>
                      <DynamicIcon name="i-tabler-plus" :size="14" />
                    </template>
                    {{ t("rbac.role.addMembers") }}
                  </NButton>
                </div>

                <DataTable
                  :columns="memberColumns"
                  :data="memberRows"
                  :loading="membersReq.loading.value"
                  :row-key="(row: UserItem) => row.userId"
                  :page-num="memberPagination.pageNum.value"
                  :page-size="memberPagination.pageSize.value"
                  :total-count="memberPagination.totalCount.value"
                  @page-change="
                    (p) => {
                      memberPagination.pageNum.value = p.pageNum;
                      memberPagination.pageSize.value = p.pageSize;
                      if (selectedRole) void membersReq.run(selectedRole.id);
                    }
                  "
                  @refresh="selectedRole && membersReq.run(selectedRole.id)"
                />
              </template>
            </NTabPane>
          </NTabs>
        </NCard>
      </template>
    </div>

    <!-- Create / Edit Role Modal -->
    <NModal
      v-model:show="roleModalVisible"
      preset="card"
      :title="
        roleModalMode === 'create'
          ? t('rbac.role.createRole')
          : `${t('rbac.role.editRole')} · ${roleForm.roleCode}`
      "
      style="width: 500px; max-width: calc(100vw - 32px)"
      :mask-closable="!saveRoleSubmit.busy.value"
    >
      <NForm
        ref="roleFormRef"
        :model="roleForm"
        :rules="roleFormRules"
        label-placement="top"
      >
        <NFormItem :label="L.parentHint" path="parentId">
          <NTreeSelect
            v-model:value="roleForm.parentId"
            :options="parentRoleSelectOptions"
            default-expand-all
          />
        </NFormItem>

        <NFormItem :label="t('rbac.role.roleCode')" path="roleCode">
          <NInput
            v-model:value="roleForm.roleCode"
            :disabled="roleModalMode === 'edit'"
            :placeholder="L.roleCodePlaceholder"
          />
        </NFormItem>

        <NFormItem :label="t('rbac.role.roleName')" path="roleName">
          <NInput v-model:value="roleForm.roleName" :placeholder="L.roleNamePlaceholder" />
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
            :placeholder="L.remarkPlaceholder"
          />
        </NFormItem>
      </NForm>

      <template #footer>
        <NSpace justify="end">
          <NButton
            size="small"
            :disabled="saveRoleSubmit.busy.value"
            @click="roleModalVisible = false"
          >
            {{ t("common.cancel") }}
          </NButton>
          <NButton
            type="primary"
            size="small"
            :loading="saveRoleSubmit.busy.value"
            @click="saveRoleSubmit.submit()"
          >
            {{ roleModalMode === "create" ? t("common.create") : L.saveChanges }}
          </NButton>
        </NSpace>
      </template>
    </NModal>

    <!-- Add Members Modal -->
    <NModal
      v-model:show="addMembersVisible"
      preset="card"
      :title="L.addMembersTo(selectedRole?.roleName ?? '')"
      style="width: 640px; max-width: calc(100vw - 32px)"
      :mask-closable="!addMembersSubmit.busy.value"
    >
      <div class="flex items-center gap-2 mb-3">
        <NInput
          v-model:value="candidateKeyword"
          :placeholder="L.searchCandidates"
          clearable
          size="small"
          @keyup.enter="
            candidatePagination.setPage(1);
            candidatesReq.run();
          "
          @clear="
            candidatePagination.setPage(1);
            candidatesReq.run();
          "
        />
        <NButton
          size="small"
          type="primary"
          secondary
          @click="
            candidatePagination.setPage(1);
            candidatesReq.run();
          "
        >
          {{ t("common.search") }}
        </NButton>
      </div>

      <DataTable
        v-model:checked-row-keys="selectedCandidateIds"
        :columns="candidateColumns"
        :data="candidateRows"
        :loading="candidatesReq.loading.value"
        :row-key="(row: UserItem) => row.userId"
        :page-num="candidatePagination.pageNum.value"
        :page-size="candidatePagination.pageSize.value"
        :total-count="candidatePagination.totalCount.value"
        @page-change="
          (p) => {
            candidatePagination.pageNum.value = p.pageNum;
            candidatePagination.pageSize.value = p.pageSize;
            void candidatesReq.run();
          }
        "
        @refresh="candidatesReq.run()"
      />

      <template #footer>
        <NSpace justify="end">
          <NButton
            size="small"
            :disabled="addMembersSubmit.busy.value"
            @click="addMembersVisible = false"
          >
            {{ t("common.cancel") }}
          </NButton>
          <NButton
            type="primary"
            size="small"
            :disabled="selectedCandidateIds.length === 0"
            :loading="addMembersSubmit.busy.value"
            @click="addMembersSubmit.submit()"
          >
            {{ L.addSelected(selectedCandidateIds.length) }}
          </NButton>
        </NSpace>
      </template>
    </NModal>
  </div>
</template>
