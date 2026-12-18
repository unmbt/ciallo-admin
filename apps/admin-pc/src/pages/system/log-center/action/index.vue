<script setup lang="ts">
import type { DataTableInstance } from '@/components/data-table'
import type { DataTableColumns, SelectOption } from 'naive-ui'
import type { ActionLogSummary } from '@ciallo-admin/api-client'
import { formatDateTime } from '@web/common'
import { api } from '@/api/client'

const { t } = useI18n()

const loading = ref(false)
const rows = ref<ActionLogSummary[]>([])
const pageNum = ref(1)
const pageSize = ref(20)
const totalCount = ref<string | number>('0')

interface ActionQuery {
  operatorId: string
  eventType: string | null
  actionCode: string
  pagePathFilter: string
  traceId: string
  timeRange: [number, number] | null
}

function createFilters(): ActionQuery {
  return {
    operatorId: '',
    eventType: null,
    actionCode: '',
    pagePathFilter: '',
    traceId: '',
    timeRange: null,
  }
}

const query = reactive<ActionQuery>(createFilters())

const eventTypeOptions: SelectOption[] = [
  { label: 'CLICK', value: 'CLICK' },
  { label: 'NAV', value: 'NAV' },
  { label: 'SUBMIT', value: 'SUBMIT' },
  { label: 'EXPORT', value: 'EXPORT' },
  { label: 'SEARCH', value: 'SEARCH' },
  { label: 'ERROR', value: 'ERROR' },
]

const tableRef = ref<DataTableInstance>()

const displayedRows = computed<ActionLogSummary[]>(() => {
  const path = query.pagePathFilter.trim().toLowerCase()
  if (!path)
    return rows.value
  return rows.value.filter(r =>
    (r.pagePath || '').toLowerCase().includes(path),
  )
})

async function loadList(): Promise<void> {
  loading.value = true
  try {
    const rawOp = query.operatorId.trim()
    const numericOpId = /^\d+$/.test(rawOp)
      ? rawOp
      : undefined
    const res = await api.systemLog.actionPage({
      query: {
        pageNum: pageNum.value,
        pageSize: pageSize.value,
        operatorId: numericOpId,
        eventType: query.eventType || undefined,
        actionCode: query.actionCode.trim() || undefined,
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

function handleSearch(next: ActionQuery): void {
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

function openDetail(row: ActionLogSummary): void {
  void tableRef.value?.doOpenDetail({
    title: t('opsPage.logCenter.action.detailTitle'),
    width: 640,
    component: () => import('./components/ActionLogDetail.vue'),
    params: { row },
  })
}

function resultToneClass(result: string): string {
  const up = result.toUpperCase()
  if (up === 'SUCCESS' || up === 'OK')
    return 'text-success'
  if (up === 'FAILURE' || up === 'FAIL' || up === 'ERROR')
    return 'text-error'
  return 'text-warning'
}

function formatResultLabel(result: string): string {
  const up = result.toUpperCase()
  if (up === 'SUCCESS' || up === 'OK')
    return t('common.success')
  if (up === 'FAILURE' || up === 'FAIL' || up === 'ERROR') {
    return t('common.failure')
  }
  return result
}

const columns = computed<DataTableColumns<ActionLogSummary>>(() => [
  {
    title: t('opsPage.logCenter.action.occurredAt'),
    key: 'occurredAt',
    width: 175,
    render: row => formatDateTime(row.occurredAt),
  },
  {
    title: t('log.operator'),
    key: 'operatorName',
    width: 140,
    render: row => row.operatorName || `ID:${row.operatorId}`,
  },
  {
    title: t('log.eventType'),
    key: 'eventType',
    width: 110,
    render: row => h('span', { class: 'font-medium text-info' }, row.eventType),
  },
  {
    title: t('opsPage.logCenter.action.action'),
    key: 'actionName',
    minWidth: 180,
    ellipsis: { tooltip: true },
    render: row =>
      h('div', { class: 'flex flex-col' }, [
        h('span', { class: 'font-medium' }, row.actionName),
        h('code', { class: 'text-xs opacity-70' }, row.actionCode),
      ]),
  },
  {
    title: t('log.pagePath'),
    key: 'pagePath',
    minWidth: 180,
    ellipsis: { tooltip: true },
    render: row => h('code', { class: 'text-xs' }, row.pagePath || '-'),
  },
  {
    title: t('opsPage.logCenter.action.result'),
    key: 'result',
    width: 105,
    render: row =>
      h('span', {
        class: [
          'font-medium',
          resultToneClass(row.result),
        ],
      }, formatResultLabel(row.result)),
  },
  {
    title: t('opsPage.logCenter.clientApp'),
    key: 'clientApp',
    width: 115,
    render: row => row.clientApp || '-',
  },
  {
    title: t('opsPage.logCenter.action.eventId'),
    key: 'eventId',
    width: 165,
    ellipsis: { tooltip: true },
    render: row => h('code', { class: 'text-xs' }, row.eventId),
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
      :title="t('log.actionTitle')"
      :columns="columns"
      :data="displayedRows"
      :loading="loading"
      :row-key="(row: ActionLogSummary) => row.id"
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
        <NFormItem :label="t('opsPage.logCenter.action.operatorIdPlaceholder')">
          <NInput v-model:value="searchModel.operatorId" :placeholder="t('opsPage.logCenter.action.operatorIdPlaceholder')" clearable />
        </NFormItem>
        <NFormItem :label="t('log.eventType')">
          <NSelect v-model:value="searchModel.eventType" :options="eventTypeOptions" :placeholder="t('log.eventType')" clearable filterable tag />
        </NFormItem>
        <NFormItem :label="t('log.actionCode')">
          <NInput v-model:value="searchModel.actionCode" :placeholder="t('log.actionCode')" clearable />
        </NFormItem>
        <NFormItem :label="t('log.pagePath')">
          <NInput v-model:value="searchModel.pagePathFilter" :placeholder="t('log.pagePath')" clearable />
        </NFormItem>
        <NFormItem :label="t('opsPage.logCenter.action.traceOrSessionPlaceholder')">
          <NInput v-model:value="searchModel.traceId" :placeholder="t('opsPage.logCenter.action.traceOrSessionPlaceholder')" clearable />
        </NFormItem>
        <NFormItem :label="t('opsPage.logCenter.action.occurredAt')">
          <NDatePicker v-model:value="searchModel.timeRange" type="datetimerange" clearable />
        </NFormItem>
      </template>
    </DataTable>
  </div>
</template>
