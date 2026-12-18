<script setup lang="ts">
import {
  formatDateTime,
  usePagination,
} from '@web/common'
import { api } from '@/api/client'
import { showSuccessMessage } from '@/api/ui-bridge'
import { useLatestRequest } from '@/hooks'
import { useAuthStore } from '@/stores/auth'

import type { DataTableInstance } from '@/components/data-table/types'
import type {
  RoleItem,
  UserItem,
} from '@ciallo-admin/api-client'
import type { DataTableColumns, SelectOption } from 'naive-ui'
import type { VNodeChild } from 'vue'

const authStore = useAuthStore()
const { t } = useI18n()
const pagination = usePagination({ initialPageSize: 20 })
const tableRef = ref<DataTableInstance<UserFilters> | null>(null)

interface UserFilters {
  keyword: string
  status: number | null
  roleId: string | null
}

function createFilters(): UserFilters {
  return { keyword: '', status: null, roleId: null }
}

const filters = reactive<UserFilters>(createFilters())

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

const rows = ref<UserItem[]>([])
const grantableRoles = ref<RoleItem[]>([])
const statusTogglingId = ref<string | null>(null)

const roleFilterOptions = computed<SelectOption[]>(() =>
  grantableRoles.value.map(r => ({
    label: `${r.roleName} (${r.roleCode})`,
    value: r.id,
  })),
)

const canCreate = computed(() => authStore.hasPerm('system:user:create'))
const canUpdate = computed(() => authStore.hasPerm('system:user:update'))
const canDelete = computed(() => authStore.hasPerm('system:user:delete'))
const canChangeStatus = computed(() =>
  authStore.hasPerm('system:user:changeStatus'),
)
const canResetPwd = computed(() => authStore.hasPerm('system:user:resetPwd'))
const canAssignRole = computed(() =>
  authStore.hasPerm('system:user:assignRole'),
)

const listRequest = useLatestRequest(async () => {
  if (filters.roleId) {
    const res = await api.systemAuthz.users({
      query: {
        pageNum: pagination.pageNum.value,
        pageSize: pagination.pageSize.value,
        keyword: filters.keyword.trim() || undefined,
        roleId: filters.roleId,
      },
    })
    const list = pagination.applyPageResult(res)
    rows.value
      = filters.status !== null
        ? list.filter(u => u.status === filters.status)
        : list
    return
  }

  const res = await api.systemUser.page({
    query: {
      pageNum: pagination.pageNum.value,
      pageSize: pagination.pageSize.value,
      keyword: filters.keyword.trim() || undefined,
      status: filters.status ?? undefined,
    },
  })
  rows.value = pagination.applyPageResult(res)
})

async function loadGrantableRoles(): Promise<void> {
  if (authStore.hasPerm('system:user:assignRole')) {
    const res = await api.safe.systemAuthz.roles({
      meta: { silent: true },
    })
    if (res.ok) {
      grantableRoles.value = res.data
      return
    }
  }
  if (authStore.hasPerm('system:role:query')) {
    const res = await api.safe.systemRole.list({
      meta: { silent: true },
    })
    if (res.ok) {
      grantableRoles.value = res.data
    }
  }
}

function handleSearch(query: UserFilters): void {
  Object.assign(filters, query)
  pagination.setPage(1)
  void listRequest.run()
}

function handleReset(): void {
  Object.assign(filters, createFilters())
  pagination.setPage(1)
  void listRequest.run()
}

function handlePageChange(payload: { pageNum: number, pageSize: number }): void {
  pagination.pageNum.value = payload.pageNum
  pagination.pageSize.value = payload.pageSize
  void listRequest.run()
}

// --- Create / Edit User Modal ---
async function openUserModal(mode: 'create' | 'edit', row?: UserItem): Promise<void> {
  await tableRef.value?.doOpen({
    title: mode === 'create'
      ? t('rbac.user.createUser')
      : `${t('rbac.user.editUser')} · ${row?.userName ?? ''}`,
    width: 500,
    component: () => import('./components/UserFormModal.vue'),
    params: {
      mode,
      userId: row?.userId,
      grantableRoles: grantableRoles.value,
    },
    onClose: (result) => {
      if (!result)
        return
      showSuccessMessage(
        result.mode === 'create'
          ? t('rbacPage.user.createdMsg', { name: result.userName })
          : t('common.updateSuccess'),
      )
      void listRequest.run()
    },
  })
}

function openCreateDrawer(): void {
  void openUserModal('create')
}

function openEditDrawer(row: UserItem): void {
  void openUserModal('edit', row)
}

// --- Status Toggle (SafeAuth automatic) ---
async function handleToggleStatus(row: UserItem, nextStatus: number): Promise<void> {
  if (statusTogglingId.value)
    return
  statusTogglingId.value = row.userId
  try {
    await api.systemUser.changeStatus({
      params: { id: row.userId },
      body: { status: nextStatus },
    })
    showSuccessMessage(
      nextStatus === 1
        ? t('rbacPage.user.statusEnabledMsg', { name: row.userName })
        : t('rbacPage.user.statusDisabledMsg', { name: row.userName }),
    )
    await listRequest.run()
  }
  catch {
    // Error toast & SafeAuth handled globally by api client
  }
  finally {
    statusTogglingId.value = null
  }
}

// --- Delete User (SafeAuth automatic) ---
async function handleDeleteUser(row: UserItem): Promise<void> {
  try {
    await api.systemUser.delete({
      params: { id: row.userId },
    })
    showSuccessMessage(t('rbacPage.user.deletedMsg', { name: row.userName }))
    await listRequest.run()
  }
  catch {
    // Error toast & SafeAuth handled globally by api client
  }
}

// --- Reset Password Modal (SafeAuth automatic) ---
async function openResetPwdModal(row: UserItem): Promise<void> {
  await tableRef.value?.doOpen({
    title: `${t('rbac.user.resetPassword')} · ${row.userName}`,
    width: 420,
    component: () => import('./components/ResetPasswordModal.vue'),
    params: { userId: row.userId, userName: row.userName },
    onClose: (result) => {
      if (!result)
        return
      showSuccessMessage(t('rbacPage.user.pwdResetMsg', { name: result.userName }))
    },
  })
}

// --- Assign Roles Modal ---
async function openAssignRoleModal(row: UserItem): Promise<void> {
  await tableRef.value?.doOpen({
    title: `${t('rbac.user.assignRoles')} · ${row.userName}`,
    width: 480,
    component: () => import('./components/AssignRolesModal.vue'),
    params: {
      userId: row.userId,
      userName: row.userName,
      grantableRoles: grantableRoles.value,
      ensureRoles: async () => {
        if (grantableRoles.value.length === 0)
          await loadGrantableRoles()
        return grantableRoles.value
      },
    },
    onClose: (result) => {
      if (!result)
        return
      showSuccessMessage(t('rbacPage.user.rolesUpdatedMsg', { name: result.userName }))
      void listRequest.run()
    },
  })
}

const columns = computed<DataTableColumns<UserItem>>(() => [
  {
    title: t('rbacPage.user.id'),
    key: 'userId',
    width: 120,
    ellipsis: { tooltip: true },
  },
  {
    title: t('rbac.user.userName'),
    key: 'userName',
    width: 160,
    render: row =>
      h('div', { class: 'flex items-center gap-1.5' }, [
        h('span', { class: 'font-medium' }, row.userName),
        row.userId === authStore.userInfo?.id
          ? h('span', { class: 'font-medium text-info' }, t('rbacPage.user.you'))
          : null,
      ]),
  },
  {
    title: t('rbac.user.nickName'),
    key: 'nickName',
    width: 160,
    ellipsis: { tooltip: true },
  },
  {
    title: t('common.status'),
    key: 'status',
    width: 110,
    render: (row) => {
      const isSelf = row.userId === authStore.userInfo?.id
      if (canChangeStatus.value && !isSelf) {
        return h(NSwitch, {
          value: row.status === 1,
          loading: statusTogglingId.value === row.userId,
          size: 'small',
          onUpdateValue: (val: boolean) => {
            void handleToggleStatus(row, val ? 1 : 0)
          },
        })
      }
      return h(
        'span',
        {
          class: row.status === 1
            ? 'font-medium text-success'
            : 'font-medium text-warning',
        },
        row.status === 1
          ? t('common.enabled')
          : t('common.disabled'),
      )
    },
  },
  {
    title: t('common.createdAt'),
    key: 'createdAt',
    width: 175,
    render: row => formatDateTime(row.createdAt),
  },
  {
    title: t('common.actions'),
    key: 'actions',
    width: 320,
    fixed: 'right',
    render: (row) => {
      const isSelf = row.userId === authStore.userInfo?.id
      const buttons: VNodeChild[] = []
      if (canUpdate.value) {
        buttons.push(
          h(
            NButton,
            {
              size: 'small',
              secondary: true,
              type: 'primary',
              onClick: () => void openEditDrawer(row),
            },
            () => t('common.edit'),
          ),
        )
      }
      if (canAssignRole.value) {
        buttons.push(
          h(
            NButton,
            {
              size: 'small',
              secondary: true,
              type: 'info',
              onClick: () => void openAssignRoleModal(row),
            },
            () => t('rbac.user.roles'),
          ),
        )
      }
      if (canResetPwd.value) {
        buttons.push(
          h(
            NButton,
            {
              size: 'small',
              secondary: true,
              type: 'warning',
              onClick: () => openResetPwdModal(row),
            },
            () => t('rbac.user.resetPassword'),
          ),
        )
      }
      if (canDelete.value && !isSelf) {
        buttons.push(
          h(
            NPopconfirm,
            {
              onPositiveClick: () => void handleDeleteUser(row),
            },
            {
              trigger: () =>
                h(
                  NButton,
                  { size: 'small', secondary: true, type: 'error' },
                  () => t('common.delete'),
                ),
              default: () => t('rbacPage.user.deleteConfirm', { name: row.userName }),
            },
          ),
        )
      }
      return h(NSpace, { size: 6 }, () => buttons)
    },
  },
])

onMounted(() => {
  void Promise.all([
    loadGrantableRoles(),
    listRequest.run(),
  ])
})
</script>

<template>
  <div class="flex flex-col gap-4">
    <DataTable
      ref="tableRef"
      :title="t('rbac.user.title')"
      :columns="columns"
      :data="rows"
      :loading="listRequest.loading.value"
      :row-key="(row: UserItem) => row.userId"
      :page-num="pagination.pageNum.value"
      :page-size="pagination.pageSize.value"
      :total-count="pagination.totalCount.value"
      :scroll-x="1040"
      :search-model="filters"
      :create-search-model="createFilters"
      @search="handleSearch"
      @reset="handleReset"
      @page-change="handlePageChange"
      @refresh="listRequest.run()"
    >
      <template #search="{ searchModel }">
        <NFormItem :label="t('common.keyword')">
          <NInput v-model:value="searchModel.keyword" :placeholder="t('rbacPage.user.searchPlaceholder')" clearable />
        </NFormItem>
        <NFormItem :label="t('common.status')">
          <NSelect v-model:value="searchModel.status" :options="statusFilterOptions" :placeholder="t('common.status')" clearable />
        </NFormItem>
        <NFormItem v-if="roleFilterOptions.length > 0" :label="t('rbacPage.user.role')">
          <NSelect v-model:value="searchModel.roleId" :options="roleFilterOptions" :placeholder="t('rbacPage.user.filterByRole')" clearable filterable />
        </NFormItem>
      </template>

      <template #toolbar>
        <NButton
          v-if="canCreate"
          type="primary"
          size="small"
          @click="openCreateDrawer"
        >
          <template #icon>
            <DynamicIcon name="i-tabler-plus" :size="15" />
          </template>
          {{ t("rbac.user.createUser") }}
        </NButton>
      </template>
    </DataTable>
  </div>
</template>
