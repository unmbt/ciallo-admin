<script setup lang="ts">
import { computed, h, onMounted, reactive, ref } from 'vue'
import type { VNodeChild } from 'vue'
import { useI18n } from 'vue-i18n'
import {

  NAlert,
  NButton,
  NDescriptions,
  NDescriptionsItem,
  NDrawer,
  NDrawerContent,
  NForm,
  NFormItem,
  NGi,
  NGrid,
  NInput,
  NInputNumber,
  NModal,
  NPopconfirm,
  NSelect,
  NSpace,
  NSwitch,
  NTag,

} from 'naive-ui'
import type { DataTableColumns, FormInst, FormRules, SelectOption } from 'naive-ui'
import {

  readProblemDetails,

} from '@ciallo-admin/api-client'
import type { CreateJobReq, CronPreviewResp, SysJobItem, SysJobLogItem, UpdateJobReq } from '@ciallo-admin/api-client'
import {
  formatDateTime,
  formatDuration,
  formatProblemMessage,
  isValidCodeIdentifier,
  pad2,
  useLatestRequest,
  usePagination,
  useSubmit,
} from '@web/common'
import { api, rawApi } from '@/api/client'
import {
  showErrorMessage,
  showSuccessMessage,
  showWarningMessage,
} from '@/api/ui-bridge'
import DataTable from '@/components/DataTable.vue'
import DynamicIcon from '@/components/DynamicIcon.vue'
import QueryBar from '@/components/QueryBar.vue'
import { useAuthStore } from '@/stores/auth'

const DEFAULT_TZ_OFFSET_MINS = 480

const { t, locale } = useI18n()
const authStore = useAuthStore()
const pagination = usePagination({ initialPageSize: 20 })

const L = computed(() =>
  locale.value === 'zh-CN'
    ? {
        running: '运行中',
        paused: '已暂停',
        serial: '串行',
        parallel: '并发',
        concurrency: '并发策略',
        timeout: '超时',
        allLogs: '全部日志',
        inspect: '查看',
        searchPlaceholder: '搜索任务编码、名称或处理器标识',
        jobCodeRequired: '请输入任务编码',
        jobCodePattern: '仅支持字母、数字、下划线、连字符或冒号',
        jobNameRequired: '请输入任务名称',
        handlerKeyRequired: '请输入处理器标识',
        cronExprRequired: '请输入 Cron 表达式',
        invalidJsonPrefix: 'JSON 格式错误',
        payloadInvalidJson: '任务载荷不是合法 JSON',
        enterCronFirst: '请先输入 Cron 表达式',
        cronInvalidTitle: 'Cron 表达式无效',
        cronInvalidFallback: '无法解析该 Cron 表达式。',
        cronLabel: 'Cron 表达式（支持 5 位或 6 位）',
        jobCodePlaceholder: '例如 cleanup_expired_sessions',
        jobNamePlaceholder: '便于识别的任务显示名称',
        handlerKeyPlaceholder: 'job-server 中已注册的处理器标识',
        cronPlaceholder: '例如 0 */5 * * * * 或 */15 * * * *',
        initialStatus: '初始状态',
        payloadOptional: '任务载荷 JSON（可选）',
        formatJson: '格式化 JSON',
        remarkPlaceholder: '运维说明或负责人备注',
        saveChanges: '保存修改',
        updatedJob: (name: string) => `已更新任务「${name}」`,
        createdJob: (code: string) => `已创建任务「${code}」`,
        resumedJob: (code: string) => `已恢复任务「${code}」`,
        pausedJob: (code: string) => `已暂停任务「${code}」`,
        deletedJob: (code: string) => `已删除任务「${code}」`,
        deleteFailed: (status: number) => `删除失败（HTTP ${status}）`,
        triggerConfirm: (code: string) => `确认立即触发任务「${code}」吗？`,
        deleteConfirm: (code: string, ver: string) =>
          `确认删除定时任务「${code}」（v${ver}）吗？`,
        logStatusPlaceholder: '执行状态',
        traceIdPlaceholder: '按 TraceId 筛选',
        allJobLogsTitle: '全部定时任务执行日志',
        logDetailTitle: '执行日志详情',
        logId: '日志 ID',
        finishedAt: '结束时间',
        message: '执行信息',
        logSuccess: '成功 (SUCCESS)',
        logFailed: '失败 (FAILED)',
        logRunning: '执行中 (RUNNING)',
      }
    : {
        running: 'Running',
        paused: 'Paused',
        serial: 'Serial',
        parallel: 'Parallel',
        concurrency: 'Concurrency',
        timeout: 'Timeout',
        allLogs: 'All Logs',
        inspect: 'Inspect',
        searchPlaceholder: 'Search job code, name, or handler',
        jobCodeRequired: 'Job code is required',
        jobCodePattern: 'Use letters, digits, underscores, hyphens, or colons',
        jobNameRequired: 'Job name is required',
        handlerKeyRequired: 'Handler key is required',
        cronExprRequired: 'Cron expression is required',
        invalidJsonPrefix: 'Invalid JSON',
        payloadInvalidJson: 'Payload is not valid JSON',
        enterCronFirst: 'Enter a cron expression first',
        cronInvalidTitle: 'Invalid Cron Expression',
        cronInvalidFallback: 'Cron expression could not be parsed.',
        cronLabel: 'Cron Expression (5 or 6 fields)',
        jobCodePlaceholder: 'e.g. cleanup_expired_sessions',
        jobNamePlaceholder: 'Human-readable job title',
        handlerKeyPlaceholder: 'Registered handler key in job-server',
        cronPlaceholder: 'e.g. 0 */5 * * * * or */15 * * * *',
        initialStatus: 'Initial Status',
        payloadOptional: 'Payload JSON (Optional)',
        formatJson: 'Format JSON',
        remarkPlaceholder: 'Operational notes or owner',
        saveChanges: 'Save Changes',
        updatedJob: (name: string) => `Updated job "${name}"`,
        createdJob: (code: string) => `Created job "${code}"`,
        resumedJob: (code: string) => `Resumed job "${code}"`,
        pausedJob: (code: string) => `Paused job "${code}"`,
        deletedJob: (code: string) => `Deleted job "${code}"`,
        deleteFailed: (status: number) => `Delete failed (HTTP ${status})`,
        triggerConfirm: (code: string) => `Trigger job "${code}" immediately?`,
        deleteConfirm: (code: string, ver: string) =>
          `Delete scheduled job "${code}" (v${ver})?`,
        logStatusPlaceholder: 'Execution status',
        traceIdPlaceholder: 'Filter by Trace ID',
        allJobLogsTitle: 'All Job Execution Logs',
        logDetailTitle: 'Execution Log Detail',
        logId: 'Log ID',
        finishedAt: 'Finished At',
        message: 'Message',
        logSuccess: 'SUCCESS',
        logFailed: 'FAILED',
        logRunning: 'RUNNING',
      },
)

const canUpdate = computed(() => authStore.hasPerm('system:job:update'))
const canChangeStatus = computed(() =>
  authStore.hasPerm('system:job:changeStatus'),
)
const canDelete = computed(() => authStore.hasPerm('system:job:delete'))
const canTrigger = computed(() => authStore.hasPerm('system:job:trigger'))

const filters = reactive<{
  keyword: string
  status: number | null
}>({
  keyword: '',
  status: null,
})

const statusFilterOptions = computed<SelectOption[]>(() => [
  { label: L.value.running, value: 1 },
  { label: L.value.paused, value: 0 },
])

const rows = ref<SysJobItem[]>([])
const statusTogglingId = ref<string | null>(null)
const triggeringId = ref<string | null>(null)

function formatTzOffset(offsetMins: number): string {
  const sign = offsetMins >= 0
    ? '+'
    : '-'
  const abs = Math.abs(Math.trunc(offsetMins))
  const hours = Math.floor(abs / 60)
  const mins = abs % 60
  const label = `UTC${sign}${pad2(hours)}:${pad2(mins)}`
  return offsetMins === 480
    ? `${label} (Asia/Shanghai)`
    : label
}

function formatEpochWithOffset(
  msInput: string | number,
  offsetMins: number,
): string {
  const ms = typeof msInput === 'string'
    ? Number(msInput)
    : msInput
  if (!Number.isFinite(ms) || ms <= 0)
    return '-'
  const shifted = new Date(ms + offsetMins * 60_000)
  if (Number.isNaN(shifted.getTime()))
    return '-'
  const yyyy = shifted.getUTCFullYear()
  const mm = pad2(shifted.getUTCMonth() + 1)
  const dd = pad2(shifted.getUTCDate())
  const hh = pad2(shifted.getUTCHours())
  const mi = pad2(shifted.getUTCMinutes())
  const ss = pad2(shifted.getUTCSeconds())
  return `${yyyy}-${mm}-${dd} ${hh}:${mi}:${ss}`
}

function validateOptionalJson(raw: string): string | null {
  const trimmed = raw.trim()
  if (!trimmed)
    return null
  try {
    JSON.parse(trimmed)
    return null
  }
  catch (err) {
    return err instanceof Error
      ? err.message
      : 'Invalid JSON syntax'
  }
}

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

function handleSearch(): void {
  pagination.setPage(1)
  void listRequest.run()
}

function handleReset(): void {
  filters.keyword = ''
  filters.status = null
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
// Create / Edit Modal + Cron Next-5 Preview
// ---------------------------------------------------------------------------
interface JobFormModel {
  jobCode: string
  jobName: string
  jobGroup: string
  handlerKey: string
  cronExpr: string
  tzOffsetMins: number
  timeoutMs: number
  disallowConcurrent: boolean
  status: number
  payloadJson: string
  remark: string
}

const modalVisible = ref(false)
const editingJob = ref<SysJobItem | null>(null)
const formRef = ref<FormInst | null>(null)

const formModel = reactive<JobFormModel>({
  jobCode: '',
  jobName: '',
  jobGroup: 'DEFAULT',
  handlerKey: '',
  cronExpr: '0 */5 * * * *',
  tzOffsetMins: DEFAULT_TZ_OFFSET_MINS,
  timeoutMs: 30000,
  disallowConcurrent: true,
  status: 1,
  payloadJson: '',
  remark: '',
})

const cronPreviewLoading = ref(false)
const cronPreviewResult = ref<CronPreviewResp | null>(null)
const cronPreviewTzOffset = ref<number>(DEFAULT_TZ_OFFSET_MINS)

const isEditMode = computed(() => editingJob.value !== null)

const formRules = computed<FormRules>(() => ({
  jobCode: [
    {
      required: true,
      message: L.value.jobCodeRequired,
      trigger: ['input', 'blur'],
    },
    {
      validator: (_rule, value: string) => {
        if (!value || isValidCodeIdentifier(value.trim()))
          return true
        return new Error(L.value.jobCodePattern)
      },
      trigger: ['input', 'blur'],
    },
  ],
  jobName: [
    {
      required: true,
      message: L.value.jobNameRequired,
      trigger: ['input', 'blur'],
    },
  ],
  handlerKey: [
    {
      required: true,
      message: L.value.handlerKeyRequired,
      trigger: ['input', 'blur'],
    },
  ],
  cronExpr: [
    {
      required: true,
      message: L.value.cronExprRequired,
      trigger: ['input', 'blur'],
    },
  ],
  payloadJson: [
    {
      validator: (_rule, value: string) => {
        const err = validateOptionalJson(value ?? '')
        return err
          ? new Error(`${L.value.invalidJsonPrefix}: ${err}`)
          : true
      },
      trigger: ['input', 'blur'],
    },
  ],
}))

function resetForm(): void {
  formModel.jobCode = ''
  formModel.jobName = ''
  formModel.jobGroup = 'DEFAULT'
  formModel.handlerKey = ''
  formModel.cronExpr = '0 */5 * * * *'
  formModel.tzOffsetMins = DEFAULT_TZ_OFFSET_MINS
  formModel.timeoutMs = 30000
  formModel.disallowConcurrent = true
  formModel.status = 1
  formModel.payloadJson = ''
  formModel.remark = ''
  cronPreviewResult.value = null
}

function openCreateModal(): void {
  editingJob.value = null
  resetForm()
  modalVisible.value = true
}

function openEditModal(row: SysJobItem): void {
  editingJob.value = row
  formModel.jobCode = row.jobCode
  formModel.jobName = row.jobName
  formModel.jobGroup = row.jobGroup || 'DEFAULT'
  formModel.handlerKey = row.handlerKey
  formModel.cronExpr = row.cronExpr
  formModel.tzOffsetMins = row.tzOffsetMins ?? DEFAULT_TZ_OFFSET_MINS
  formModel.timeoutMs = row.timeoutMs ?? 30000
  formModel.disallowConcurrent = row.disallowConcurrent
  formModel.status = row.status
  formModel.payloadJson = row.payloadJson ?? ''
  formModel.remark = row.remark ?? ''
  cronPreviewResult.value = null
  modalVisible.value = true
}

function formatPayloadJson(): void {
  const trimmed = formModel.payloadJson.trim()
  if (!trimmed)
    return
  try {
    const parsed: unknown = JSON.parse(trimmed)
    formModel.payloadJson = JSON.stringify(parsed, null, 2)
  }
  catch {
    showWarningMessage(L.value.payloadInvalidJson)
  }
}

async function handlePreviewCron(): Promise<void> {
  const expr = formModel.cronExpr.trim()
  if (!expr) {
    showWarningMessage(L.value.enterCronFirst)
    return
  }
  cronPreviewLoading.value = true
  try {
    const tz = Number.isFinite(formModel.tzOffsetMins)
      ? formModel.tzOffsetMins
      : DEFAULT_TZ_OFFSET_MINS
    cronPreviewTzOffset.value = tz
    const res = await api.safe.systemJob.previewCron(
      {
        body: {
          cronExpr: expr,
          tzOffsetMins: tz,
          count: 5,
        },
      },
      {
        meta: { silent: true },
      },
    )
    if (res.ok) {
      cronPreviewResult.value = res.data
    }
    else {
      cronPreviewResult.value = {
        valid: false,
        errorMessage: res.problem.detail || res.problem.title,
        nextRunsMs: [],
      }
    }
  }
  finally {
    cronPreviewLoading.value = false
  }
}

const saveJobSubmit = useSubmit(
  async () => {
    const payload = formModel.payloadJson.trim() || undefined
    const remark = formModel.remark.trim() || undefined
    const jobGroup = formModel.jobGroup.trim() || 'DEFAULT'
    const tzOffsetMins = Number.isFinite(formModel.tzOffsetMins)
      ? Math.trunc(formModel.tzOffsetMins)
      : DEFAULT_TZ_OFFSET_MINS
    const timeoutMs = Number.isFinite(formModel.timeoutMs)
      ? Math.max(1000, Math.trunc(formModel.timeoutMs))
      : 30000

    if (editingJob.value) {
      const body: UpdateJobReq = {
        version: editingJob.value.version,
        jobName: formModel.jobName.trim(),
        jobGroup,
        handlerKey: formModel.handlerKey.trim(),
        cronExpr: formModel.cronExpr.trim(),
        tzOffsetMins,
        payloadJson: payload,
        disallowConcurrent: formModel.disallowConcurrent,
        timeoutMs,
        remark,
      }
      await api.systemJob.update({
        params: { id: editingJob.value.id },
        body,
      })
      showSuccessMessage(L.value.updatedJob(body.jobName))
    }
    else {
      const body: CreateJobReq = {
        jobCode: formModel.jobCode.trim(),
        jobName: formModel.jobName.trim(),
        jobGroup,
        handlerKey: formModel.handlerKey.trim(),
        cronExpr: formModel.cronExpr.trim(),
        tzOffsetMins,
        payloadJson: payload,
        disallowConcurrent: formModel.disallowConcurrent,
        timeoutMs,
        status: formModel.status,
        remark,
      }
      await api.systemJob.create({ body })
      showSuccessMessage(L.value.createdJob(body.jobCode))
    }
    modalVisible.value = false
    await listRequest.run()
  },
  {
    validate: async () => {
      if (!formRef.value)
        return
      await formRef.value.validate()
    },
  },
)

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
        ? L.value.resumedJob(row.jobCode)
        : L.value.pausedJob(row.jobCode),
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
        : L.value.deleteFailed(res.status),
    )
    return
  }
  showSuccessMessage(L.value.deletedJob(row.jobCode))
  await listRequest.run()
}

// ---------------------------------------------------------------------------
// Execution Logs Drawer
// ---------------------------------------------------------------------------
const logDrawerVisible = ref(false)
const logTargetJob = ref<SysJobItem | null>(null)
const logPagination = usePagination({ initialPageSize: 15 })
const logRows = ref<SysJobLogItem[]>([])
const logDetailModalVisible = ref(false)
const selectedLog = ref<SysJobLogItem | null>(null)

const logFilters = reactive<{
  status: string | null
  traceId: string
}>({
  status: null,
  traceId: '',
})

const logStatusOptions = computed<SelectOption[]>(() => [
  { label: L.value.logSuccess, value: 'SUCCESS' },
  { label: L.value.logFailed, value: 'FAILED' },
  { label: L.value.logRunning, value: 'RUNNING' },
])

const logListRequest = useLatestRequest(async () => {
  const res = await api.systemJob.logPage({
    query: {
      pageNum: logPagination.pageNum.value,
      pageSize: logPagination.pageSize.value,
      jobId: logTargetJob.value?.id,
      jobCode: logTargetJob.value?.jobCode,
      status: logFilters.status ?? undefined,
      traceId: logFilters.traceId.trim() || undefined,
    },
  })
  logRows.value = logPagination.applyPageResult(res)
})

function openLogsDrawer(job: SysJobItem | null): void {
  logTargetJob.value = job
  logFilters.status = null
  logFilters.traceId = ''
  logPagination.setPage(1)
  logDrawerVisible.value = true
  void logListRequest.run()
}

function handleLogSearch(): void {
  logPagination.setPage(1)
  void logListRequest.run()
}

function handleLogReset(): void {
  logFilters.status = null
  logFilters.traceId = ''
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
  selectedLog.value = row
  logDetailModalVisible.value = true
}

function formatLogStatusLabel(status: string): string {
  const upper = status.toUpperCase()
  if (upper === 'SUCCESS')
    return t('common.success')
  if (upper === 'FAILED' || upper === 'FAILURE')
    return t('common.failure')
  if (upper === 'RUNNING')
    return L.value.running
  return upper
}

function renderLogStatusTag(status: string) {
  const upper = status.toUpperCase()
  const type
    = upper === 'SUCCESS'
      ? 'success'
      : upper === 'FAILED'
        ? 'error'
        : upper === 'RUNNING'
          ? 'info'
          : 'default'
  return h(NTag, { size: 'small', bordered: false, type }, () =>
    formatLogStatusLabel(status))
}

const logColumns = computed<DataTableColumns<SysJobLogItem>>(() => [
  {
    title: t('job.startedAt'),
    key: 'startedAt',
    width: 165,
    render: row => formatDateTime(row.startedAt),
  },
  ...(logTargetJob.value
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
        NTag,
        {
          size: 'small',
          bordered: false,
          type: row.triggerType === 'MANUAL'
            ? 'warning'
            : 'default',
        },
        () => row.triggerType,
      ),
  },
  {
    title: t('common.status'),
    key: 'status',
    width: 96,
    render: row => renderLogStatusTag(row.status),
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
    title: L.value.message,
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
          size: 'tiny',
          secondary: true,
          type: row.errorDetail ? 'error' : 'default',
          onClick: () => openLogDetail(row),
        },
        () => L.value.inspect,
      ),
  },
])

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
      h(NTag, { size: 'small', bordered: false }, () => row.jobGroup || 'DEFAULT'),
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
      h(
        NTag,
        {
          size: 'small',
          type: 'info',
          bordered: false,
          class: 'font-mono',
        },
        () => row.cronExpr,
      ),
  },
  {
    title: L.value.concurrency,
    key: 'disallowConcurrent',
    width: 112,
    render: row =>
      h(
        NTag,
        {
          size: 'small',
          bordered: false,
          type: row.disallowConcurrent ? 'warning' : 'default',
        },
        () => (row.disallowConcurrent ? L.value.serial : L.value.parallel),
      ),
  },
  {
    title: L.value.timeout,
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
                    size: 'tiny',
                    secondary: true,
                    type: 'primary',
                    loading: triggeringId.value === row.id,
                  },
                  () => t('job.triggerNow'),
                ),
              default: () => L.value.triggerConfirm(row.jobCode),
            },
          ),
        )
      }
      buttons.push(
        h(
          NButton,
          {
            size: 'tiny',
            secondary: true,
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
              size: 'tiny',
              secondary: true,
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
                  { size: 'tiny', secondary: true, type: 'error' },
                  () => t('common.delete'),
                ),
              default: () => L.value.deleteConfirm(row.jobCode, row.version),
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
    <QueryBar
      :loading="listRequest.loading.value"
      @search="handleSearch"
      @reset="handleReset"
    >
      <NInput
        v-model:value="filters.keyword"
        :placeholder="L.searchPlaceholder"
        clearable
        class="w-260px"
        @clear="handleSearch"
      />
      <NSelect
        v-model:value="filters.status"
        :options="statusFilterOptions"
        :placeholder="t('common.status')"
        clearable
        class="w-140px"
        @update:value="handleSearch"
      />
    </QueryBar>

    <DataTable
      :title="t('job.title')"
      :columns="columns"
      :data="rows"
      :loading="listRequest.loading.value"
      :row-key="(row: SysJobItem) => row.id"
      :page-num="pagination.pageNum.value"
      :page-size="pagination.pageSize.value"
      :total-count="pagination.totalCount.value"
      :scroll-x="1480"
      @page-change="handlePageChange"
      @refresh="listRequest.run()"
    >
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
        <NButton size="small" secondary @click="openLogsDrawer(null)">
          <template #icon>
            <DynamicIcon name="i-tabler-history" :size="15" />
          </template>
          {{ L.allLogs }}
        </NButton>
      </template>
    </DataTable>

    <!-- Create / Edit Job Modal -->
    <NModal
      v-model:show="modalVisible"
      preset="card"
      :title="
        isEditMode
          ? `${t('job.editJob')}: ${editingJob?.jobCode}`
          : t('job.createJob')
      "
      class="w-700px max-w-95vw"
      :mask-closable="!saveJobSubmit.busy.value"
    >
      <NForm
        ref="formRef"
        :model="formModel"
        :rules="formRules"
        label-placement="top"
        size="small"
      >
        <NGrid :cols="2" :x-gap="14">
          <NGi>
            <NFormItem :label="t('job.jobCode')" path="jobCode">
              <NInput
                v-model:value="formModel.jobCode"
                :disabled="isEditMode"
                :placeholder="L.jobCodePlaceholder"
              />
            </NFormItem>
          </NGi>
          <NGi>
            <NFormItem :label="t('job.jobName')" path="jobName">
              <NInput
                v-model:value="formModel.jobName"
                :placeholder="L.jobNamePlaceholder"
              />
            </NFormItem>
          </NGi>
          <NGi>
            <NFormItem :label="t('job.jobGroup')" path="jobGroup">
              <NInput v-model:value="formModel.jobGroup" placeholder="DEFAULT" />
            </NFormItem>
          </NGi>
          <NGi>
            <NFormItem :label="t('job.handlerKey')" path="handlerKey">
              <NInput
                v-model:value="formModel.handlerKey"
                :placeholder="L.handlerKeyPlaceholder"
              />
            </NFormItem>
          </NGi>
        </NGrid>

        <NFormItem :label="L.cronLabel" path="cronExpr">
          <div class="w-full flex flex-col gap-2">
            <div class="flex items-center gap-2">
              <NInput
                v-model:value="formModel.cronExpr"
                class="flex-1 font-mono"
                :placeholder="L.cronPlaceholder"
                @update:value="cronPreviewResult = null"
              />
              <NButton
                size="small"
                type="info"
                secondary
                :loading="cronPreviewLoading"
                @click="handlePreviewCron"
              >
                <template #icon>
                  <DynamicIcon name="i-tabler-clock-play" :size="15" />
                </template>
                {{ t("job.previewCron") }}
              </NButton>
            </div>
            <NAlert
              v-if="cronPreviewResult && !cronPreviewResult.valid"
              type="error"
              :show-icon="true"
              :title="L.cronInvalidTitle"
            >
              {{ cronPreviewResult.errorMessage || L.cronInvalidFallback }}
            </NAlert>
            <NAlert
              v-else-if="cronPreviewResult && cronPreviewResult.valid"
              type="success"
              :show-icon="true"
              :title="`${t('job.nextRunsTitle')} — ${formatTzOffset(cronPreviewTzOffset)}`"
            >
              <ol class="m-0 pl-4 space-y-1 font-mono text-xs">
                <li
                  v-for="(ts, idx) in cronPreviewResult.nextRunsMs"
                  :key="`${ts}-${idx}`"
                >
                  {{ formatEpochWithOffset(ts, cronPreviewTzOffset) }}
                </li>
              </ol>
            </NAlert>
          </div>
        </NFormItem>

        <NGrid :cols="3" :x-gap="14">
          <NGi>
            <NFormItem :label="t('job.tzOffsetMins')" path="tzOffsetMins">
              <NInputNumber
                v-model:value="formModel.tzOffsetMins"
                :min="-720"
                :max="840"
                :step="60"
                class="w-full"
              />
            </NFormItem>
          </NGi>
          <NGi>
            <NFormItem :label="t('job.timeoutMs')" path="timeoutMs">
              <NInputNumber
                v-model:value="formModel.timeoutMs"
                :min="1000"
                :max="3600000"
                :step="1000"
                class="w-full"
              />
            </NFormItem>
          </NGi>
          <NGi>
            <NFormItem
              :label="t('job.disallowConcurrent')"
              path="disallowConcurrent"
            >
              <NSwitch v-model:value="formModel.disallowConcurrent">
                <template #checked>
                  {{ L.serial }}
                </template>
                <template #unchecked>
                  {{ L.parallel }}
                </template>
              </NSwitch>
            </NFormItem>
          </NGi>
        </NGrid>

        <NFormItem v-if="!isEditMode" :label="L.initialStatus" path="status">
          <NSwitch
            :value="formModel.status === 1"
            @update:value="(v: boolean) => (formModel.status = v ? 1 : 0)"
          >
            <template #checked>
              {{ L.running }}
            </template>
            <template #unchecked>
              {{ L.paused }}
            </template>
          </NSwitch>
        </NFormItem>

        <NFormItem :label="L.payloadOptional" path="payloadJson">
          <div class="w-full flex flex-col gap-1">
            <div class="flex justify-end">
              <NButton
                text
                size="tiny"
                type="primary"
                @click="formatPayloadJson"
              >
                {{ L.formatJson }}
              </NButton>
            </div>
            <NInput
              v-model:value="formModel.payloadJson"
              type="textarea"
              :rows="3"
              class="font-mono text-xs"
              placeholder="{&quot;batchSize&quot;: 100}"
            />
          </div>
        </NFormItem>

        <NFormItem :label="t('common.remark')" path="remark">
          <NInput
            v-model:value="formModel.remark"
            type="textarea"
            :rows="2"
            :placeholder="L.remarkPlaceholder"
          />
        </NFormItem>
      </NForm>

      <template #footer>
        <div class="flex justify-end gap-2">
          <NButton
            size="small"
            :disabled="saveJobSubmit.busy.value"
            @click="modalVisible = false"
          >
            {{ t("common.cancel") }}
          </NButton>
          <NButton
            size="small"
            type="primary"
            :loading="saveJobSubmit.busy.value"
            @click="saveJobSubmit.submit()"
          >
            {{ isEditMode ? L.saveChanges : t("job.createJob") }}
          </NButton>
        </div>
      </template>
    </NModal>

    <!-- Execution Logs Drawer -->
    <NDrawer v-model:show="logDrawerVisible" :width="960" placement="right">
      <NDrawerContent
        :title="
          logTargetJob
            ? `${t('job.executionLogs')} — ${logTargetJob.jobName} (${logTargetJob.jobCode})`
            : L.allJobLogsTitle
        "
        closable
      >
        <div class="flex flex-col gap-3">
          <QueryBar
            :loading="logListRequest.loading.value"
            @search="handleLogSearch"
            @reset="handleLogReset"
          >
            <NSelect
              v-model:value="logFilters.status"
              :options="logStatusOptions"
              :placeholder="L.logStatusPlaceholder"
              clearable
              class="w-165px"
              @update:value="handleLogSearch"
            />
            <NInput
              v-model:value="logFilters.traceId"
              :placeholder="L.traceIdPlaceholder"
              clearable
              class="w-240px font-mono"
              @clear="handleLogSearch"
            />
          </QueryBar>

          <DataTable
            :columns="logColumns"
            :data="logRows"
            :loading="logListRequest.loading.value"
            :row-key="(row: SysJobLogItem) => row.id"
            :page-num="logPagination.pageNum.value"
            :page-size="logPagination.pageSize.value"
            :total-count="logPagination.totalCount.value"
            :scroll-x="880"
            @page-change="handleLogPageChange"
            @refresh="logListRequest.run()"
          />
        </div>
      </NDrawerContent>
    </NDrawer>

    <!-- Execution Log Detail Modal -->
    <NModal
      v-model:show="logDetailModalVisible"
      preset="card"
      :title="L.logDetailTitle"
      class="w-680px max-w-95vw"
    >
      <template v-if="selectedLog">
        <NDescriptions bordered :column="2" size="small" label-placement="left">
          <NDescriptionsItem :label="L.logId">
            <span class="font-mono text-xs">{{ selectedLog.id }}</span>
          </NDescriptionsItem>
          <NDescriptionsItem :label="t('job.jobCode')">
            <span class="font-mono text-xs">{{ selectedLog.jobCode }}</span>
          </NDescriptionsItem>
          <NDescriptionsItem :label="t('job.handlerKey')">
            <span class="font-mono text-xs">{{ selectedLog.handlerKey }}</span>
          </NDescriptionsItem>
          <NDescriptionsItem :label="t('common.status')">
            <NTag
              size="small"
              :bordered="false"
              :type="
                selectedLog.status === 'SUCCESS'
                  ? 'success'
                  : selectedLog.status === 'FAILED'
                    ? 'error'
                    : 'info'
              "
            >
              {{ formatLogStatusLabel(selectedLog.status) }}
            </NTag>
          </NDescriptionsItem>
          <NDescriptionsItem :label="t('job.triggerType')">
            {{ selectedLog.triggerType }}
          </NDescriptionsItem>
          <NDescriptionsItem :label="t('job.nodeId')">
            <span class="font-mono text-xs">{{ selectedLog.nodeId }}</span>
          </NDescriptionsItem>
          <NDescriptionsItem :label="t('job.startedAt')">
            {{ formatDateTime(selectedLog.startedAt) }}
          </NDescriptionsItem>
          <NDescriptionsItem :label="L.finishedAt">
            {{ formatDateTime(selectedLog.finishedAt) }}
          </NDescriptionsItem>
          <NDescriptionsItem :label="t('log.duration')">
            {{ formatDuration(selectedLog.durationMs) }}
          </NDescriptionsItem>
          <NDescriptionsItem :label="t('log.traceId')">
            <span class="font-mono text-xs">{{ selectedLog.traceId || "-" }}</span>
          </NDescriptionsItem>
          <NDescriptionsItem :label="L.message" :span="2">
            {{ selectedLog.message || "-" }}
          </NDescriptionsItem>
        </NDescriptions>

        <div v-if="selectedLog.errorDetail" class="mt-3">
          <div class="text-xs font-semibold text-red-600 mb-1">
            {{ t("job.errorDetail") }}
          </div>
          <pre
            class="m-0 p-3 rounded bg-neutral-900 text-red-200 text-xs font-mono overflow-auto max-h-300px whitespace-pre-wrap break-all"
          >{{ selectedLog.errorDetail }}</pre>
        </div>
      </template>
    </NModal>
  </div>
</template>
