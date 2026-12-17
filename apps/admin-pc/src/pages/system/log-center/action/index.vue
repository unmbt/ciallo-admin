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
import type { ActionLogDetail, ActionLogSummary } from '@ciallo-admin/api-client'
import { formatDateTime } from '@web/common'
import { api } from '@/api/client'
import DataTable from '@/components/DataTable.vue'
import QueryBar from '@/components/QueryBar.vue'

const { t, locale } = useI18n()

const L = computed(() =>
  locale.value === 'zh-CN'
    ? {
        occurredAt: '发生时间',
        receivedAt: '入库时间',
        action: '交互行为',
        result: '结果',
        clientApp: '客户端应用',
        eventId: '事件 ID',
        operatorIdPlaceholder: '操作人 ID',
        traceOrSessionPlaceholder: 'TraceId / 会话 ID',
        detailTitle: '行为日志详情',
        logId: '日志 ID',
        eventAndAction: '事件 / 行为',
        page: '来源页面',
        targetId: '目标资源 ID',
        clientAppAndIp: '客户端应用 / IP',
        operationId: 'OpenAPI Operation ID',
        noDetailPayload: '未记录额外行为详情载荷。',
      }
    : {
        occurredAt: 'Occurred At',
        receivedAt: 'Received At',
        action: 'Action',
        result: 'Result',
        clientApp: 'Client App',
        eventId: 'Event ID',
        operatorIdPlaceholder: 'Operator ID',
        traceOrSessionPlaceholder: 'Trace / Session ID',
        detailTitle: 'User Action Log Detail',
        logId: 'Log ID',
        eventAndAction: 'Event / Action',
        page: 'Page',
        targetId: 'Target ID',
        clientAppAndIp: 'Client App / IP',
        operationId: 'Operation ID',
        noDetailPayload: 'No extra detail payload recorded.',
      },
)

const loading = ref(false)
const rows = ref<ActionLogSummary[]>([])
const pageNum = ref(1)
const pageSize = ref(20)
const totalCount = ref<string | number>('0')

const query = reactive<{
  operatorId: string
  eventType: string | null
  actionCode: string
  pagePathFilter: string
  traceId: string
  timeRange: [number, number] | null
}>({
  operatorId: '',
  eventType: null,
  actionCode: '',
  pagePathFilter: '',
  traceId: '',
  timeRange: null,
})

const eventTypeOptions: SelectOption[] = [
  { label: 'CLICK', value: 'CLICK' },
  { label: 'NAV', value: 'NAV' },
  { label: 'SUBMIT', value: 'SUBMIT' },
  { label: 'EXPORT', value: 'EXPORT' },
  { label: 'SEARCH', value: 'SEARCH' },
  { label: 'ERROR', value: 'ERROR' },
]

const detailOpen = ref(false)
const detailLoading = ref(false)
const detailData = ref<ActionLogDetail | null>(null)

const displayedRows = computed<ActionLogSummary[]>(() => {
  const path = query.pagePathFilter.trim().toLowerCase()
  if (!path)
    return rows.value
  return rows.value.filter(r =>
    (r.pagePath || '').toLowerCase().includes(path),
  )
})

const formattedDetailJson = computed<string>(() => {
  const raw = detailData.value?.detailJson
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

function handleSearch(): void {
  pageNum.value = 1
  void loadList()
}

function handleReset(): void {
  query.operatorId = ''
  query.eventType = null
  query.actionCode = ''
  query.pagePathFilter = ''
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

async function openDetail(row: ActionLogSummary): Promise<void> {
  detailData.value = { action: row }
  detailOpen.value = true
  detailLoading.value = true
  try {
    detailData.value = await api.systemLog.actionGet({
      params: { id: row.id },
    })
  }
  finally {
    detailLoading.value = false
  }
}

function resultTagType(result: string): 'success' | 'error' | 'warning' {
  const up = result.toUpperCase()
  if (up === 'SUCCESS' || up === 'OK')
    return 'success'
  if (up === 'FAILURE' || up === 'FAIL' || up === 'ERROR')
    return 'error'
  return 'warning'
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
    title: L.value.occurredAt,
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
    render: row =>
      h(
        NTag,
        { size: 'small', type: 'info', bordered: false },
        {
          default: () => row.eventType,
        },
      ),
  },
  {
    title: L.value.action,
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
    title: L.value.result,
    key: 'result',
    width: 105,
    render: row =>
      h(
        NTag,
        {
          size: 'small',
          type: resultTagType(row.result),
          bordered: false,
        },
        {
          default: () => formatResultLabel(row.result),
        },
      ),
  },
  {
    title: L.value.clientApp,
    key: 'clientApp',
    width: 115,
    render: row => row.clientApp || '-',
  },
  {
    title: L.value.eventId,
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
        v-model:value="query.operatorId"
        :placeholder="L.operatorIdPlaceholder"
        clearable
        style="width: 150px"
      />
      <NSelect
        v-model:value="query.eventType"
        :options="eventTypeOptions"
        :placeholder="t('log.eventType')"
        clearable
        filterable
        tag
        style="width: 150px"
      />
      <NInput
        v-model:value="query.actionCode"
        :placeholder="t('log.actionCode')"
        clearable
        style="width: 170px"
      />
      <NInput
        v-model:value="query.pagePathFilter"
        :placeholder="t('log.pagePath')"
        clearable
        style="width: 170px"
      />
      <NInput
        v-model:value="query.traceId"
        :placeholder="L.traceOrSessionPlaceholder"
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
      :title="t('log.actionTitle')"
      :columns="columns"
      :data="displayedRows"
      :loading="loading"
      :row-key="(row: ActionLogSummary) => row.id"
      :page-num="pageNum"
      :page-size="pageSize"
      :total-count="totalCount"
      :scroll-x="1320"
      @page-change="handlePageChange"
      @refresh="loadList"
    />

    <NDrawer v-model:show="detailOpen" :width="640">
      <NDrawerContent :title="L.detailTitle" closable>
        <NSpin :show="detailLoading">
          <div v-if="detailData" class="flex flex-col gap-4">
            <NAlert
              v-if="detailData.failureReason"
              type="warning"
              :bordered="false"
              :title="t('log.failureReason')"
            >
              {{ detailData.failureReason }}
            </NAlert>

            <NDescriptions
              bordered
              :column="1"
              label-placement="left"
              :label-style="{ width: '145px' }"
            >
              <NDescriptionsItem :label="L.logId">
                <code class="text-xs">{{ detailData.action.id }}</code>
              </NDescriptionsItem>
              <NDescriptionsItem :label="L.eventId">
                <code class="text-xs break-all">{{ detailData.action.eventId }}</code>
              </NDescriptionsItem>
              <NDescriptionsItem :label="L.occurredAt">
                {{ formatDateTime(detailData.action.occurredAt) }}
              </NDescriptionsItem>
              <NDescriptionsItem :label="L.receivedAt">
                {{ formatDateTime(detailData.action.receivedAt) }}
              </NDescriptionsItem>
              <NDescriptionsItem :label="t('log.operator')">
                {{
                  detailData.action.operatorName
                    ? `${detailData.action.operatorName} (${detailData.action.operatorId})`
                    : detailData.action.operatorId
                }}
              </NDescriptionsItem>
              <NDescriptionsItem :label="L.eventAndAction">
                <div class="flex items-center gap-2 flex-wrap">
                  <NTag size="small" type="info" :bordered="false">
                    {{ detailData.action.eventType }}
                  </NTag>
                  <span class="font-medium">{{ detailData.action.actionName }}</span>
                  <code class="text-xs opacity-75">
                    {{ detailData.action.actionCode }}
                  </code>
                </div>
              </NDescriptionsItem>
              <NDescriptionsItem :label="L.result">
                <NTag
                  size="small"
                  :type="resultTagType(detailData.action.result)"
                  :bordered="false"
                >
                  {{ formatResultLabel(detailData.action.result) }}
                </NTag>
              </NDescriptionsItem>
              <NDescriptionsItem :label="L.page">
                <span class="text-xs">
                  {{ detailData.pageName ? `${detailData.pageName} — ` : "" }}
                  <code>{{ detailData.action.pagePath || "-" }}</code>
                </span>
              </NDescriptionsItem>
              <NDescriptionsItem :label="L.targetId">
                <code class="text-xs">{{ detailData.action.targetId || "-" }}</code>
              </NDescriptionsItem>
              <NDescriptionsItem :label="L.clientAppAndIp">
                <span class="text-xs">
                  {{ detailData.action.clientApp || "-" }}
                  <template v-if="detailData.clientIp">
                    / <code>{{ detailData.clientIp }}</code>
                  </template>
                </span>
              </NDescriptionsItem>
              <NDescriptionsItem :label="t('log.traceId')">
                <code class="text-xs break-all">
                  {{ detailData.action.traceId || "-" }}
                </code>
              </NDescriptionsItem>
              <NDescriptionsItem :label="L.operationId">
                <code class="text-xs break-all">
                  {{ detailData.operationId || "-" }}
                </code>
              </NDescriptionsItem>
            </NDescriptions>

            <div class="flex flex-col gap-2">
              <div class="text-sm font-semibold">
                {{ t("log.detailJson") }}
              </div>
              <pre
                v-if="formattedDetailJson"
                class="m-0 p-3 rounded text-xs leading-relaxed overflow-auto max-h-360px bg-fill border border-line whitespace-pre-wrap break-words"
              >{{ formattedDetailJson }}</pre>
              <div v-else class="text-xs text-text-3">
                {{ L.noDetailPayload }}
              </div>
            </div>
          </div>
        </NSpin>
      </NDrawerContent>
    </NDrawer>
  </div>
</template>
