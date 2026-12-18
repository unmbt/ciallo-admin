<script setup lang="ts">
import {
  findTreeNode,
  flattenTree,
  formatDateTime,
  getExpandableTreeKeys,
  usePagination,
} from '@web/common'
import { api } from '@/api/client'
import { showSuccessMessage } from '@/api/ui-bridge'
import { useLatestRequest, useModal, useSubmit } from '@/hooks'
import { resolveMenuLabel } from '@/locales'
import { useAuthStore } from '@/stores/auth'
import type {
  MenuTreeItem,
  RoleTreeItem,
  UserItem,
} from '@ciallo-admin/api-client'
import type { DataTableColumns, SelectOption, TreeOption } from 'naive-ui'

const authStore = useAuthStore()
const modal = useModal()
const { t } = useI18n()

const canCreate = computed(() => authStore.hasPerm('system:role:create'))
const canUpdate = computed(() => authStore.hasPerm('system:role:update'))
const canDelete = computed(() => authStore.hasPerm('system:role:delete'))
const canAssignMenus = computed(() =>
  authStore.hasPerm('system:role:assignMenus'),
)
const canAssignUsers = computed(() =>
  authStore.hasPerm('system:role:assignUsers'),
)

const dataScopeLabels = computed<Record<number, string>>(() => ({
  1: t('rbacPage.role.scopeAll'),
  2: t('rbacPage.role.scopeDeptSub'),
  3: t('rbacPage.role.scopeDept'),
  4: t('rbacPage.role.scopeSelf'),
  5: t('rbacPage.role.scopeCustom'),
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
        'span',
        {
          class: role.status === 1
            ? 'font-medium text-info'
            : 'font-medium text-warning',
        },
        t('rbacPage.role.usersCount', { count: role.userCount }),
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
async function openRoleModal(
  mode: 'create' | 'edit',
  options: { role?: RoleTreeItem, parentId?: string } = {},
): Promise<void> {
  await modal.open({
    title: mode === 'create'
      ? t('rbac.role.createRole')
      : `${t('rbac.role.editRole')} · ${options.role?.roleCode ?? ''}`,
    width: 500,
    component: () => import('./components/RoleFormModal.vue'),
    params: {
      mode,
      role: options.role,
      parentId: options.parentId,
      roleTree: roleTree.value,
    },
    onClose: (result) => {
      if (!result)
        return
      if (result.mode === 'create') {
        showSuccessMessage(t('rbacPage.role.createdMsg', { name: result.roleName }))
        selectedRoleId.value = result.id
      }
      else {
        showSuccessMessage(t('common.updateSuccess'))
      }
      void roleTreeReq.run()
    },
  })
}

function openCreateRoleModal(parentId = '0'): void {
  void openRoleModal('create', { parentId })
}

function openEditRoleModal(role: RoleTreeItem): void {
  void openRoleModal('edit', { role })
}

async function handleDeleteRole(role: RoleTreeItem): Promise<void> {
  try {
    await api.systemRole.delete({
      params: { id: role.id },
    })
    showSuccessMessage(t('rbacPage.role.deletedMsg', { name: role.roleName }))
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
  const toneClass
    = menu.menuType === 'DIR'
      ? 'text-info'
      : menu.menuType === 'MENU'
        ? 'text-primary'
        : 'text-warning'
  return h(
    'span',
    { class: `font-medium ${toneClass}` },
    menuTypeLabel(menu.menuType),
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
  showSuccessMessage(t('rbacPage.role.menusSavedMsg', { name: selectedRole.value.roleName }))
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
    showSuccessMessage(t('rbacPage.role.memberRemovedMsg', { name: user.userName }))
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
        'span',
        {
          class: row.status === 1
            ? 'font-medium text-success'
            : 'font-medium text-warning',
        },
        row.status === 1
          ? t('common.enabled')
          : t('common.disabled'),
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
              default: () => t('rbacPage.role.removeMemberConfirm', { name: row.userName }),
            },
          )
        : null,
  },
])

// --- Add Members Modal ---
async function openAddMembersModal(): Promise<void> {
  const role = selectedRole.value
  if (!role)
    return
  await modal.open({
    title: t('rbacPage.role.addMembersTo', { name: role.roleName }),
    width: 640,
    component: () => import('./components/AddMembersModal.vue'),
    params: { roleId: role.id, roleName: role.roleName },
    onClose: (result) => {
      if (!result)
        return
      showSuccessMessage(t('rbacPage.role.membersAddedMsg', { count: result.count, role: role.roleName }))
      void Promise.all([
        membersReq.run(role.id),
        roleTreeReq.run(),
      ])
    },
  })
}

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
          :placeholder="t('rbacPage.role.filterRoles')"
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
          <NEmpty v-else :description="t('rbacPage.role.noRoles')" class="py-12" />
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
                <span class="font-medium text-text-3">{{ selectedRole.roleCode }}</span>
                <span
                  class="font-medium"
                  :class="selectedRole.status === 1 ? 'text-success' : 'text-warning'"
                >
                  {{ selectedRole.status === 1 ? t("common.enabled") : t("common.disabled") }}
                </span>
                <span class="font-medium text-info">
                  {{
                    dataScopeLabels[selectedRole.dataScope]
                      ?? t('rbacPage.role.scopeFallback', { scope: selectedRole.dataScope })
                  }}
                </span>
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
                {{ t('rbacPage.role.deleteRoleConfirm', { name: selectedRole.roleName }) }}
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
                {{ t('rbacPage.role.noMenuPerm') }}
              </NAlert>
              <template v-else>
                <div class="flex items-center justify-between flex-wrap gap-2 mb-3">
                  <div class="flex items-center flex-wrap gap-2">
                    <NInput
                      v-model:value="menuSearchPattern"
                      :placeholder="t('rbacPage.role.filterMenuTree')"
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
                    <NEmpty v-else :description="t('rbacPage.role.noGrantableMenus')" class="py-8" />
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
                {{ t('rbacPage.role.noMemberPerm') }}
              </NAlert>
              <template v-else>
                <div class="flex items-center justify-between flex-wrap gap-2 mb-3">
                  <div class="flex items-center gap-2">
                    <NInput
                      v-model:value="memberKeyword"
                      :placeholder="t('rbacPage.role.searchMembers')"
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
  </div>
</template>
