<script setup lang="ts">
import type { VNodeChild } from 'vue'
import type { DataTableColumns, SelectOption } from 'naive-ui'
import {

  readProblemDetails,

} from '@ciallo-admin/api-client'
import type { ProxyServiceItem } from '@ciallo-admin/api-client'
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

const { t } = useI18n()
const authStore = useAuthStore()
const pagination = usePagination({ initialPageSize: 20 })

const canUpdate = computed(() =>
  authStore.hasPerm('service-center:service:update'),
)
const canChangeStatus = computed(() =>
  authStore.hasPerm('service-center:service:changeStatus'),
)
const canDelete = computed(() =>
  authStore.hasPerm('service-center:service:delete'),
)

interface ServiceFilters {
  keyword: string
  serviceType: string | null
  status: number | null
}

function createFilters(): ServiceFilters {
  return { keyword: '', serviceType: null, status: null }
}

const filters = reactive<ServiceFilters>(createFilters())

const serviceTypeOptions: SelectOption[] = [
  { label: 'BUSINESS', value: 'BUSINESS' },
  { label: 'AUTH', value: 'AUTH' },
]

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

const rows = ref<ProxyServiceItem[]>([])
const statusTogglingId = ref<string | null>(null)

const listRequest = useLatestRequest(async () => {
  const res = await api.serviceCenter.servicePage({
    query: {
      pageNum: pagination.pageNum.value,
      pageSize: pagination.pageSize.value,
      keyword: filters.keyword.trim() || undefined,
      serviceType: filters.serviceType ?? undefined,
      status: filters.status ?? undefined,
    },
  })
  rows.value = pagination.applyPageResult(res)
})

function handleSearch(query: ServiceFilters): void {
  Object.assign(filters, query)
  pagination.setPage(1)
  void listRequest.run()
}

function handleReset(): void {
  Object.assign(filters, createFilters())
  pagination.setPage(1)
  void listRequest.run()
}

const tableRef = useTemplateRef<DataTableInstance<ServiceFilters>>('tableRef')

function openServiceModal(row?: ProxyServiceItem): void {
  void tableRef.value?.doOpen({
    title: row
      ? `${t('serviceCenter.editService')}: ${row.serviceCode} (rev ${row.revision})`
      : t('serviceCenter.createService'),
    width: 760,
    component: () => import('./components/ServiceModal.vue'),
    params: { id: row?.id },
    onClose: (payload) => {
      if (!payload)
        return
      showSuccessMessage(
        payload.mode === 'edit'
          ? t('scPage.services.updatedService', { name: payload.label })
          : t('scPage.services.createdService', { code: payload.label }),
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
  row: ProxyServiceItem,
  nextValue: boolean,
): Promise<void> {
  if (!canChangeStatus.value || statusTogglingId.value)
    return
  statusTogglingId.value = row.id
  try {
    const nextStatus = nextValue ? 1 : 0
    const updated = await api.serviceCenter.serviceChangeStatus({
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
        ? t('scPage.services.enabledService', { code: row.serviceCode })
        : t('scPage.services.disabledService', { code: row.serviceCode }),
    )
  }
  finally {
    statusTogglingId.value = null
  }
}

async function handleDeleteService(row: ProxyServiceItem): Promise<void> {
  if (!canDelete.value)
    return
  const res = await rawApi.invokeProxyRaw(
    `/api/v1/service-center/services/${encodeURIComponent(row.id)}`,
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
        : t('scPage.services.deleteFailed', { status: res.status }),
    )
    return
  }
  showSuccessMessage(t('scPage.services.deletedService', { code: row.serviceCode }))
  await listRequest.run()
}

const columns = computed<DataTableColumns<ProxyServiceItem>>(() => [
  {
    title: t('serviceCenter.serviceCode'),
    key: 'serviceCode',
    width: 155,
    ellipsis: { tooltip: true },
    render: row => h('span', { class: 'font-mono font-medium' }, row.serviceCode),
  },
  {
    title: t('serviceCenter.serviceName'),
    key: 'serviceName',
    width: 165,
    ellipsis: { tooltip: true },
  },
  {
    title: t('serviceCenter.serviceType'),
    key: 'serviceType',
    width: 108,
    render: row =>
      h(
        'span',
        {
          class: [
            'font-medium',
            row.serviceType === 'AUTH'
              ? 'text-warning'
              : 'text-info',
          ],
        },
        row.serviceType,
      ),
  },
  {
    title: t('serviceCenter.baseUrl'),
    key: 'baseUrl',
    minWidth: 210,
    ellipsis: { tooltip: true },
    render: row => h('span', { class: 'font-mono text-xs' }, row.baseUrl),
  },
  {
    title: t('scPage.services.transformMode'),
    key: 'transformMode',
    width: 126,
    render: row =>
      h('span', { class: 'font-medium text-text-3' }, row.transformMode),
  },
  {
    title: t('serviceCenter.secretSlots'),
    key: 'secretSlots',
    width: 170,
    render: (row) => {
      if (!row.secretSlots || row.secretSlots.length === 0) {
        return h('span', { class: 'text-xs text-text-3' }, t('common.none'))
      }
      return h(NSpace, { size: 4, wrap: true }, () =>
        row.secretSlots.map(slot =>
          h(
            'span',
            { class: 'text-xs font-medium font-mono text-success' },
            slot,
          ),
        ))
    },
  },
  {
    title: t('scPage.services.rev'),
    key: 'revision',
    width: 70,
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
    width: 162,
    render: row => formatDateTime(row.updatedAt),
  },
  {
    title: t('common.actions'),
    key: 'actions',
    width: 145,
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
              onClick: () => openServiceModal(row),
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
              onPositiveClick: () => void handleDeleteService(row),
            },
            {
              trigger: () =>
                h(
                  NButton,
                  { size: 'tiny', secondary: true, type: 'error' },
                  () => t('common.delete'),
                ),
              default: () => t('scPage.services.deleteConfirm', { code: row.serviceCode, rev: row.revision }),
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
      :title="t('serviceCenter.servicesTitle')"
      :columns="columns"
      :data="rows"
      :loading="listRequest.loading.value"
      :row-key="(row: ProxyServiceItem) => row.id"
      :page-num="pagination.pageNum.value"
      :page-size="pagination.pageSize.value"
      :total-count="pagination.totalCount.value"
      :scroll-x="1400"
      :search-model="filters"
      :create-search-model="createFilters"
      @search="handleSearch"
      @reset="handleReset"
      @page-change="handlePageChange"
      @refresh="listRequest.run()"
    >
      <template #search="{ searchModel }">
        <NFormItem :label="t('common.keyword')">
          <NInput v-model:value="searchModel.keyword" :placeholder="t('scPage.services.searchPlaceholder')" clearable />
        </NFormItem>
        <NFormItem :label="t('serviceCenter.serviceType')">
          <NSelect v-model:value="searchModel.serviceType" :options="serviceTypeOptions" :placeholder="t('serviceCenter.serviceType')" clearable />
        </NFormItem>
        <NFormItem :label="t('common.status')">
          <NSelect v-model:value="searchModel.status" :options="statusFilterOptions" :placeholder="t('common.status')" clearable />
        </NFormItem>
      </template>

      <template #toolbar>
        <NButton
          v-perm="'service-center:service:create'"
          type="primary"
          size="small"
          @click="openServiceModal()"
        >
          <template #icon>
            <DynamicIcon name="i-tabler-plus" :size="15" />
          </template>
          {{ t("serviceCenter.createService") }}
        </NButton>
      </template>
    </DataTable>
  </div>
</template>
