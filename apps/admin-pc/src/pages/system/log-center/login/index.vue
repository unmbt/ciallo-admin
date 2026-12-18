<script setup lang="ts">
import { formatDateTime, formatDuration } from '@web/common'
import type { DataTableInstance } from '@/components/data-table'
import type { DetailField } from '@/components/detail-drawer'
import { api } from '@/api/client'
import type { DataTableColumns, SelectOption } from 'naive-ui'
import type { LoginLogItem } from '@ciallo-admin/api-client'

const { t } = useI18n()

const loading = ref(false)
const rows = ref<LoginLogItem[]>([])
const pageNum = ref(1)
const pageSize = ref(20)
const totalCount = ref<string | number>('0')

interface LoginQuery {
  attemptedUsername: string
  status: string | null
  ipFilter: string
  traceId: string
  timeRange: [number, number] | null
}

function createFilters(): LoginQuery {
  return {
    attemptedUsername: '',
    status: null,
    ipFilter: '',
    traceId: '',
    timeRange: null,
  }
}

const query = reactive<LoginQuery>(createFilters())

const statusOptions = computed<SelectOption[]>(() => [
  { label: `${t('common.success')} (SUCCESS)`, value: 'SUCCESS' },
  { label: `${t('common.failure')} (FAILURE)`, value: 'FAILURE' },
])

const tableRef = ref<DataTableInstance>()

const displayedRows = computed<LoginLogItem[]>(() => {
  const ip = query.ipFilter.trim().toLowerCase()
  if (!ip)
    return rows.value
  return rows.value.filter(r => (r.clientIp || '').toLowerCase().includes(ip))
})

async function loadList(): Promise<void> {
  loading.value = true
  try {
    const res = await api.systemLog.loginPage({
      query: {
        pageNum: pageNum.value,
        pageSize: pageSize.value,
        attemptedUsername: query.attemptedUsername.trim() || undefined,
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

function handleSearch(next: LoginQuery): void {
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

function detailFields(item: LoginLogItem): DetailField[] {
  const ok = isSuccess(item.status)
  return [
    {
      label: t('opsPage.logCenter.logId'),
      value: item.id,
      mono: true,
    },
    {
      label: t('opsPage.logCenter.login.loginTime'),
      value: formatDateTime(item.loginAt),
    },
    {
      label: t('common.status'),
      value: formatStatusLabel(item.status),
      tone: ok ? 'success' : 'error',
    },
    {
      label: t('opsPage.logCenter.login.attemptedUser'),
      value: item.attemptedUsername || '-',
    },
    {
      label: t('log.operator'),
      value: item.operatorNickname || item.operatorName || item.operatorId || '-',
    },
    {
      label: t('opsPage.logCenter.login.loginMethod'),
      value: item.loginMethod,
    },
    {
      label: t('log.failureReason'),
      value: item.failureReason || '-',
    },
    {
      label: t('opsPage.logCenter.login.errorCode'),
      value: item.errorCode || '-',
    },
    {
      label: t('log.duration'),
      value: formatDuration(item.durationMs),
    },
    {
      label: t('log.clientIp'),
      value: item.clientIp || '-',
      mono: true,
    },
    {
      label: t('opsPage.logCenter.clientApp'),
      value: item.clientApp || item.applicationName,
    },
    {
      label: t('log.traceId'),
      value: item.traceId || '-',
      mono: true,
      multiline: true,
    },
    {
      label: t('log.userAgent'),
      value: item.userAgent || '-',
      multiline: true,
    },
  ]
}

function openDetail(row: LoginLogItem): void {
  void tableRef.value?.doOpenDetail({
    title: t('opsPage.logCenter.login.detailTitle'),
    width: 560,
    labelWidth: 140,
    loadFields: async () => {
      const item = await api.systemLog.loginGet({
        params: { id: row.id },
      })
      return detailFields(item)
    },
  })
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

const columns = computed<DataTableColumns<LoginLogItem>>(() => [
  {
    title: t('opsPage.logCenter.login.loginTime'),
    key: 'loginAt',
    width: 175,
    render: row => formatDateTime(row.loginAt),
  },
  {
    title: t('layout.username'),
    key: 'attemptedUsername',
    width: 150,
    render: row =>
      row.attemptedUsername || row.operatorName || row.operatorId || '-',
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
    title: t('opsPage.logCenter.login.loginMethod'),
    key: 'loginMethod',
    width: 110,
    render: row => h('span', { class: 'font-medium text-info' }, row.loginMethod),
  },
  {
    title: t('log.failureReason'),
    key: 'failureReason',
    minWidth: 160,
    ellipsis: { tooltip: true },
    render: row => row.failureReason || row.errorCode || '-',
  },
  {
    title: t('log.clientIp'),
    key: 'clientIp',
    width: 140,
    render: row => h('code', { class: 'text-xs' }, row.clientIp || '-'),
  },
  {
    title: t('log.duration'),
    key: 'durationMs',
    width: 95,
    render: row => formatDuration(row.durationMs),
  },
  {
    title: t('log.userAgent'),
    key: 'userAgent',
    minWidth: 200,
    ellipsis: { tooltip: true },
    render: row => row.userAgent || '-',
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
      :title="t('log.loginTitle')"
      :columns="columns"
      :data="displayedRows"
      :loading="loading"
      :row-key="(row: LoginLogItem) => row.id"
      :page-num="pageNum"
      :page-size="pageSize"
      :total-count="totalCount"
      :scroll-x="1280"
      :search-model="query"
      :create-search-model="createFilters"
      @search="handleSearch"
      @reset="handleReset"
      @page-change="handlePageChange"
      @refresh="loadList"
    >
      <template #search="{ searchModel }">
        <NFormItem :label="t('layout.username')">
          <NInput v-model:value="searchModel.attemptedUsername" :placeholder="t('layout.username')" clearable />
        </NFormItem>
        <NFormItem :label="t('common.status')">
          <NSelect v-model:value="searchModel.status" :options="statusOptions" :placeholder="t('common.status')" clearable />
        </NFormItem>
        <NFormItem :label="t('log.clientIp')">
          <NInput v-model:value="searchModel.ipFilter" :placeholder="t('log.clientIp')" clearable />
        </NFormItem>
        <NFormItem :label="t('log.traceId')">
          <NInput v-model:value="searchModel.traceId" :placeholder="t('log.traceId')" clearable />
        </NFormItem>
        <NFormItem :label="t('opsPage.logCenter.login.loginTime')">
          <NDatePicker v-model:value="searchModel.timeRange" type="datetimerange" clearable />
        </NFormItem>
      </template>
    </DataTable>
  </div>
</template>
