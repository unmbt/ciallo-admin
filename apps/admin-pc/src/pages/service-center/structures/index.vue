<script setup lang="ts">
import {

  readProblemDetails,

} from '@ciallo-admin/api-client'
import {
  formatDateTime,
  formatProblemMessage,
  useLatestRequest,
  usePagination,
} from '@web/common'
import { api, rawApi } from '@/api/client'
import {
  showErrorMessage,
  showSuccessMessage,
} from '@/api/ui-bridge'
import { useAuthStore } from '@/stores/auth'
import type { DataTableInstance } from '@/components/data-table'
import type { ProxyStructureItem } from '@ciallo-admin/api-client'
import type { DataTableColumns, SelectOption } from 'naive-ui'
import type { VNodeChild } from 'vue'

const { t } = useI18n()
const authStore = useAuthStore()
const pagination = usePagination({ initialPageSize: 20 })

const canUpdate = computed(() =>
  authStore.hasPerm('service-center:structure:update'),
)
const canChangeStatus = computed(() =>
  authStore.hasPerm('service-center:structure:changeStatus'),
)
const canDelete = computed(() =>
  authStore.hasPerm('service-center:structure:delete'),
)

interface StructureFilters {
  keyword: string
  status: number | null
}

function createFilters(): StructureFilters {
  return { keyword: '', status: null }
}

const filters = reactive<StructureFilters>(createFilters())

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

const rows = ref<ProxyStructureItem[]>([])
const statusTogglingId = ref<string | null>(null)

const displayedRows = computed<ProxyStructureItem[]>(() => {
  if (filters.status === null)
    return rows.value
  return rows.value.filter(item => item.status === filters.status)
})

const listRequest = useLatestRequest(async () => {
  const res = await api.serviceCenter.structurePage({
    query: {
      pageNum: pagination.pageNum.value,
      pageSize: pagination.pageSize.value,
      keyword: filters.keyword.trim() || undefined,
    },
  })
  rows.value = pagination.applyPageResult(res)
})

function handleSearch(query: StructureFilters): void {
  Object.assign(filters, query)
  pagination.setPage(1)
  void listRequest.run()
}

function handleReset(): void {
  Object.assign(filters, createFilters())
  pagination.setPage(1)
  void listRequest.run()
}

const tableRef = useTemplateRef<DataTableInstance<StructureFilters>>('tableRef')

function openStructureModal(row?: ProxyStructureItem): void {
  void tableRef.value?.doOpen({
    title: row
      ? `${t('serviceCenter.editStructure')}: ${row.title} (rev ${row.revision})`
      : t('serviceCenter.createStructure'),
    width: 740,
    component: () => import('./components/StructureModal.vue'),
    params: { id: row?.id },
    onClose: (payload) => {
      if (!payload)
        return
      showSuccessMessage(
        payload.mode === 'edit'
          ? t('scPage.structures.updatedStructure', { title: payload.title })
          : t('scPage.structures.createdStructure', { title: payload.title }),
      )
      void listRequest.run()
    },
  })
}

function handlePageChange(payload: {
  pageNum: number
  pageSize: number
}): void {
  if (payload.pageSize !== pagination.pageSize.value) {
    pagination.setPageSize(payload.pageSize)
  }
  pagination.setPage(payload.pageNum)
  void listRequest.run()
}

async function handleToggleStatus(
  row: ProxyStructureItem,
  nextValue: boolean,
): Promise<void> {
  if (!canChangeStatus.value || statusTogglingId.value)
    return
  statusTogglingId.value = row.id
  try {
    const nextStatus = nextValue ? 1 : 0
    const updated = await api.serviceCenter.structureChangeStatus({
      params: { id: row.id },
      body: {
        revision: row.revision,
        status: nextStatus,
      },
    })
    const idx = rows.value.findIndex(item => item.id === row.id)
    if (idx >= 0) {
      rows.value[idx] = {
        ...rows.value[idx],
        status: updated.status,
        revision: updated.revision,
        updatedAt: updated.updatedAt,
      }
    }
    showSuccessMessage(
      nextStatus === 1
        ? t('scPage.structures.enabledStructure', { title: row.title })
        : t('scPage.structures.disabledStructure', { title: row.title }),
    )
  }
  finally {
    statusTogglingId.value = null
  }
}

async function handleDeleteStructure(row: ProxyStructureItem): Promise<void> {
  if (!canDelete.value)
    return
  const res = await rawApi.invokeProxyRaw(
    `/api/v1/service-center/structures/${encodeURIComponent(row.id)}`,
    {
      method: 'DELETE',
      query: { revision: row.revision },
    },
  )
  if (!res.ok) {
    const problem = await readProblemDetails(res.response)
    showErrorMessage(
      problem
        ? formatProblemMessage(problem)
        : t('scPage.structures.deleteFailed', { status: res.status }),
    )
    return
  }
  showSuccessMessage(t('scPage.structures.deletedStructure', { title: row.title }))
  await listRequest.run()
}

const columns = computed<DataTableColumns<ProxyStructureItem>>(() => [
  {
    title: t('serviceCenter.structureName'),
    key: 'title',
    width: 210,
    ellipsis: { tooltip: true },
    render: row => h('span', { class: 'font-medium' }, row.title),
  },
  {
    title: t('scPage.structures.resultKind'),
    key: 'resultKind',
    width: 118,
    render: row =>
      h(
        'span',
        {
          class: [
            'font-medium',
            row.resultKind === 'PAGE'
              ? 'text-info'
              : row.resultKind === 'LIST'
                ? 'text-success'
                : 'text-text-3',
          ],
        },
        row.resultKind,
      ),
  },
  {
    title: t('scPage.structures.description'),
    key: 'description',
    minWidth: 240,
    ellipsis: { tooltip: true },
    render: row => row.description || '-',
  },
  {
    title: t('scPage.structures.rev'),
    key: 'revision',
    width: 74,
    render: row => h('span', { class: 'font-mono text-xs' }, `r${row.revision}`),
  },
  {
    title: t('common.status'),
    key: 'status',
    width: 90,
    render: row =>
      h(NSwitch, {
        value: row.status === 1,
        size: 'small',
        disabled: !canChangeStatus.value,
        loading: statusTogglingId.value === row.id,
        onUpdateValue: (val: boolean) => void handleToggleStatus(row, val),
      }),
  },
  {
    title: t('common.updatedAt'),
    key: 'updatedAt',
    width: 165,
    render: row => formatDateTime(row.updatedAt),
  },
  {
    title: t('common.actions'),
    key: 'actions',
    width: 150,
    fixed: 'right',
    render: (row) => {
      const buttons: VNodeChild[] = []
      if (canUpdate.value) {
        buttons.push(
          h(
            NButton,
            {
              size: 'tiny',
              secondary: true,
              onClick: () => openStructureModal(row),
            },
            () => t('common.edit'),
          ),
        )
      }
      if (canDelete.value) {
        buttons.push(
          h(
            NPopconfirm,
            {
              onPositiveClick: () => void handleDeleteStructure(row),
            },
            {
              trigger: () =>
                h(
                  NButton,
                  { size: 'tiny', secondary: true, type: 'error' },
                  () => t('common.delete'),
                ),
              default: () => t('scPage.structures.deleteConfirm', { title: row.title, rev: row.revision }),
            },
          ),
        )
      }
      return h(NSpace, { size: 6 }, () => buttons)
    },
  },
])

onMounted(() => {
  void listRequest.run()
})
</script>

<template>
  <div class="flex flex-col gap-4">
    <DataTable
      ref="tableRef"
      :title="t('serviceCenter.structuresTitle')"
      :columns="columns"
      :data="displayedRows"
      :loading="listRequest.loading.value"
      :row-key="(row: ProxyStructureItem) => row.id"
      :page-num="pagination.pageNum.value"
      :page-size="pagination.pageSize.value"
      :total-count="pagination.totalCount.value"
      :scroll-x="1060"
      :search-model="filters"
      :create-search-model="createFilters"
      @search="handleSearch"
      @reset="handleReset"
      @page-change="handlePageChange"
      @refresh="listRequest.run()"
    >
      <template #search="{ searchModel }">
        <NFormItem :label="t('common.keyword')">
          <NInput v-model:value="searchModel.keyword" :placeholder="t('scPage.structures.searchPlaceholder')" clearable />
        </NFormItem>
        <NFormItem :label="t('common.status')">
          <NSelect v-model:value="searchModel.status" :options="statusFilterOptions" :placeholder="t('common.status')" clearable />
        </NFormItem>
      </template>

      <template #toolbar>
        <NButton
          v-perm="'service-center:structure:create'"
          type="primary"
          size="small"
          @click="openStructureModal()"
        >
          <template #icon>
            <DynamicIcon name="i-tabler-plus" :size="15" />
          </template>
          {{ t("serviceCenter.createStructure") }}
        </NButton>
      </template>
    </DataTable>
  </div>
</template>
