<script setup lang="ts">
import { formatDateTime, formatDuration, usePagination } from '@web/common'
import type { DataTableInstance } from '@/components/data-table'
import { api } from '@/api/client'
import { useLatestRequest } from '@/hooks'
import type { DataTableColumns, SelectOption } from 'naive-ui'
import type { SysJobItem, SysJobLogItem } from '@ciallo-admin/api-client'

/** 执行日志抽屉入参 / Execution log drawer params */
export interface JobLogsParams {
  /** 目标任务；为空表示全部日志 / Target job; omitted for all logs */
  job?: SysJobItem
}

const props = defineProps<{ params?: JobLogsParams }>()

defineEmits<{ close: [payload?: undefined] }>()

const { t } = useI18n()

const targetJob = props.params?.job ?? null
const tableRef = ref<DataTableInstance>()
const logPagination = usePagination({ initialPageSize: 15 })
const logRows = ref<SysJobLogItem[]>([])

interface JobLogFilters {
  status: string | null
  traceId: string
}

function createLogFilters(): JobLogFilters {
  return { status: null, traceId: '' }
}

const logFilters = reactive<JobLogFilters>(createLogFilters())

const logStatusOptions = computed<SelectOption[]>(() => [
  {
    label: t('opsPage.job.logSuccess'),
    value: 'SUCCESS',
  },
  {
    label: t('opsPage.job.logFailed'),
    value: 'FAILED',
  },
  {
    label: t('opsPage.job.logRunning'),
    value: 'RUNNING',
  },
])

const logListRequest = useLatestRequest(async () => {
  const res = await api.systemJob.logPage({
    query: {
      pageNum: logPagination.pageNum.value,
      pageSize: logPagination.pageSize.value,
      jobId: targetJob?.id,
      jobCode: targetJob?.jobCode,
      status: logFilters.status ?? undefined,
      traceId: logFilters.traceId.trim() || undefined,
    },
  })
  logRows.value = logPagination.applyPageResult(res)
})

function handleLogSearch(query: JobLogFilters): void {
  Object.assign(logFilters, query)
  logPagination.setPage(1)
  void logListRequest.run()
}

function handleLogReset(): void {
  Object.assign(logFilters, createLogFilters())
  logPagination.setPage(1)
  void logListRequest.run()
}

function handleLogPageChange(payload: {
  pageNum: number
  pageSize: number
}): void {
  if (payload.pageSize !== logPagination.pageSize.value) {
    logPagination.setPageSize(payload.pageSize)
  }
  logPagination.setPage(payload.pageNum)
  void logListRequest.run()
}

function openLogDetail(row: SysJobLogItem): void {
  void tableRef.value?.doOpen({
    title: t('opsPage.job.logDetailTitle'),
    width: 680,
    component: () => import('./JobLogDetailModal.vue'),
    params: { log: row },
  })
}

function formatLogStatusLabel(status: string): string {
  const upper = status.toUpperCase()
  if (upper === 'SUCCESS')
    return t('common.success')
  if (upper === 'FAILED' || upper === 'FAILURE')
    return t('common.failure')
  if (upper === 'RUNNING')
    return t('opsPage.job.running')
  return upper
}

function renderLogStatus(status: string) {
  const upper = status.toUpperCase()
  const tone
    = upper === 'SUCCESS'
      ? 'text-success'
      : upper === 'FAILED'
        ? 'text-error'
        : upper === 'RUNNING'
          ? 'text-info'
          : 'text-text-3'
  return h('span', {
    class: ['font-medium', tone],
  }, formatLogStatusLabel(status))
}

const logColumns = computed<DataTableColumns<SysJobLogItem>>(() => [
  {
    title: t('job.startedAt'),
    key: 'startedAt',
    width: 165,
    render: row => formatDateTime(row.startedAt),
  },
  ...(targetJob
    ? []
    : [
        {
          title: t('job.jobCode'),
          key: 'jobCode',
          width: 150,
          ellipsis: { tooltip: true },
        },
      ]),
  {
    title: t('job.triggerType'),
    key: 'triggerType',
    width: 96,
    render: row =>
      h(
        'span',
        {
          class: [
            'font-medium',
            row.triggerType === 'MANUAL'
              ? 'text-warning'
              : 'text-text-3',
          ],
        },
        row.triggerType,
      ),
  },
  {
    title: t('common.status'),
    key: 'status',
    width: 96,
    render: row => renderLogStatus(row.status),
  },
  {
    title: t('log.duration'),
    key: 'durationMs',
    width: 92,
    render: row => formatDuration(row.durationMs),
  },
  {
    title: t('job.nodeId'),
    key: 'nodeId',
    width: 120,
    ellipsis: { tooltip: true },
  },
  {
    title: t('log.traceId'),
    key: 'traceId',
    width: 150,
    ellipsis: { tooltip: true },
    render: row =>
      row.traceId
        ? h('span', { class: 'font-mono text-xs' }, row.traceId)
        : '-',
  },
  {
    title: t('opsPage.job.message'),
    key: 'message',
    minWidth: 160,
    ellipsis: { tooltip: true },
    render: row => row.message || row.errorDetail || '-',
  },
  {
    title: t('common.actions'),
    key: 'actions',
    width: 82,
    fixed: 'right',
    render: row =>
      h(
        NButton,
        {
          size: 'small',
          type: row.errorDetail ? 'error' : 'primary',
          onClick: () => openLogDetail(row),
        },
        () => t('opsPage.job.inspect'),
      ),
  },
])

onMounted(() => {
  void logListRequest.run()
})
</script>

<template>
  <div class="flex flex-col gap-3">
    <DataTable
      ref="tableRef"
      :columns="logColumns"
      :data="logRows"
      :loading="logListRequest.loading.value"
      :row-key="(row: SysJobLogItem) => row.id"
      :page-num="logPagination.pageNum.value"
      :page-size="logPagination.pageSize.value"
      :total-count="logPagination.totalCount.value"
      :scroll-x="880"
      :search-model="logFilters"
      :create-search-model="createLogFilters"
      @search="handleLogSearch"
      @reset="handleLogReset"
      @page-change="handleLogPageChange"
      @refresh="logListRequest.run()"
    >
      <template #search="{ searchModel }">
        <NFormItem :label="t('common.status')">
          <NSelect v-model:value="searchModel.status" :options="logStatusOptions" :placeholder="t('opsPage.job.logStatusPlaceholder')" clearable />
        </NFormItem>
        <NFormItem label="Trace ID">
          <NInput v-model:value="searchModel.traceId" :placeholder="t('opsPage.job.traceIdPlaceholder')" clearable class="font-mono" />
        </NFormItem>
      </template>
    </DataTable>
  </div>
</template>
