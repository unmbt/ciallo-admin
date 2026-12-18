<script setup lang="ts">
import type { VNodeChild } from 'vue'
import type { DataTableColumns, DataTableRowKey, SelectOption } from 'naive-ui'
import type {
  MenuTreeItem,
} from '@ciallo-admin/api-client'
import {
  getExpandableTreeKeys,
  useLatestRequest,
} from '@web/common'
import { api } from '@/api/client'
import { showSuccessMessage } from '@/api/ui-bridge'
import { resolveMenuLabel } from '@/locales'
import { useAuthStore } from '@/stores/auth'

import type { DataTableInstance } from '@/components/data-table/types'

const authStore = useAuthStore()
const { t } = useI18n()
const tableRef = ref<DataTableInstance | null>(null)

const canCreate = computed(() => authStore.hasPerm('system:menu:create'))
const canUpdate = computed(() => authStore.hasPerm('system:menu:update'))
const canDelete = computed(() => authStore.hasPerm('system:menu:delete'))

interface MenuFilters {
  keyword: string
  status: number | null
}

function createFilters(): MenuFilters {
  return { keyword: '', status: null }
}

const filters = reactive<MenuFilters>(createFilters())

const searchState = useSearchState<MenuFilters>({ searchModel: filters, createSearchModel: createFilters })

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

const menuTree = ref<MenuTreeItem[]>([])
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

function expandAll(): void {
  expandedRowKeys.value = getExpandableTreeKeys(menuTree.value)
}

function collapseAll(): void {
  expandedRowKeys.value = []
}

function handleSearch(): void {
  Object.assign(filters, searchState.commit())
  void treeReq.run()
}

function handleReset(): void {
  searchState.reset()
  Object.assign(filters, createFilters())
  void treeReq.run()
}

// --- Create / Edit Modal ---
function menuTypeLabel(menuType: string): string {
  if (menuType === 'DIR')
    return t('rbac.menu.typeDir')
  if (menuType === 'MENU')
    return t('rbac.menu.typeMenu')
  return t('rbac.menu.typeButton')
}

async function openMenuModal(
  mode: 'create' | 'edit',
  options: { row?: MenuTreeItem, parentId?: string, defaultType?: 'DIR' | 'MENU' | 'BUTTON' } = {},
): Promise<void> {
  await tableRef.value?.doOpen({
    title: mode === 'create'
      ? t('rbacPage.menu.createTitle')
      : `${t('rbacPage.menu.editTitlePrefix')} · ${options.row?.menuName ?? ''}`,
    width: 580,
    component: () => import('./components/MenuFormModal.vue'),
    params: {
      mode,
      row: options.row,
      parentId: options.parentId,
      defaultType: options.defaultType,
    },
    onClose: (result) => {
      if (!result)
        return
      showSuccessMessage(
        result.mode === 'create'
          ? t('rbacPage.menu.createdMsg', { name: result.menuName })
          : t('rbacPage.menu.updatedMsg', { name: result.menuName }),
      )
      void Promise.all([
        treeReq.run(),
        authStore.refreshNavMenus(),
      ])
    },
  })
}

async function openCreateModal(
  parentId = '0',
  defaultType: 'DIR' | 'MENU' | 'BUTTON' = 'MENU',
): Promise<void> {
  await openMenuModal('create', { parentId, defaultType })
}

async function openEditModal(row: MenuTreeItem): Promise<void> {
  await openMenuModal('edit', { row })
}

async function handleDelete(row: MenuTreeItem): Promise<void> {
  try {
    await api.systemMenu.delete({
      params: { id: row.id },
    })
    showSuccessMessage(t('rbacPage.menu.deletedMsg', { name: row.menuName }))
    await Promise.all([
      treeReq.run(),
      authStore.refreshNavMenus(),
    ])
  }
  catch {
    // Handled globally
  }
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
      const toneClass
        = row.menuType === 'DIR'
          ? 'text-info'
          : row.menuType === 'MENU'
            ? 'text-primary'
            : 'text-warning'
      return h(
        'span',
        { class: `font-medium ${toneClass}` },
        menuTypeLabel(row.menuType),
      )
    },
  },
  {
    title: t('rbacPage.menu.routeOrUrl'),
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
            'span',
            {
              class: row.visible === 1
                ? 'font-medium text-success'
                : 'font-medium text-text-3',
            },
            row.visible === 1
              ? t('rbacPage.menu.shown')
              : t('rbacPage.menu.hidden'),
          ),
  },
  {
    title: t('common.status'),
    key: 'status',
    width: 90,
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
              default: () => t('rbacPage.menu.deleteConfirm', { name: row.menuName }),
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
    <SearchPanel
      :search-model="searchState.searchModel.value"
      :loading="treeReq.loading.value"
      @search="handleSearch"
      @reset="handleReset"
    >
      <template #default="{ searchModel }">
        <NFormItem :label="t('common.keyword')">
          <NInput v-model:value="searchModel.keyword" :placeholder="t('rbacPage.menu.searchPlaceholder')" clearable />
        </NFormItem>
        <NFormItem :label="t('common.status')">
          <NSelect v-model:value="searchModel.status" :options="statusOptions" :placeholder="t('common.status')" clearable />
        </NFormItem>
      </template>
    </SearchPanel>

    <DataTable
      ref="tableRef"
      v-model:expanded-row-keys="expandedRowKeys"
      :title="t('rbacPage.menu.cardTitle')"
      :columns="columns"
      :data="menuTree"
      :loading="treeReq.loading.value"
      :row-key="(row: MenuTreeItem) => row.id"
      :show-pagination="false"
      :scroll-x="1280"
      :table-props="{ childrenKey: 'children' }"
      @refresh="treeReq.run()"
    >
      <template #toolbar>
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
      </template>
    </DataTable>
  </div>
</template>
