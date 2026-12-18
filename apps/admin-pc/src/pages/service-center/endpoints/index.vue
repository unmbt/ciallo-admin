<script setup lang="ts">
import type { VNodeChild } from 'vue'
import type { DataTableColumns, SelectOption } from 'naive-ui'
import { readProblemDetails } from '@ciallo-admin/api-client'
import type { ProxyEndpointItem, ProxyServiceOption } from '@ciallo-admin/api-client'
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
import type { DataTableInstance } from '@/components/data-table'
import { useAuthStore } from '@/stores/auth'

const { t } = useI18n()
const authStore = useAuthStore()
const pagination = usePagination({ initialPageSize: 20 })

const canUpdate = computed(() =>
  authStore.hasPerm('service-center:interface:update'),
)
const canChangeStatus = computed(() =>
  authStore.hasPerm('service-center:interface:changeStatus'),
)
const canDelete = computed(() =>
  authStore.hasPerm('service-center:interface:delete'),
)
const canDebug = computed(() =>
  authStore.hasPerm('service-center:proxy:debug'),
)

interface EndpointFilters {
  serviceId: string | null
  keyword: string
  httpMethod: string | null
  status: number | null
}

function createFilters(): EndpointFilters {
  return {
    serviceId: null,
    keyword: '',
    httpMethod: null,
    status: null,
  }
}

const filters = reactive<EndpointFilters>(createFilters())

const httpMethodOptions: SelectOption[] = [
  { label: 'GET', value: 'GET' },
  { label: 'POST', value: 'POST' },
  { label: 'PUT', value: 'PUT' },
  { label: 'PATCH', value: 'PATCH' },
  { label: 'DELETE', value: 'DELETE' },
  { label: 'HEAD', value: 'HEAD' },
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

const tableRef = ref<DataTableInstance<EndpointFilters> | null>(null)
const rows = ref<ProxyEndpointItem[]>([])
const serviceOptions = ref<ProxyServiceOption[]>([])
const statusTogglingId = ref<string | null>(null)

const serviceMap = computed(() => {
  const map = new Map<string, ProxyServiceOption>()
  for (const svc of serviceOptions.value) {
    map.set(svc.id, svc)
  }
  return map
})

const serviceSelectOptions = computed<SelectOption[]>(() =>
  serviceOptions.value.map(svc => ({
    label: `${svc.serviceName} (${svc.serviceCode})`,
    value: svc.id,
  })),
)

const displayedRows = computed<ProxyEndpointItem[]>(() => {
  if (!filters.httpMethod)
    return rows.value
  return rows.value.filter(
    item => item.httpMethod.toUpperCase() === filters.httpMethod,
  )
})

async function loadReferenceOptions(): Promise<void> {
  const servicesRes = await api.safe.serviceCenter.serviceList({
    meta: { silent: true },
  })
  if (servicesRes.ok) {
    serviceOptions.value = servicesRes.data
  }
}

const listRequest = useLatestRequest(async () => {
  const res = await api.serviceCenter.endpointPage({
    query: {
      pageNum: pagination.pageNum.value,
      pageSize: pagination.pageSize.value,
      serviceId: filters.serviceId ?? undefined,
      keyword: filters.keyword.trim() || undefined,
      status: filters.status ?? undefined,
    },
  })
  rows.value = pagination.applyPageResult(res)
})

async function openCreateModal(): Promise<void> {
  await tableRef.value?.doOpen({
    title: t('serviceCenter.createEndpoint'),
    width: 780,
    component: () => import('./components/EndpointModal.vue'),
    params: { serviceId: filters.serviceId },
    onClose: (result) => {
      if (!result)
        return
      showSuccessMessage(t('scPage.endpoints.createdEndpoint', { code: result.label }))
      void listRequest.run()
    },
  })
}

async function openEditModal(row: ProxyEndpointItem): Promise<void> {
  await tableRef.value?.doOpen({
    title: `${t('serviceCenter.editEndpoint')} — ${row.interfaceCode}`,
    width: 780,
    component: () => import('./components/EndpointModal.vue'),
    params: { id: row.id },
    onClose: (result) => {
      if (!result)
        return
      showSuccessMessage(t('scPage.endpoints.updatedEndpoint', { name: result.label }))
      void listRequest.run()
    },
  })
}

async function openDebugDrawer(row: ProxyEndpointItem): Promise<void> {
  const svcCode = serviceMap.value.get(row.serviceId)?.serviceCode ?? row.serviceId
  await tableRef.value?.doOpenDetail({
    title: `${t('serviceCenter.debugDrawerTitle')} — ${svcCode} / ${row.interfaceCode}`,
    width: 860,
    component: () => import('./components/EndpointDebugDrawer.vue'),
    params: { id: row.id },
  })
}

function handleSearch(query: EndpointFilters): void {
  Object.assign(filters, query)
  pagination.setPage(1)
  void listRequest.run()
}

function handleReset(): void {
  Object.assign(filters, createFilters())
  pagination.setPage(1)
  void listRequest.run()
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
  row: ProxyEndpointItem,
  nextValue: boolean,
): Promise<void> {
  if (!canChangeStatus.value || statusTogglingId.value)
    return
  statusTogglingId.value = row.id
  try {
    const nextStatus = nextValue ? 1 : 0
    const updated = await api.serviceCenter.endpointChangeStatus({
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
        ? t('scPage.endpoints.enabledEndpoint', { code: row.interfaceCode })
        : t('scPage.endpoints.disabledEndpoint', { code: row.interfaceCode }),
    )
  }
  finally {
    statusTogglingId.value = null
  }
}

async function handleDeleteEndpoint(row: ProxyEndpointItem): Promise<void> {
  if (!canDelete.value)
    return
  const res = await rawApi.invokeProxyRaw(
    `/api/v1/service-center/endpoints/${encodeURIComponent(row.id)}`,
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
        : t('scPage.endpoints.deleteFailed', { status: res.status }),
    )
    return
  }
  showSuccessMessage(t('scPage.endpoints.deletedEndpoint', { code: row.interfaceCode }))
  await listRequest.run()
}

function renderMethodTag(method: string) {
  const upper = method.toUpperCase()
  const type
    = upper === 'GET'
      ? 'info'
      : upper === 'POST'
        ? 'success'
        : upper === 'PUT' || upper === 'PATCH'
          ? 'warning'
          : upper === 'DELETE'
            ? 'error'
            : 'default'
  return h(
    NTag,
    {
      size: 'small',
      bordered: false,
      type,
      class: 'font-mono font-semibold',
    },
    () => upper,
  )
}

const columns = computed<DataTableColumns<ProxyEndpointItem>>(() => [
  {
    title: t('serviceCenter.interfaceCode'),
    key: 'interfaceCode',
    width: 155,
    ellipsis: { tooltip: true },
    render: row =>
      h('span', { class: 'font-mono font-medium' }, row.interfaceCode),
  },
  {
    title: t('scPage.endpoints.interfaceName'),
    key: 'interfaceName',
    width: 165,
    ellipsis: { tooltip: true },
  },
  {
    title: t('scPage.endpoints.service'),
    key: 'serviceId',
    width: 155,
    ellipsis: { tooltip: true },
    render: (row) => {
      const svc = serviceMap.value.get(row.serviceId)
      return svc
        ? `${svc.serviceName} (${svc.serviceCode})`
        : `#${row.serviceId}`
    },
  },
  {
    title: t('log.method'),
    key: 'httpMethod',
    width: 88,
    render: row => renderMethodTag(row.httpMethod),
  },
  {
    title: t('serviceCenter.routePath'),
    key: 'routePath',
    width: 165,
    ellipsis: { tooltip: true },
    render: row => h('span', { class: 'font-mono text-xs' }, row.routePath),
  },
  {
    title: t('scPage.endpoints.upstreamPath'),
    key: 'upstreamPath',
    width: 165,
    ellipsis: { tooltip: true },
    render: row => h('span', { class: 'font-mono text-xs' }, row.upstreamPath),
  },
  {
    title: t('serviceCenter.responseMode'),
    key: 'responseMode',
    width: 105,
    render: row =>
      h(
        NTag,
        {
          size: 'small',
          bordered: false,
          type: row.responseMode === 'RAW'
            ? 'warning'
            : 'success',
        },
        () => row.responseMode,
      ),
  },
  {
    title: t('scPage.endpoints.invokePermission'),
    key: 'invokePermission',
    width: 180,
    ellipsis: { tooltip: true },
    render: row =>
      h('span', { class: 'font-mono text-xs' }, row.invokePermission),
  },
  {
    title: t('common.status'),
    key: 'status',
    width: 86,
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
    width: 160,
    render: row => formatDateTime(row.updatedAt),
  },
  {
    title: t('common.actions'),
    key: 'actions',
    width: 205,
    fixed: 'right',
    render: (row) => {
      const buttons: VNodeChild[] = []
      if (canDebug.value) {
        buttons.push(
          h(
            NButton,
            {
              size: 'small',
              text: true,
              type: 'primary',
              onClick: () => void openDebugDrawer(row),
            },
            () => t('scPage.endpoints.debugBtn'),
          ),
        )
      }
      if (canUpdate.value) {
        buttons.push(
          h(
            NButton,
            {
              size: 'small',
              text: true,
              onClick: () => void openEditModal(row),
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
              onPositiveClick: () => void handleDeleteEndpoint(row),
            },
            {
              trigger: () =>
                h(
                  NButton,
                  { size: 'small', text: true, type: 'error' },
                  () => t('common.delete'),
                ),
              default: () => t('scPage.endpoints.deleteConfirm', { code: row.interfaceCode, rev: row.revision }),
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
    loadReferenceOptions(),
    listRequest.run(),
  ])
})
</script>

<template>
  <div class="flex flex-col gap-4">
    <DataTable
      ref="tableRef"
      :title="t('serviceCenter.endpointsTitle')"
      :columns="columns"
      :data="displayedRows"
      :loading="listRequest.loading.value"
      :row-key="(row: ProxyEndpointItem) => row.id"
      :page-num="pagination.pageNum.value"
      :page-size="pagination.pageSize.value"
      :total-count="pagination.totalCount.value"
      :scroll-x="1640"
      :search-model="filters"
      :create-search-model="createFilters"
      @search="handleSearch"
      @reset="handleReset"
      @page-change="handlePageChange"
      @refresh="listRequest.run()"
    >
      <template #search="{ searchModel }">
        <NFormItem :label="t('scPage.endpoints.service')">
          <NSelect v-model:value="searchModel.serviceId" :options="serviceSelectOptions" :placeholder="t('scPage.endpoints.filterServicePlaceholder')" clearable filterable />
        </NFormItem>
        <NFormItem :label="t('common.keyword')">
          <NInput v-model:value="searchModel.keyword" :placeholder="t('scPage.endpoints.searchPlaceholder')" clearable />
        </NFormItem>
        <NFormItem :label="t('scPage.endpoints.methodPlaceholder')">
          <NSelect v-model:value="searchModel.httpMethod" :options="httpMethodOptions" :placeholder="t('scPage.endpoints.methodPlaceholder')" clearable />
        </NFormItem>
        <NFormItem :label="t('common.status')">
          <NSelect v-model:value="searchModel.status" :options="statusFilterOptions" :placeholder="t('common.status')" clearable />
        </NFormItem>
      </template>

      <template #toolbar>
        <NButton
          v-perm="'service-center:interface:create'"
          type="primary"
          size="small"
          @click="openCreateModal"
        >
          <template #icon>
            <DynamicIcon name="i-tabler-plus" :size="15" />
          </template>
          {{ t("serviceCenter.createEndpoint") }}
        </NButton>
      </template>
    </DataTable>
  </div>
</template>
