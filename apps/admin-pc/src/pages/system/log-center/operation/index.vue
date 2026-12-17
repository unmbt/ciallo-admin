<script setup lang="ts">
import { computed, h, onMounted, reactive, ref } from 'vue'
import { useI18n } from 'vue-i18n'
import {

  NAlert,
  NButton,
  NDatePicker,
  NDescriptions,
  NDescriptionsItem,
  NDrawer,
  NDrawerContent,
  NInput,
  NSelect,
  NSpin,
  NTag,

} from 'naive-ui'
import type { DataTableColumns, SelectOption } from 'naive-ui'
import type { OpLogDetail, OpLogSummary } from '@ciallo-admin/api-client'
import { formatDateTime, formatDuration } from '@web/common'
import { api } from '@/api/client'
import DataTable from '@/components/DataTable.vue'
import QueryBar from '@/components/QueryBar.vue'

const { t, locale } = useI18n()

const L = computed(() =>
  locale.value === 'zh-CN'
    ? {
        time: '操作时间',
        modulePlaceholder: '业务模块（如 users）',
        opType: '操作类型',
        opCreate: '新增 (CREATE)',
        opUpdate: '修改 (UPDATE)',
        opDelete: '删除 (DELETE)',
        opOther: '其他 (OTHER)',
        detailTitle: '操作审计详情',
        operationFailed: '操作执行失败',
        errorFallback: '请求返回了错误响应。',
        logId: '日志 ID',
        moduleAndOp: '模块 / 操作',
        title: '操作标题',
        targetId: '目标资源 ID',
        pageAndAction: '页面 / 交互编码',
        operationId: 'OpenAPI Operation ID',
        noRequestParams: '未捕获请求参数。',
      }
    : {
        time: 'Time',
        modulePlaceholder: 'Module (e.g. users)',
        opType: 'Op Type',
        opCreate: 'CREATE',
        opUpdate: 'UPDATE',
        opDelete: 'DELETE',
        opOther: 'OTHER',
        detailTitle: 'Operation Audit Detail',
        operationFailed: 'Operation Failed',
        errorFallback: 'Request returned an error response.',
        logId: 'Log ID',
        moduleAndOp: 'Module / Op',
        title: 'Title',
        targetId: 'Target ID',
        pageAndAction: 'Page / UI Action',
        operationId: 'Operation ID',
        noRequestParams: 'No request parameters captured.',
      },
)

const loading = ref(false)
const rows = ref<OpLogSummary[]>([])
const pageNum = ref(1)
const pageSize = ref(20)
const totalCount = ref<string | number>('0')

const query = reactive<{
  moduleName: string
  operatorName: string
  opType: string | null
  methodFilter: string | null
  status: string | null
  traceId: string
  timeRange: [number, number] | null
}>({
  moduleName: '',
  operatorName: '',
  opType: null,
  methodFilter: null,
  status: null,
  traceId: '',
  timeRange: null,
})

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
  { label: L.value.opCreate, value: 'CREATE' },
  { label: L.value.opUpdate, value: 'UPDATE' },
  { label: L.value.opDelete, value: 'DELETE' },
  { label: L.value.opOther, value: 'OTHER' },
])

const detailOpen = ref(false)
const detailLoading = ref(false)
const detailData = ref<OpLogDetail | null>(null)

const displayedRows = computed<OpLogSummary[]>(() => {
  const m = query.methodFilter
  if (!m)
    return rows.value
  return rows.value.filter(
    r => (r.requestMethod || '').toUpperCase() === m.toUpperCase(),
  )
})

const formattedRequestParams = computed<string>(() => {
  const raw = detailData.value?.requestParams
  if (!raw || !raw.trim())
    return ''
  try {
    const parsed: unknown = JSON.parse(raw)
    return JSON.stringify(parsed, null, 2)
  }
  catch {
    return raw
  }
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

function handleSearch(): void {
  pageNum.value = 1
  void loadList()
}

function handleReset(): void {
  query.moduleName = ''
  query.operatorName = ''
  query.opType = null
  query.methodFilter = null
  query.status = null
  query.traceId = ''
  query.timeRange = null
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

async function openDetail(row: OpLogSummary): Promise<void> {
  detailData.value = { operation: row }
  detailOpen.value = true
  detailLoading.value = true
  try {
    detailData.value = await api.systemLog.opGet({
      params: { id: row.id },
    })
  }
  finally {
    detailLoading.value = false
  }
}

function methodTagType(
  meth?: string,
): 'info' | 'success' | 'warning' | 'error' | 'default' {
  switch ((meth || '').toUpperCase()) {
    case 'POST':
      return 'success'
    case 'PUT':
    case 'PATCH':
      return 'warning'
    case 'DELETE':
      return 'error'
    case 'GET':
      return 'info'
    default:
      return 'default'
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

function durationTagType(ms: string): 'success' | 'warning' | 'error' {
  const n = Number(ms)
  if (!Number.isFinite(n) || n < 300)
    return 'success'
  if (n < 1500)
    return 'warning'
  return 'error'
}

const columns = computed<DataTableColumns<OpLogSummary>>(() => [
  {
    title: L.value.time,
    key: 'operateAt',
    width: 175,
    render: row => formatDateTime(row.operateAt),
  },
  {
    title: t('log.module'),
    key: 'moduleName',
    width: 120,
    render: row =>
      h(
        NTag,
        { size: 'small', type: 'info', bordered: false },
        {
          default: () => row.moduleName,
        },
      ),
  },
  {
    title: t('log.method'),
    key: 'requestMethod',
    width: 90,
    render: row =>
      h(
        NTag,
        {
          size: 'small',
          type: methodTagType(row.requestMethod),
          bordered: false,
        },
        {
          default: () => row.requestMethod || row.opType,
        },
      ),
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
        NTag,
        {
          size: 'small',
          type: isSuccess(row.status)
            ? 'success'
            : 'error',
          bordered: false,
        },
        {
          default: () => formatStatusLabel(row.status),
        },
      ),
  },
  {
    title: t('log.duration'),
    key: 'durationMs',
    width: 100,
    render: row =>
      h(
        NTag,
        {
          size: 'small',
          type: durationTagType(row.durationMs),
          bordered: false,
        },
        {
          default: () => formatDuration(row.durationMs),
        },
      ),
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
          size: 'tiny',
          type: 'primary',
          secondary: true,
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
    <QueryBar :loading="loading" @search="handleSearch" @reset="handleReset">
      <NInput
        v-model:value="query.moduleName"
        :placeholder="L.modulePlaceholder"
        clearable
        style="width: 165px"
      />
      <NInput
        v-model:value="query.operatorName"
        :placeholder="t('log.operator')"
        clearable
        style="width: 150px"
      />
      <NSelect
        v-model:value="query.methodFilter"
        :options="methodOptions"
        :placeholder="t('log.method')"
        clearable
        style="width: 135px"
      />
      <NSelect
        v-model:value="query.opType"
        :options="opTypeOptions"
        :placeholder="L.opType"
        clearable
        style="width: 145px"
      />
      <NSelect
        v-model:value="query.status"
        :options="statusOptions"
        :placeholder="t('common.status')"
        clearable
        style="width: 155px"
      />
      <NInput
        v-model:value="query.traceId"
        :placeholder="t('log.traceId')"
        clearable
        style="width: 190px"
      />
      <NDatePicker
        v-model:value="query.timeRange"
        type="datetimerange"
        clearable
        style="width: 340px"
      />
    </QueryBar>

    <DataTable
      :title="t('log.opTitle')"
      :columns="columns"
      :data="displayedRows"
      :loading="loading"
      :row-key="(row: OpLogSummary) => row.id"
      :page-num="pageNum"
      :page-size="pageSize"
      :total-count="totalCount"
      :scroll-x="1320"
      @page-change="handlePageChange"
      @refresh="loadList"
    />

    <NDrawer v-model:show="detailOpen" :width="680">
      <NDrawerContent :title="L.detailTitle" closable>
        <NSpin :show="detailLoading">
          <div v-if="detailData" class="flex flex-col gap-4">
            <NAlert
              v-if="
                !isSuccess(detailData.operation.status)
                  || detailData.operation.errorCode
                  || detailData.operation.errorSummary
              "
              type="error"
              :bordered="false"
              :title="detailData.operation.errorCode || L.operationFailed"
            >
              {{ detailData.operation.errorSummary || L.errorFallback }}
            </NAlert>

            <NDescriptions
              bordered
              :column="1"
              label-placement="left"
              :label-style="{ width: '150px' }"
            >
              <NDescriptionsItem :label="L.logId">
                <code class="text-xs">{{ detailData.operation.id }}</code>
              </NDescriptionsItem>
              <NDescriptionsItem :label="L.time">
                {{ formatDateTime(detailData.operation.operateAt) }}
              </NDescriptionsItem>
              <NDescriptionsItem :label="L.moduleAndOp">
                <div class="flex items-center gap-2">
                  <NTag size="small" type="info" :bordered="false">
                    {{ detailData.operation.moduleName }}
                  </NTag>
                  <NTag
                    size="small"
                    :type="methodTagType(detailData.operation.requestMethod)"
                    :bordered="false"
                  >
                    {{
                      detailData.operation.requestMethod
                        || detailData.operation.opType
                    }}
                  </NTag>
                  <NTag
                    size="small"
                    :type="
                      isSuccess(detailData.operation.status) ? 'success' : 'error'
                    "
                    :bordered="false"
                  >
                    {{ formatStatusLabel(detailData.operation.status) }}
                  </NTag>
                </div>
              </NDescriptionsItem>
              <NDescriptionsItem :label="L.title">
                {{ detailData.operation.title }}
              </NDescriptionsItem>
              <NDescriptionsItem :label="t('log.path')">
                <code class="text-xs break-all">
                  {{ detailData.operation.requestPath || "-" }}
                </code>
              </NDescriptionsItem>
              <NDescriptionsItem :label="t('log.operator')">
                {{
                  detailData.operation.operatorNickname
                    || detailData.operation.operatorName
                    || detailData.operation.operatorId
                    || "-"
                }}
              </NDescriptionsItem>
              <NDescriptionsItem :label="L.targetId">
                <code class="text-xs">{{ detailData.operation.targetId || "-" }}</code>
              </NDescriptionsItem>
              <NDescriptionsItem :label="t('log.duration')">
                {{ formatDuration(detailData.operation.durationMs) }}
              </NDescriptionsItem>
              <NDescriptionsItem :label="t('log.clientIp')">
                <code>{{ detailData.operation.clientIp || "-" }}</code>
              </NDescriptionsItem>
              <NDescriptionsItem :label="L.pageAndAction">
                <span class="text-xs">
                  {{ detailData.pagePath || "-" }}
                  <template v-if="detailData.uiActionCode">
                    ({{ detailData.uiActionCode }})
                  </template>
                </span>
              </NDescriptionsItem>
              <NDescriptionsItem :label="t('log.traceId')">
                <code class="text-xs break-all">
                  {{ detailData.operation.traceId || "-" }}
                </code>
              </NDescriptionsItem>
              <NDescriptionsItem :label="L.operationId">
                <code class="text-xs break-all">
                  {{ detailData.operationId || "-" }}
                </code>
              </NDescriptionsItem>
              <NDescriptionsItem :label="t('log.userAgent')">
                <span class="text-xs break-all">
                  {{ detailData.userAgent || "-" }}
                </span>
              </NDescriptionsItem>
            </NDescriptions>

            <div class="flex flex-col gap-2">
              <div class="text-sm font-semibold">
                {{ t("log.requestParams") }}
              </div>
              <pre
                v-if="formattedRequestParams"
                class="m-0 p-3 rounded text-xs leading-relaxed overflow-auto max-h-360px bg-fill border border-line whitespace-pre-wrap break-words"
              >{{ formattedRequestParams }}</pre>
              <div v-else class="text-xs text-text-3">
                {{ L.noRequestParams }}
              </div>
            </div>
          </div>
        </NSpin>
      </NDrawerContent>
    </NDrawer>
  </div>
</template>
