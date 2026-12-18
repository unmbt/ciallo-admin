<script setup lang="ts">
import { extractProblemMessage } from '@ciallo-admin/api-client'
import { api, rawApi } from '@/api/client'
import { showErrorMessage, showSuccessMessage } from '@/api/ui-bridge'
import type { DataTableInstance } from '@/components/data-table'
import { useAuthStore } from '@/stores/auth'
import type { RegionItem, RegionLookupItem } from '@ciallo-admin/api-client'
import type { DataTableColumns, SelectOption } from 'naive-ui'
import type { RegionTreeRow } from './components/region-types'

const authStore = useAuthStore()
const { t } = useI18n()

const tableRef = ref<DataTableInstance | null>(null)

const canCreate = computed(() => authStore.hasPerm('system:region:create'))
const canUpdate = computed(() => authStore.hasPerm('system:region:update'))
const canDelete = computed(() => authStore.hasPerm('system:region:delete'))
const canToggleStatus = computed(() => authStore.hasPerm('system:region:changeStatus'))
const canMove = computed(() => authStore.hasPerm('system:region:move'))
const canImport = computed(() => authStore.hasPerm('system:region:import'))

const LEVEL_TONE_CLASS: Record<number, string> = {
  1: 'text-primary',
  2: 'text-info',
  3: 'text-success',
  4: 'text-warning',
  5: 'text-text-3',
}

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

const levelFilterOptions = computed<SelectOption[]>(() => [
  {
    label: t('dataPage.region.levels.l1'),
    value: 1,
  },
  {
    label: t('dataPage.region.levels.l2'),
    value: 2,
  },
  {
    label: t('dataPage.region.levels.l3'),
    value: 3,
  },
  {
    label: t('dataPage.region.levels.l4'),
    value: 4,
  },
  {
    label: t('dataPage.region.levels.l5'),
    value: 5,
  },
])

// ---------- Query & View State ----------
const loading = ref(false)
interface RegionFilters {
  keyword: string
  status: number | null
  level: number | null
  ancestorId: string | null
}

function createFilters(): RegionFilters {
  return {
    keyword: '',
    status: null,
    level: null,
    ancestorId: null,
  }
}

const query = reactive<RegionFilters>(createFilters())
const searchState = useSearchState<RegionFilters>({ searchModel: query, createSearchModel: createFilters })

const treeRows = ref<RegionTreeRow[]>([])
const pageRows = ref<RegionItem[]>([])
const pageNum = ref(1)
const pageSize = ref(20)
const totalCount = ref<string | number>('0')
const breadcrumbs = ref<RegionItem[]>([])

const isSearchMode = computed(
  () =>
    query.keyword.trim().length > 0
    || query.status !== null
    || query.level !== null
    || query.ancestorId !== null,
)

const displayedPageRows = computed<RegionItem[]>(() => {
  if (query.level === null)
    return pageRows.value
  return pageRows.value.filter(r => r.level === query.level)
})

function toTreeRow(item: RegionItem): RegionTreeRow {
  return {
    ...item,
    isLeaf: !item.hasChildren,
  }
}

async function loadTreeRoot(): Promise<void> {
  loading.value = true
  try {
    const roots = await api.systemRegion.children({
      query: { parentId: '0' },
    })
    treeRows.value = roots.map(toTreeRow)
  }
  catch {
    // error displayed by api client
  }
  finally {
    loading.value = false
  }
}

async function handleLazyLoadChildren(row: Record<string, unknown>): Promise<void> {
  const node = row as unknown as RegionTreeRow
  const children = await api.systemRegion.children({
    query: { parentId: node.id },
  })
  node.children = children.map(toTreeRow)
  node.isLeaf = children.length === 0
}

async function loadPage(): Promise<void> {
  loading.value = true
  try {
    const res = await api.systemRegion.page({
      query: {
        pageNum: pageNum.value,
        pageSize: pageSize.value,
        keyword: query.keyword.trim() || undefined,
        status: query.status ?? undefined,
        ancestorId: query.ancestorId ?? undefined,
      },
    })
    pageRows.value = res.records
    totalCount.value = res.totalCount
  }
  catch {
    // error displayed by api client
  }
  finally {
    loading.value = false
  }
}

async function refreshCurrentView(): Promise<void> {
  if (isSearchMode.value) {
    await loadPage()
  }
  else {
    await loadTreeRoot()
  }
}

async function loadAncestors(regionId: string | null): Promise<void> {
  if (!regionId || regionId === '0') {
    breadcrumbs.value = []
    return
  }
  const res = await api.safe.systemRegion.ancestors(
    {
      params: { id: regionId },
    },
    {
      meta: { silent: true },
    },
  )
  breadcrumbs.value = res.ok
    ? res.data
    : []
}

function handleSearch(): void {
  Object.assign(query, searchState.commit())
  pageNum.value = 1
  void loadAncestors(query.ancestorId)
  void refreshCurrentView()
}

function handleReset(): void {
  searchState.reset()
  Object.assign(query, createFilters())
  breadcrumbs.value = []
  pageNum.value = 1
  void loadTreeRoot()
}

function handleBreadcrumbClick(regionId: string | null): void {
  query.ancestorId = regionId
  pageNum.value = 1
  void loadAncestors(regionId)
  void refreshCurrentView()
}

function handlePageChange(payload: { pageNum: number, pageSize: number }): void {
  pageNum.value = payload.pageNum
  pageSize.value = payload.pageSize
  void loadPage()
}

// ---------- Imperative Modals & Import Drawer ----------
async function openCreateRegionModal(parent: RegionItem | null): Promise<void> {
  await tableRef.value?.doOpen({
    title: parent
      ? t('dataPage.region.newChildTitle', { name: parent.name })
      : t('dataPage.region.newRootTitle'),
    width: 520,
    component: () => import('./components/RegionFormModal.vue'),
    params: {
      editing: null,
      parent,
      canToggleStatus: canToggleStatus.value,
    },
    onClose: (result) => {
      if (!result)
        return
      showSuccessMessage(t('dataPage.region.createdMsg', { name: result.name }))
      void refreshCurrentView()
    },
  })
}

async function openEditRegionModal(row: RegionItem): Promise<void> {
  await tableRef.value?.doOpen({
    title: `${t('region.editRegion')} (v${row.version})`,
    width: 520,
    component: () => import('./components/RegionFormModal.vue'),
    params: {
      editing: row,
      parent: null,
      canToggleStatus: canToggleStatus.value,
    },
    onClose: (result) => {
      if (!result)
        return
      showSuccessMessage(t('dataPage.region.updatedMsg', { name: result.name }))
      void refreshCurrentView()
    },
  })
}

async function openMoveModal(row: RegionItem): Promise<void> {
  await tableRef.value?.doOpen({
    title: t('region.moveRegion'),
    width: 480,
    component: () => import('./components/RegionMoveModal.vue'),
    params: { target: row },
    onClose: (result) => {
      if (!result)
        return
      showSuccessMessage(t('dataPage.region.movedMsg', { name: result.name }))
      void refreshCurrentView()
    },
  })
}

async function openImportDrawer(): Promise<void> {
  await tableRef.value?.doOpenDetail({
    title: t('dataPage.region.importBtn'),
    width: 820,
    component: () => import('./components/RegionImportDrawer.vue'),
    params: {
      onPublished: () => void refreshCurrentView(),
    },
  })
}

async function handleToggleStatus(row: RegionItem, enabled: boolean): Promise<void> {
  try {
    await api.systemRegion.changeStatus({
      params: { id: row.id },
      body: {
        version: row.version,
        status: enabled ? 1 : 0,
      },
    })
    showSuccessMessage(
      t(enabled ? 'dataPage.region.enabledMsg' : 'dataPage.region.disabledMsg', { name: row.name }),
    )
    await refreshCurrentView()
  }
  catch {
    // error displayed by api client
  }
}

async function handleDeleteRegion(row: RegionItem): Promise<void> {
  const res = await rawApi.invokeProxyRaw(
    `/api/v1/system/regions/${encodeURIComponent(row.id)}`,
    {
      method: 'DELETE',
      query: { version: row.version },
    },
  )
  if (!res.ok) {
    const payload = await res.response.json().catch(() => null)
    showErrorMessage(extractProblemMessage(payload, t('dataPage.region.deleteFailed', { status: res.status })))
    return
  }
  showSuccessMessage(t('dataPage.region.deletedMsg', { name: row.name }))
  await refreshCurrentView()
}

// ---------- Table Columns ----------
const regionColumns = computed<DataTableColumns<RegionItem>>(() => [
  {
    title: t('region.name'),
    key: 'name',
    minWidth: 200,
    render: row =>
      h(
        'button',
        {
          type: 'button',
          class:
            'bg-transparent border-0 p-0 cursor-pointer text-left font-medium hover:underline',
          onClick: () => handleBreadcrumbClick(row.id),
        },
        row.name,
      ),
  },
  {
    title: t('region.code'),
    key: 'code',
    width: 135,
    render: row => h('span', { class: 'font-mono text-sm' }, row.code),
  },
  {
    title: t('region.level'),
    key: 'level',
    width: 120,
    render: (row) => {
      const label = row.level >= 1 && row.level <= 5
        ? t(`dataPage.region.levels.l${row.level}`)
        : `L${row.level}`
      const toneClass = LEVEL_TONE_CLASS[row.level] ?? 'text-text-3'
      return h('span', { class: `font-medium ${toneClass}` }, label)
    },
  },
  {
    title: t('common.status'),
    key: 'status',
    width: 95,
    render: row =>
      canToggleStatus.value
        ? h(NSwitch, {
            size: 'small',
            value: row.status === 1,
            onUpdateValue: (val: boolean) => void handleToggleStatus(row, val),
          })
        : h(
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
    title: t('dict.effective'),
    key: 'effective',
    width: 100,
    render: row =>
      h(
        'span',
        {
          class: row.effective ? 'font-medium text-success' : 'font-medium text-text-3',
        },
        row.effective
          ? t('dataPage.region.effectiveLabel')
          : t('dataPage.region.inactiveLabel'),
      ),
  },
  {
    title: t('common.sortOrder'),
    key: 'sortOrder',
    width: 70,
  },
  {
    title: t('common.remark'),
    key: 'remark',
    minWidth: 140,
    ellipsis: { tooltip: true },
    render: row => row.remark || '-',
  },
  {
    title: t('common.actions'),
    key: 'actions',
    width: 280,
    fixed: 'right',
    render: (row) => {
      const actions: Array<ReturnType<typeof h>> = []
      if (canCreate.value && row.level < 5) {
        actions.push(
          h(
            NButton,
            {
              size: 'small',
              quaternary: true,
              type: 'primary',
              onClick: () => void openCreateRegionModal(row),
            },
            {
              default: () => t('dataPage.region.addChild'),
            },
          ),
        )
      }
      if (canUpdate.value) {
        actions.push(
          h(
            NButton,
            {
              size: 'small',
              quaternary: true,
              type: 'info',
              onClick: () => void openEditRegionModal(row),
            },
            {
              default: () => t('common.edit'),
            },
          ),
        )
      }
      if (canMove.value && row.level > 1) {
        actions.push(
          h(
            NButton,
            {
              size: 'small',
              quaternary: true,
              onClick: () => void openMoveModal(row),
            },
            {
              default: () => t('region.moveRegion'),
            },
          ),
        )
      }
      if (canDelete.value) {
        actions.push(
          h(
            NPopconfirm,
            {
              onPositiveClick: () => void handleDeleteRegion(row),
            },
            {
              trigger: () =>
                h(
                  NButton,
                  { size: 'small', quaternary: true, type: 'error' },
                  {
                    default: () => t('common.delete'),
                  },
                ),
              default: () => t('dataPage.region.deleteConfirm', { name: row.name, ver: row.version }),
            },
          ),
        )
      }
      return h(NSpace, { size: 4 }, {
        default: () => actions,
      })
    },
  },
])

onMounted(() => {
  void loadTreeRoot()
})
</script>

<template>
  <div class="flex flex-col gap-4">
    <!-- Filter & Cascader Quick Jump -->
    <SearchPanel
      :search-model="searchState.searchModel.value"
      :loading="loading"
      @search="handleSearch"
      @reset="handleReset"
    >
      <template #default="{ searchModel }">
        <NFormItem :label="t('common.keyword')">
          <NInput v-model:value="searchModel.keyword" clearable :placeholder="t('dataPage.region.searchPlaceholder')" />
        </NFormItem>
        <NFormItem :label="t('region.level')">
          <NSelect
            v-model:value="searchModel.level"
            clearable
            :placeholder="t('region.level')"
            :options="levelFilterOptions"
          />
        </NFormItem>
        <NFormItem :label="t('common.status')">
          <NSelect
            v-model:value="searchModel.status"
            clearable
            :placeholder="t('common.status')"
            :options="statusOptions"
          />
        </NFormItem>
        <NFormItem :label="t('dataPage.region.ancestorPlaceholder')">
          <RegionCascader
            :value="searchModel.ancestorId"
            :placeholder="t('dataPage.region.ancestorPlaceholder')"
            @select="(item: RegionLookupItem | null) => (searchModel.ancestorId = item ? item.id : null)"
          />
        </NFormItem>
      </template>
    </SearchPanel>

    <!-- Ancestor Breadcrumb Bar -->
    <NCard
      v-if="breadcrumbs.length > 0"
      :bordered="false"
      class="shadow-sm"
      content-style="padding: 10px 16px;"
    >
      <div class="flex items-center justify-between gap-2">
        <NBreadcrumb>
          <NBreadcrumbItem @click="handleBreadcrumbClick(null)">
            {{ t('dataPage.region.allRegions') }}
          </NBreadcrumbItem>
          <NBreadcrumbItem
            v-for="crumb in breadcrumbs"
            :key="crumb.id"
            @click="handleBreadcrumbClick(crumb.id)"
          >
            {{ crumb.name }} ({{ crumb.code }})
          </NBreadcrumbItem>
        </NBreadcrumb>
        <NButton size="small" quaternary @click="handleBreadcrumbClick(null)">
          {{ t('dataPage.region.clearFilter') }}
        </NButton>
      </div>
    </NCard>

    <!-- Search / Paginated Mode -->
    <DataTable
      v-if="isSearchMode"
      ref="tableRef"
      :title="t('dataPage.region.filteredTitle')"
      :columns="regionColumns"
      :data="displayedPageRows"
      :loading="loading"
      :row-key="(row: RegionItem) => row.id"
      :page-num="pageNum"
      :page-size="pageSize"
      :total-count="totalCount"
      :scroll-x="1080"
      @page-change="handlePageChange"
      @refresh="refreshCurrentView"
    >
      <template #toolbar>
        <NButton
          v-if="canCreate"
          type="primary"
          size="small"
          @click="openCreateRegionModal(null)"
        >
          <template #icon>
            <DynamicIcon name="i-tabler-plus" :size="15" />
          </template>
          {{ t('dataPage.region.newProvince') }}
        </NButton>
        <NButton
          v-if="canImport"
          size="small"
          type="info"
          @click="openImportDrawer"
        >
          <template #icon>
            <DynamicIcon name="i-tabler-upload" :size="15" />
          </template>
          {{ t('dataPage.region.importBtn') }}
        </NButton>
      </template>
    </DataTable>

    <!-- Lazy Expandable Tree Mode -->
    <DataTable
      v-else
      ref="tableRef"
      :title="t('region.title')"
      :columns="regionColumns"
      :data="treeRows"
      :loading="loading"
      :row-key="(row: RegionItem) => row.id"
      :show-pagination="false"
      :scroll-x="1080"
      :table-props="{ onLoad: handleLazyLoadChildren }"
      @refresh="loadTreeRoot"
    >
      <template #toolbar>
        <span class="text-sm font-medium text-text-3">
          {{ t('dataPage.region.lazyTreeTag') }}
        </span>
        <NButton
          v-if="canCreate"
          type="primary"
          size="small"
          @click="openCreateRegionModal(null)"
        >
          <template #icon>
            <DynamicIcon name="i-tabler-plus" :size="15" />
          </template>
          {{ t('dataPage.region.newProvince') }}
        </NButton>
        <NButton
          v-if="canImport"
          size="small"
          type="info"
          @click="openImportDrawer"
        >
          <template #icon>
            <DynamicIcon name="i-tabler-upload" :size="15" />
          </template>
          {{ t('dataPage.region.importBtn') }}
        </NButton>
      </template>
    </DataTable>
  </div>
</template>
