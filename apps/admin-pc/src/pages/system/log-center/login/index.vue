<script setup lang="ts">
import { computed, h, onMounted, reactive, ref } from 'vue'
import { useI18n } from 'vue-i18n'
import {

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
import type { LoginLogItem } from '@ciallo-admin/api-client'
import { formatDateTime, formatDuration } from '@web/common'
import { api } from '@/api/client'
import DataTable from '@/components/DataTable.vue'
import QueryBar from '@/components/QueryBar.vue'

const { t, locale } = useI18n()

const L = computed(() =>
  locale.value === 'zh-CN'
    ? {
        loginTime: '登录时间',
        loginMethod: '登录方式',
        detailTitle: '登录日志详情',
        logId: '日志 ID',
        attemptedUser: '尝试登录账号',
        errorCode: '错误码',
        clientApp: '客户端应用',
      }
    : {
        loginTime: 'Login Time',
        loginMethod: 'Login Method',
        detailTitle: 'Login Audit Detail',
        logId: 'Log ID',
        attemptedUser: 'Attempted User',
        errorCode: 'Error Code',
        clientApp: 'Client App',
      },
)

const loading = ref(false)
const rows = ref<LoginLogItem[]>([])
const pageNum = ref(1)
const pageSize = ref(20)
const totalCount = ref<string | number>('0')

const query = reactive<{
  attemptedUsername: string
  status: string | null
  ipFilter: string
  traceId: string
  timeRange: [number, number] | null
}>({
  attemptedUsername: '',
  status: null,
  ipFilter: '',
  traceId: '',
  timeRange: null,
})

const statusOptions = computed<SelectOption[]>(() => [
  { label: `${t('common.success')} (SUCCESS)`, value: 'SUCCESS' },
  { label: `${t('common.failure')} (FAILURE)`, value: 'FAILURE' },
])

const detailOpen = ref(false)
const detailLoading = ref(false)
const detailItem = ref<LoginLogItem | null>(null)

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

function handleSearch(): void {
  pageNum.value = 1
  void loadList()
}

function handleReset(): void {
  query.attemptedUsername = ''
  query.status = null
  query.ipFilter = ''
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

async function openDetail(row: LoginLogItem): Promise<void> {
  detailItem.value = row
  detailOpen.value = true
  detailLoading.value = true
  try {
    detailItem.value = await api.systemLog.loginGet({
      params: { id: row.id },
    })
  }
  finally {
    detailLoading.value = false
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

const columns = computed<DataTableColumns<LoginLogItem>>(() => [
  {
    title: L.value.loginTime,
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
    title: L.value.loginMethod,
    key: 'loginMethod',
    width: 110,
    render: row =>
      h(
        NTag,
        { size: 'small', type: 'info', bordered: false },
        {
          default: () => row.loginMethod,
        },
      ),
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
        v-model:value="query.attemptedUsername"
        :placeholder="t('layout.username')"
        clearable
        style="width: 180px"
      />
      <NSelect
        v-model:value="query.status"
        :options="statusOptions"
        :placeholder="t('common.status')"
        clearable
        style="width: 160px"
      />
      <NInput
        v-model:value="query.ipFilter"
        :placeholder="t('log.clientIp')"
        clearable
        style="width: 160px"
      />
      <NInput
        v-model:value="query.traceId"
        :placeholder="t('log.traceId')"
        clearable
        style="width: 200px"
      />
      <NDatePicker
        v-model:value="query.timeRange"
        type="datetimerange"
        clearable
        style="width: 340px"
      />
    </QueryBar>

    <DataTable
      :title="t('log.loginTitle')"
      :columns="columns"
      :data="displayedRows"
      :loading="loading"
      :row-key="(row: LoginLogItem) => row.id"
      :page-num="pageNum"
      :page-size="pageSize"
      :total-count="totalCount"
      :scroll-x="1280"
      @page-change="handlePageChange"
      @refresh="loadList"
    />

    <NDrawer v-model:show="detailOpen" :width="560">
      <NDrawerContent :title="L.detailTitle" closable>
        <NSpin :show="detailLoading">
          <NDescriptions
            v-if="detailItem"
            bordered
            :column="1"
            label-placement="left"
            :label-style="{ width: '140px' }"
          >
            <NDescriptionsItem :label="L.logId">
              <code class="text-xs">{{ detailItem.id }}</code>
            </NDescriptionsItem>
            <NDescriptionsItem :label="L.loginTime">
              {{ formatDateTime(detailItem.loginAt) }}
            </NDescriptionsItem>
            <NDescriptionsItem :label="t('common.status')">
              <NTag
                size="small"
                :type="isSuccess(detailItem.status) ? 'success' : 'error'"
                :bordered="false"
              >
                {{ formatStatusLabel(detailItem.status) }}
              </NTag>
            </NDescriptionsItem>
            <NDescriptionsItem :label="L.attemptedUser">
              {{ detailItem.attemptedUsername || "-" }}
            </NDescriptionsItem>
            <NDescriptionsItem :label="t('log.operator')">
              {{
                detailItem.operatorNickname
                  || detailItem.operatorName
                  || detailItem.operatorId
                  || "-"
              }}
            </NDescriptionsItem>
            <NDescriptionsItem :label="L.loginMethod">
              {{ detailItem.loginMethod }}
            </NDescriptionsItem>
            <NDescriptionsItem :label="t('log.failureReason')">
              {{ detailItem.failureReason || "-" }}
            </NDescriptionsItem>
            <NDescriptionsItem :label="L.errorCode">
              {{ detailItem.errorCode || "-" }}
            </NDescriptionsItem>
            <NDescriptionsItem :label="t('log.duration')">
              {{ formatDuration(detailItem.durationMs) }}
            </NDescriptionsItem>
            <NDescriptionsItem :label="t('log.clientIp')">
              <code>{{ detailItem.clientIp || "-" }}</code>
            </NDescriptionsItem>
            <NDescriptionsItem :label="L.clientApp">
              {{ detailItem.clientApp || detailItem.applicationName }}
            </NDescriptionsItem>
            <NDescriptionsItem :label="t('log.traceId')">
              <code class="text-xs break-all">{{ detailItem.traceId || "-" }}</code>
            </NDescriptionsItem>
            <NDescriptionsItem :label="t('log.userAgent')">
              <span class="break-all text-xs">{{ detailItem.userAgent || "-" }}</span>
            </NDescriptionsItem>
          </NDescriptions>
        </NSpin>
      </NDrawerContent>
    </NDrawer>
  </div>
</template>
