<script setup lang="ts">
import { readProblemDetails } from '@ciallo-admin/api-client'
import {
  formatDateTime,
  formatDuration,
  formatProblemMessage,
  usePagination,
} from '@web/common'
import type { DataTableInstance } from '@/components/data-table'
import { api, rawApi } from '@/api/client'
import { showErrorMessage, showSuccessMessage } from '@/api/ui-bridge'
import { useLatestRequest } from '@/hooks'
import { useAuthStore } from '@/stores/auth'
import type { SysJobItem } from '@ciallo-admin/api-client'
import type { DataTableColumns, SelectOption } from 'naive-ui'
import type { VNodeChild } from 'vue'

const { t } = useI18n()
const authStore = useAuthStore()
const pagination = usePagination({ initialPageSize: 20 })

const canUpdate = computed(() => authStore.hasPerm('system:job:update'))
const canChangeStatus = computed(() =>
  authStore.hasPerm('system:job:changeStatus'),
)
const canDelete = computed(() => authStore.hasPerm('system:job:delete'))
const canTrigger = computed(() => authStore.hasPerm('system:job:trigger'))

interface JobFilters {
  keyword: string
  status: number | null
}

function createFilters(): JobFilters {
  return { keyword: '', status: null }
}

const filters = reactive<JobFilters>(createFilters())

const statusFilterOptions = computed<SelectOption[]>(() => [
  {
    label: t('opsPage.job.running'),
    value: 1,
  },
  {
    label: t('opsPage.job.paused'),
    value: 0,
  },
])

const rows = ref<SysJobItem[]>([])
const statusTogglingId = ref<string | null>(null)
const triggeringId = ref<string | null>(null)

const listRequest = useLatestRequest(async () => {
  const res = await api.systemJob.page({
    query: {
      pageNum: pagination.pageNum.value,
      pageSize: pagination.pageSize.value,
      keyword: filters.keyword.trim() || undefined,
      status: filters.status ?? undefined,
    },
  })
  rows.value = pagination.applyPageResult(res)
})

function handleSearch(query: JobFilters): void {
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

// ---------------------------------------------------------------------------
// Create / Edit Modal, Execution Logs Drawer
// ---------------------------------------------------------------------------
const tableRef = ref<DataTableInstance>()

function openJobModal(job?: SysJobItem): void {
  void tableRef.value?.doOpen({
    title: job
      ? `${t('job.editJob')}: ${job.jobCode}`
      : t('job.createJob'),
    width: 700,
    component: () => import('./components/JobFormModal.vue'),
    params: { job },
    onClose: (result) => {
      if (!result)
        return
      showSuccessMessage(
        result.mode === 'update'
          ? t('opsPage.job.updatedJob', { name: result.label })
          : t('opsPage.job.createdJob', { code: result.label }),
      )
      void listRequest.run()
    },
  })
}

function openCreateModal(): void {
  openJobModal()
}

function openEditModal(row: SysJobItem): void {
  openJobModal(row)
}

function openLogsDrawer(job: SysJobItem | null): void {
  void tableRef.value?.doOpenDetail({
    title: job
      ? `${t('job.executionLogs')} — ${job.jobName} (${job.jobCode})`
      : t('opsPage.job.allJobLogsTitle'),
    width: 960,
    component: () => import('./components/JobLogsDrawer.vue'),
    params: { job: job ?? undefined },
  })
}

async function handleToggleStatus(
  row: SysJobItem,
  nextValue: boolean,
): Promise<void> {
  if (!canChangeStatus.value || statusTogglingId.value)
    return
  statusTogglingId.value = row.id
  try {
    const nextStatus = nextValue ? 1 : 0
    const updated = await api.systemJob.changeStatus({
      params: { id: row.id },
      body: {
        version: row.version,
        status: nextStatus,
      },
    })
    const idx = rows.value.findIndex(item => item.id === row.id)
    if (idx >= 0) {
      rows.value[idx] = updated
    }
    showSuccessMessage(
      nextStatus === 1
        ? t('opsPage.job.resumedJob', { code: row.jobCode })
        : t('opsPage.job.pausedJob', { code: row.jobCode }),
    )
  }
  finally {
    statusTogglingId.value = null
  }
}

async function handleTriggerJob(row: SysJobItem): Promise<void> {
  if (!canTrigger.value || triggeringId.value)
    return
  triggeringId.value = row.id
  try {
    const res = await api.systemJob.trigger({
      params: { id: row.id },
    })
    showSuccessMessage(
      t('job.triggerAccepted', { traceId: res.traceId || 'n/a' }),
    )
  }
  finally {
    triggeringId.value = null
  }
}

async function handleDeleteJob(row: SysJobItem): Promise<void> {
  if (!canDelete.value)
    return
  const res = await rawApi.invokeProxyRaw(
    `/api/v1/system/jobs/${encodeURIComponent(row.id)}`,
    {
      method: 'DELETE',
      query: { version: row.version },
    },
  )
  if (!res.ok) {
    const problem = await readProblemDetails(res.response)
    showErrorMessage(
      problem
        ? formatProblemMessage(problem)
        : t('opsPage.job.deleteFailed', { status: res.status }),
    )
    return
  }
  showSuccessMessage(t('opsPage.job.deletedJob', { code: row.jobCode }))
  await listRequest.run()
}

const columns = computed<DataTableColumns<SysJobItem>>(() => [
  {
    title: t('job.jobCode'),
    key: 'jobCode',
    width: 160,
    ellipsis: { tooltip: true },
    render: row => h('span', { class: 'font-mono font-medium' }, row.jobCode),
  },
  {
    title: t('job.jobName'),
    key: 'jobName',
    width: 170,
    ellipsis: { tooltip: true },
  },
  {
    title: t('job.jobGroup'),
    key: 'jobGroup',
    width: 110,
    render: row =>
      h('span', { class: 'font-medium text-text-3' }, row.jobGroup || 'DEFAULT'),
  },
  {
    title: t('job.handlerKey'),
    key: 'handlerKey',
    width: 160,
    ellipsis: { tooltip: true },
    render: row => h('span', { class: 'font-mono text-xs' }, row.handlerKey),
  },
  {
    title: t('job.cronExpr'),
    key: 'cronExpr',
    width: 150,
    render: row =>
      h('span', { class: 'font-mono font-medium text-info' }, row.cronExpr),
  },
  {
    title: t('opsPage.job.concurrency'),
    key: 'disallowConcurrent',
    width: 112,
    render: row =>
      h(
        'span',
        {
          class: [
            'font-medium',
            row.disallowConcurrent ? 'text-warning' : 'text-text-3',
          ],
        },
        row.disallowConcurrent
          ? t('opsPage.job.serial')
          : t('opsPage.job.parallel'),
      ),
  },
  {
    title: t('opsPage.job.timeout'),
    key: 'timeoutMs',
    width: 92,
    render: row => formatDuration(row.timeoutMs),
  },
  {
    title: t('common.status'),
    key: 'status',
    width: 96,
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
    width: 265,
    fixed: 'right',
    render: (row) => {
      const buttons: VNodeChild[] = []
      if (canTrigger.value) {
        buttons.push(
          h(
            NPopconfirm,
            {
              onPositiveClick: () => void handleTriggerJob(row),
            },
            {
              trigger: () =>
                h(
                  NButton,
                  {
                    size: 'small',
                    type: 'primary',
                    loading: triggeringId.value === row.id,
                  },
                  () => t('job.triggerNow'),
                ),
              default: () => t('opsPage.job.triggerConfirm', { code: row.jobCode }),
            },
          ),
        )
      }
      buttons.push(
        h(
          NButton,
          {
            size: 'small',
            type: 'info',
            onClick: () => openLogsDrawer(row),
          },
          () => t('job.executionLogs'),
        ),
      )
      if (canUpdate.value) {
        buttons.push(
          h(
            NButton,
            {
              size: 'small',
              onClick: () => openEditModal(row),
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
              onPositiveClick: () => void handleDeleteJob(row),
            },
            {
              trigger: () =>
                h(
                  NButton,
                  { size: 'small', type: 'error' },
                  () => t('common.delete'),
                ),
              default: () => t('opsPage.job.deleteConfirm', { code: row.jobCode, ver: row.version }),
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
      :title="t('job.title')"
      :columns="columns"
      :data="rows"
      :loading="listRequest.loading.value"
      :row-key="(row: SysJobItem) => row.id"
      :page-num="pagination.pageNum.value"
      :page-size="pagination.pageSize.value"
      :total-count="pagination.totalCount.value"
      :scroll-x="1480"
      :search-model="filters"
      :create-search-model="createFilters"
      @search="handleSearch"
      @reset="handleReset"
      @page-change="handlePageChange"
      @refresh="listRequest.run()"
    >
      <template #search="{ searchModel }">
        <NFormItem :label="t('common.keyword')">
          <NInput v-model:value="searchModel.keyword" :placeholder="t('opsPage.job.searchPlaceholder')" clearable />
        </NFormItem>
        <NFormItem :label="t('common.status')">
          <NSelect v-model:value="searchModel.status" :options="statusFilterOptions" :placeholder="t('common.status')" clearable />
        </NFormItem>
      </template>
      <template #toolbar>
        <NButton
          v-perm="'system:job:create'"
          type="primary"
          size="small"
          @click="openCreateModal"
        >
          <template #icon>
            <DynamicIcon name="i-tabler-plus" :size="15" />
          </template>
          {{ t("job.createJob") }}
        </NButton>
        <NButton size="small" @click="openLogsDrawer(null)">
          <template #icon>
            <DynamicIcon name="i-tabler-history" :size="15" />
          </template>
          {{ t('opsPage.job.allLogs') }}
        </NButton>
      </template>
    </DataTable>
  </div>
</template>
