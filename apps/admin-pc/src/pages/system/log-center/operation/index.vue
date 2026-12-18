<script setup lang="ts">
import type { DataTableInstance } from '@/components/data-table'
import type { DataTableColumns, SelectOption } from 'naive-ui'
import type { OpLogSummary } from '@ciallo-admin/api-client'
import { formatDateTime, formatDuration } from '@web/common'
import { api } from '@/api/client'

const { t } = useI18n()

const loading = ref(false)
const rows = ref<OpLogSummary[]>([])
const pageNum = ref(1)
const pageSize = ref(20)
const totalCount = ref<string | number>('0')

interface OpLogFilters {
  moduleName: string
  operatorName: string
  opType: string | null
  methodFilter: string | null
  status: string | null
  traceId: string
  timeRange: [number, number] | null
}

function createFilters(): OpLogFilters {
  return {
    moduleName: '',
    operatorName: '',
    opType: null,
    methodFilter: null,
    status: null,
    traceId: '',
    timeRange: null,
  }
}

const query = reactive<OpLogFilters>(createFilters())
const statusOptions = computed<SelectOption[]>(() => [
  { label: `${t('common.success')} (SUCCESS)`, value: 'SUCCESS' },
  { label: `${t('common.failure')} (FAILURE)`, value: 'FAILURE' },
])

const methodOptions: SelectOption[] = [
  { label: 'POST', value: 'POST' },
  { label: 'PUT', value: 'PUT' },
  { label: 'PATCH', value: 'PATCH' },
  { label: 'DELETE', value: 'DELETE' },
]

const opTypeOptions = computed<SelectOption[]>(() => [
  {
    label: t('opsPage.logCenter.operation.opCreate'),
    value: 'CREATE',
  },
  {
    label: t('opsPage.logCenter.operation.opUpdate'),
    value: 'UPDATE',
  },
  {
    label: t('opsPage.logCenter.operation.opDelete'),
    value: 'DELETE',
  },
  {
    label: t('opsPage.logCenter.operation.opOther'),
    value: 'OTHER',
  },
])

const tableRef = ref<DataTableInstance>()

const displayedRows = computed<OpLogSummary[]>(() => {
  const m = query.methodFilter
  if (!m)
    return rows.value
  return rows.value.filter(
    r => (r.requestMethod || '').toUpperCase() === m.toUpperCase(),
  )
})

async function loadList(): Promise<void> {
  loading.value = true
  try {
    const res = await api.systemLog.opPage({
      query: {
        pageNum: pageNum.value,
        pageSize: pageSize.value,
        moduleName: query.moduleName.trim() || undefined,
        operatorName: query.operatorName.trim() || undefined,
        opType: query.opType || undefined,
        status: query.status || undefined,
        traceId: query.traceId.trim() || undefined,
        startAt: query.timeRange
          ? String(query.timeRange[0])
          : undefined,
        endAt: query.timeRange
          ? String(query.timeRange[1])
          : undefined,
      },
    })
    rows.value = res.records
    totalCount.value = res.totalCount
  }
  finally {
    loading.value = false
  }
}

function handleSearch(next: OpLogFilters): void {
  Object.assign(query, next)
  pageNum.value = 1
  void loadList()
}

function handleReset(): void {
  Object.assign(query, createFilters())
  pageNum.value = 1
  void loadList()
}
function handlePageChange(payload: {
  pageNum: number
  pageSize: number
}): void {
  pageNum.value = payload.pageNum
  pageSize.value = payload.pageSize
  void loadList()
}

function openDetail(row: OpLogSummary): void {
  void tableRef.value?.doOpenDetail({
    title: t('opsPage.logCenter.operation.detailTitle'),
    width: 680,
    component: () => import('./components/OpLogDetail.vue'),
    params: { row },
  })
}

function methodToneClass(meth?: string): string {
  switch ((meth || '').toUpperCase()) {
    case 'POST':
      return 'text-success'
    case 'PUT':
    case 'PATCH':
      return 'text-warning'
    case 'DELETE':
      return 'text-error'
    case 'GET':
      return 'text-info'
    default:
      return 'text-text-3'
  }
}

function isSuccess(status: string): boolean {
  return status.toUpperCase() === 'SUCCESS'
}

function formatStatusLabel(status: string): string {
  const up = status.toUpperCase()
  if (up === 'SUCCESS')
    return t('common.success')
  if (up === 'FAILURE' || up === 'FAILED')
    return t('common.failure')
  return status
}

function durationToneClass(ms: string): string {
  const n = Number(ms)
  if (!Number.isFinite(n) || n < 300)
    return 'text-success'
  if (n < 1500)
    return 'text-warning'
  return 'text-error'
}

const columns = computed<DataTableColumns<OpLogSummary>>(() => [
  {
    title: t('opsPage.logCenter.operation.time'),
    key: 'operateAt',
    width: 175,
    render: row => formatDateTime(row.operateAt),
  },
  {
    title: t('log.module'),
    key: 'moduleName',
    width: 120,
    render: row => h('span', { class: 'font-medium text-info' }, row.moduleName),
  },
  {
    title: t('log.method'),
    key: 'requestMethod',
    width: 90,
    render: row =>
      h('span', {
        class: [
          'font-medium',
          methodToneClass(row.requestMethod),
        ],
      }, row.requestMethod || row.opType),
  },
  {
    title: t('log.path'),
    key: 'requestPath',
    minWidth: 220,
    ellipsis: { tooltip: true },
    render: row =>
      h('code', { class: 'text-xs' }, row.requestPath || row.title),
  },
  {
    title: t('log.operator'),
    key: 'operatorName',
    width: 130,
    render: row =>
      row.operatorNickname || row.operatorName || row.operatorId || '-',
  },
  {
    title: t('common.status'),
    key: 'status',
    width: 105,
    render: row =>
      h(
        'span',
        {
          class: [
            'font-medium',
            isSuccess(row.status)
              ? 'text-success'
              : 'text-error',
          ],
        },
        formatStatusLabel(row.status),
      ),
  },
  {
    title: t('log.duration'),
    key: 'durationMs',
    width: 100,
    render: row =>
      h('span', {
        class: [
          'font-medium',
          durationToneClass(row.durationMs),
        ],
      }, formatDuration(row.durationMs)),
  },
  {
    title: t('log.traceId'),
    key: 'traceId',
    width: 170,
    ellipsis: { tooltip: true },
    render: row => h('code', { class: 'text-xs' }, row.traceId || '-'),
  },
  {
    title: t('common.actions'),
    key: 'actions',
    width: 95,
    fixed: 'right',
    render: row =>
      h(
        NButton,
        {
          size: 'small',
          type: 'primary',
          onClick: () => void openDetail(row),
        },
        {
          default: () => t('common.detail'),
        },
      ),
  },
])

onMounted(() => {
  void loadList()
})
</script>

<template>
  <div class="flex flex-col gap-4">
    <DataTable
      ref="tableRef"
      :title="t('log.opTitle')"
      :columns="columns"
      :data="displayedRows"
      :loading="loading"
      :row-key="(row: OpLogSummary) => row.id"
      :page-num="pageNum"
      :page-size="pageSize"
      :total-count="totalCount"
      :scroll-x="1320"
      :search-model="query"
      :create-search-model="createFilters"
      @search="handleSearch"
      @reset="handleReset"
      @page-change="handlePageChange"
      @refresh="loadList"
    >
      <template #search="{ searchModel }">
        <NFormItem :label="t('opsPage.logCenter.operation.moduleLabel')">
          <NInput v-model:value="searchModel.moduleName" :placeholder="t('opsPage.logCenter.operation.modulePlaceholder')" clearable />
        </NFormItem>
        <NFormItem :label="t('log.operator')">
          <NInput v-model:value="searchModel.operatorName" :placeholder="t('log.operator')" clearable />
        </NFormItem>
        <NFormItem :label="t('log.method')">
          <NSelect v-model:value="searchModel.methodFilter" :options="methodOptions" :placeholder="t('log.method')" clearable />
        </NFormItem>
        <NFormItem :label="t('opsPage.logCenter.operation.opType')">
          <NSelect v-model:value="searchModel.opType" :options="opTypeOptions" :placeholder="t('opsPage.logCenter.operation.opType')" clearable />
        </NFormItem>
        <NFormItem :label="t('common.status')">
          <NSelect v-model:value="searchModel.status" :options="statusOptions" :placeholder="t('common.status')" clearable />
        </NFormItem>
        <NFormItem :label="t('log.traceId')">
          <NInput v-model:value="searchModel.traceId" :placeholder="t('log.traceId')" clearable />
        </NFormItem>
        <NFormItem :label="t('opsPage.logCenter.operation.time')">
          <NDatePicker v-model:value="searchModel.timeRange" type="datetimerange" clearable />
        </NFormItem>
      </template>
    </DataTable>
  </div>
</template>
