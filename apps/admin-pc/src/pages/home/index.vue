<script setup lang="ts">
import {
  computed,
  h,
  nextTick,
  onBeforeUnmount,
  onMounted,
  ref,
  watch,
} from 'vue'
import { useRouter } from 'vue-router'
import { useI18n } from 'vue-i18n'
import { useResizeObserver } from '@vueuse/core'
import * as echarts from 'echarts/core'
import { BarChart, PieChart } from 'echarts/charts'
import type { BarSeriesOption, PieSeriesOption } from 'echarts/charts'
import {
  GridComponent,

  LegendComponent,

  TooltipComponent,

} from 'echarts/components'
import type { GridComponentOption, LegendComponentOption, TooltipComponentOption } from 'echarts/components'
import { CanvasRenderer } from 'echarts/renderers'
import {

  NButton,
  NCard,
  NDataTable,
  NEmpty,
  NGi,
  NGrid,
  NSpace,
  NSpin,
  NStatistic,
  NTag,
} from 'naive-ui'
import type { DataTableColumns } from 'naive-ui'
import type {
  NavMenuItem,
  OpLogSummary,
  SysJobItem,
  SystemInfoResp,
} from '@ciallo-admin/api-client'
import {
  formatDateTime,
  formatDuration,
  normalizePath,
  parseTotalCount,
} from '@web/common'
import { api } from '@/api/client'
import { resolveMenuLabel } from '@/locales'
import { useAppStore } from '@/stores/app'
import { useAuthStore } from '@/stores/auth'
import DynamicIcon from '@/components/DynamicIcon.vue'

echarts.use([
  BarChart,
  PieChart,
  GridComponent,
  LegendComponent,
  TooltipComponent,
  CanvasRenderer,
])

type DashboardChartOption = echarts.ComposeOption<
  | BarSeriesOption
  | PieSeriesOption
  | GridComponentOption
  | LegendComponentOption
  | TooltipComponentOption
>

interface ReadyzCheck {
  name: string
  status: string
}

const router = useRouter()
const authStore = useAuthStore()
const appStore = useAppStore()
const { t, locale } = useI18n()

const L = computed(() =>
  locale.value === 'zh-CN'
    ? {
        serverTime: '服务器时间',
        readyzChecking: '探针检查中',
        kpiUsersDesc: 'RBAC 用户账号与角色绑定',
        kpiJobsDesc: '近期任务中已启用 {count} 个',
        kpiOpLogsDesc: '写操作全链路审计记录',
        kpiPermsDesc: '权限版本 Revision: {rev}',
        allPerms: '全部权限',
        opTime: '操作时间',
        opAction: '操作行为',
        opCount: '操作次数',
        jobCount: '任务数',
        noChartData: '暂无统计数据',
        noJobs: '暂无定时任务',
      }
    : {
        serverTime: 'Server Time',
        readyzChecking: 'Checking',
        kpiUsersDesc: 'RBAC identities & role bindings',
        kpiJobsDesc: '{count} active in loaded jobs',
        kpiOpLogsDesc: 'Append-only mutating endpoint trail',
        kpiPermsDesc: 'RBAC Revision: {rev}',
        allPerms: 'ALL',
        opTime: 'Time',
        opAction: 'Action',
        opCount: 'Requests',
        jobCount: 'Jobs',
        noChartData: 'No chart data available',
        noJobs: 'No scheduled jobs',
      },
)

const loading = ref(false)
const systemInfo = ref<SystemInfoResp | null>(null)
const readyOk = ref<boolean | null>(null)
const readyChecks = ref<ReadyzCheck[]>([])
const userTotal = ref<number | null>(null)
const jobTotal = ref<number | null>(null)
const enabledJobCount = ref<number>(0)
const pausedJobCount = ref<number>(0)
const opLogTotal = ref<number | null>(null)
const recentOps = ref<OpLogSummary[]>([])
const recentJobs = ref<SysJobItem[]>([])

// Dark mode tracking (supports both useAppStore and html.dark class)
const domDark = ref<boolean>(
  typeof document !== 'undefined' && document.documentElement.classList.contains('dark'),
)
const isDark = computed(() => appStore.themeMode === 'dark' || domDark.value)

let htmlObserver: MutationObserver | null = null

function parseReadyzPayload(payload: unknown): { ok: boolean, checks: ReadyzCheck[] } {
  if (typeof payload !== 'object' || payload === null) {
    return { ok: true, checks: [] }
  }
  const obj = payload as Record<string, unknown>
  const statusStr = typeof obj.status === 'string'
    ? obj.status.toUpperCase()
    : 'OK'
  const checks: ReadyzCheck[] = []
  // ciallo-actuator returns `components`; fallback to `checks` for compatibility
  const rawMap
    = typeof obj.components === 'object' && obj.components !== null
      ? (obj.components as Record<string, unknown>)
      : typeof obj.checks === 'object' && obj.checks !== null
        ? (obj.checks as Record<string, unknown>)
        : null
  if (rawMap) {
    for (const [name, value] of Object.entries(rawMap)) {
      if (typeof value === 'string') {
        checks.push({ name, status: value })
      }
      else if (typeof value === 'object' && value !== null) {
        const rec = value as Record<string, unknown>
        checks.push({
          name,
          status: typeof rec.status === 'string'
            ? rec.status
            : 'UP',
        })
      }
    }
  }
  return { ok: statusStr === 'OK' || statusStr === 'UP' || statusStr === 'READY', checks }
}

async function loadDashboard(): Promise<void> {
  loading.value = true
  try {
    const [infoRes, readyRes, usersRes, jobsRes, opLogsRes] = await Promise.all([
      api.safe.systemInfo.get({
        meta: { silent: true },
      }),
      api.safe.getReadyz({
        meta: { silent: true },
      }),
      authStore.hasPerm('system:user:query')
        ? api.safe.systemUser.page(
            {
              query: { pageNum: 1, pageSize: 5 },
            },
            {
              meta: { silent: true },
            },
          )
        : Promise.resolve(null),
      authStore.hasPerm('system:job:query')
        ? api.safe.systemJob.page(
            {
              query: { pageNum: 1, pageSize: 50 },
            },
            {
              meta: { silent: true },
            },
          )
        : Promise.resolve(null),
      authStore.hasPerm('system:operateLog:query')
        ? api.safe.systemLog.opPage(
            {
              query: { pageNum: 1, pageSize: 30 },
            },
            {
              meta: { silent: true },
            },
          )
        : Promise.resolve(null),
    ])

    if (infoRes.ok) {
      systemInfo.value = infoRes.data
    }
    if (readyRes.ok) {
      const parsed = parseReadyzPayload(readyRes.data)
      readyOk.value = parsed.ok
      readyChecks.value = parsed.checks
    }
    else {
      readyOk.value = false
      readyChecks.value = []
    }
    if (usersRes?.ok) {
      userTotal.value = parseTotalCount(usersRes.data.totalCount)
    }
    if (jobsRes?.ok) {
      jobTotal.value = parseTotalCount(jobsRes.data.totalCount)
      recentJobs.value = jobsRes.data.records
      enabledJobCount.value = jobsRes.data.records.filter(j => j.status === 1).length
      pausedJobCount.value = jobsRes.data.records.filter(j => j.status !== 1).length
    }
    if (opLogsRes?.ok) {
      opLogTotal.value = parseTotalCount(opLogsRes.data.totalCount)
      recentOps.value = opLogsRes.data.records
    }
  }
  finally {
    loading.value = false
    await nextTick()
    renderAllCharts()
  }
}

const quickLinks = computed(() => {
  const result: Array<{ path: string, label: string, icon?: string }> = []
  const walk = (nodes: readonly NavMenuItem[]): void => {
    for (const node of nodes) {
      if (
        node.menuType === 'MENU'
        && node.visible !== 0
        && node.isExternal !== 1
        && node.routePath
      ) {
        const path = normalizePath(node.routePath)
        if (path !== '/home') {
          result.push({
            path,
            label: resolveMenuLabel(path, node.label, t),
            icon: node.icon,
          })
        }
      }
      if (node.children && node.children.length > 0) {
        walk(node.children)
      }
    }
  }
  walk(authStore.navMenus)
  return result.slice(0, 8)
})

const opColumns = computed<DataTableColumns<OpLogSummary>>(() => [
  {
    title: L.value.opTime,
    key: 'operateAt',
    width: 168,
    render: row => formatDateTime(row.operateAt),
  },
  {
    title: t('log.operator'),
    key: 'operatorName',
    width: 120,
    render: row => row.operatorNickname || row.operatorName || '-',
  },
  {
    title: t('log.module'),
    key: 'module',
    width: 120,
  },
  {
    title: L.value.opAction,
    key: 'title',
    ellipsis: { tooltip: true },
  },
  {
    title: t('log.duration'),
    key: 'durationMs',
    width: 96,
    render: row => formatDuration(row.durationMs),
  },
  {
    title: t('common.status'),
    key: 'status',
    width: 96,
    render: row =>
      h(
        NTag,
        {
          size: 'small',
          bordered: false,
          type: row.status === 'SUCCESS'
            ? 'success'
            : 'error',
        },
        () => (row.status === 'SUCCESS'
          ? t('common.success')
          : t('common.failure')),
      ),
  },
])

// --- ECharts 6 Instances ---
const opStatusChartRef = ref<HTMLElement | null>(null)
const opMethodChartRef = ref<HTMLElement | null>(null)
const jobStatusChartRef = ref<HTMLElement | null>(null)

let opStatusChart: echarts.ECharts | null = null
let opMethodChart: echarts.ECharts | null = null
let jobStatusChart: echarts.ECharts | null = null

function chartPalette() {
  const dark = isDark.value
  return {
    textPrimary: dark ? '#e5e7eb' : '#1f2937',
    textMuted: dark ? '#9ca3af' : '#6b7280',
    splitLine: dark ? 'rgba(255, 255, 255, 0.08)' : 'rgba(15, 23, 42, 0.08)',
    tooltipBg: dark ? '#242429' : '#ffffff',
    tooltipBorder: dark ? '#3f3f46' : '#e5e7eb',
    borderRing: dark ? '#18181c' : '#ffffff',
  }
}

function ensureChart(
  el: HTMLElement | null,
  current: echarts.ECharts | null,
): echarts.ECharts | null {
  if (!el)
    return null
  if (current && !current.isDisposed())
    return current
  return echarts.init(el)
}

function renderOpStatusChart(): void {
  if (!opStatusChartRef.value)
    return
  opStatusChart = ensureChart(opStatusChartRef.value, opStatusChart)
  if (!opStatusChart)
    return
  const pal = chartPalette()
  const successCount = recentOps.value.filter(o => o.status === 'SUCCESS').length
  const failCount = recentOps.value.length - successCount

  const option: DashboardChartOption = {
    backgroundColor: 'transparent',
    tooltip: {
      trigger: 'item',
      backgroundColor: pal.tooltipBg,
      borderColor: pal.tooltipBorder,
      textStyle: { color: pal.textPrimary },
      formatter: '{b}: {c} ({d}%)',
    },
    legend: {
      bottom: 0,
      textStyle: { color: pal.textMuted, fontSize: 12 },
    },
    series: [
      {
        name: t('dashboard.chartOpStatusTitle'),
        type: 'pie',
        radius: ['48%', '74%'],
        center: ['50%', '44%'],
        avoidLabelOverlap: true,
        itemStyle: {
          borderRadius: 6,
          borderColor: pal.borderRing,
          borderWidth: 2,
        },
        label: {
          show: true,
          formatter: '{c}',
          color: pal.textPrimary,
          fontSize: 12,
        },
        data: [
          {
            value: successCount,
            name: t('common.success'),
            itemStyle: { color: '#18a058' },
          },
          {
            value: failCount,
            name: t('common.failure'),
            itemStyle: { color: '#d03050' },
          },
        ],
      },
    ],
  }
  opStatusChart.setOption(option, true)
}

function renderOpMethodChart(): void {
  if (!opMethodChartRef.value)
    return
  opMethodChart = ensureChart(opMethodChartRef.value, opMethodChart)
  if (!opMethodChart)
    return
  const pal = chartPalette()

  const methodOrder = [
    'POST',
    'PUT',
    'PATCH',
    'DELETE',
    'GET',
  ]
  const counts = new Map<string, number>()
  for (const m of methodOrder) counts.set(m, 0)
  for (const op of recentOps.value) {
    const key = (op.requestMethod || 'OTHER').toUpperCase()
    counts.set(key, (counts.get(key) ?? 0) + 1)
  }
  const labels = Array.from(counts.keys()).filter(
    k => (counts.get(k) ?? 0) > 0 || methodOrder.includes(k),
  )
  const colorMap: Record<string, string> = {
    POST: '#2080f0',
    PUT: '#f0a020',
    PATCH: '#8a2be2',
    DELETE: '#d03050',
    GET: '#18a058',
  }

  const option: DashboardChartOption = {
    backgroundColor: 'transparent',
    tooltip: {
      trigger: 'axis',
      axisPointer: { type: 'shadow' },
      backgroundColor: pal.tooltipBg,
      borderColor: pal.tooltipBorder,
      textStyle: { color: pal.textPrimary },
    },
    grid: {
      left: 36,
      right: 16,
      top: 18,
      bottom: 28,
    },
    xAxis: {
      type: 'category',
      data: labels,
      axisLine: {
        lineStyle: { color: pal.splitLine },
      },
      axisLabel: { color: pal.textMuted, fontSize: 12 },
    },
    yAxis: {
      type: 'value',
      minInterval: 1,
      splitLine: {
        lineStyle: { color: pal.splitLine },
      },
      axisLabel: { color: pal.textMuted, fontSize: 12 },
    },
    series: [
      {
        name: L.value.opCount,
        type: 'bar',
        barMaxWidth: 32,
        data: labels.map(m => ({
          value: counts.get(m) ?? 0,
          itemStyle: {
            color: colorMap[m] ?? '#2080f0',
            borderRadius: [6, 6, 0, 0],
          },
        })),
      },
    ],
  }
  opMethodChart.setOption(option, true)
}

function renderJobStatusChart(): void {
  if (!jobStatusChartRef.value)
    return
  jobStatusChart = ensureChart(jobStatusChartRef.value, jobStatusChart)
  if (!jobStatusChart)
    return
  const pal = chartPalette()

  const option: DashboardChartOption = {
    backgroundColor: 'transparent',
    tooltip: {
      trigger: 'item',
      backgroundColor: pal.tooltipBg,
      borderColor: pal.tooltipBorder,
      textStyle: { color: pal.textPrimary },
      formatter: '{b}: {c} ({d}%)',
    },
    legend: {
      bottom: 0,
      textStyle: { color: pal.textMuted, fontSize: 12 },
    },
    series: [
      {
        name: L.value.jobCount,
        type: 'pie',
        radius: ['48%', '74%'],
        center: ['50%', '44%'],
        avoidLabelOverlap: true,
        itemStyle: {
          borderRadius: 6,
          borderColor: pal.borderRing,
          borderWidth: 2,
        },
        label: {
          show: true,
          formatter: '{c}',
          color: pal.textPrimary,
          fontSize: 12,
        },
        data: [
          {
            value: enabledJobCount.value,
            name: t('common.enabled'),
            itemStyle: { color: '#18a058' },
          },
          {
            value: pausedJobCount.value,
            name: t('common.paused'),
            itemStyle: { color: '#f0a020' },
          },
        ],
      },
    ],
  }
  jobStatusChart.setOption(option, true)
}

function renderAllCharts(): void {
  renderOpStatusChart()
  renderOpMethodChart()
  renderJobStatusChart()
}

useResizeObserver(opStatusChartRef, () => {
  opStatusChart?.resize()
})
useResizeObserver(opMethodChartRef, () => {
  opMethodChart?.resize()
})
useResizeObserver(jobStatusChartRef, () => {
  jobStatusChart?.resize()
})

watch([isDark, locale], () => {
  void nextTick(() => {
    renderAllCharts()
  })
})

onMounted(() => {
  if (typeof document !== 'undefined' && typeof MutationObserver !== 'undefined') {
    htmlObserver = new MutationObserver(() => {
      domDark.value = document.documentElement.classList.contains('dark')
    })
    htmlObserver.observe(document.documentElement, {
      attributes: true,
      attributeFilter: ['class'],
    })
  }
  void loadDashboard()
})

onBeforeUnmount(() => {
  htmlObserver?.disconnect()
  htmlObserver = null
  opStatusChart?.dispose()
  opMethodChart?.dispose()
  jobStatusChart?.dispose()
  opStatusChart = null
  opMethodChart = null
  jobStatusChart = null
})
</script>

<template>
  <div class="flex flex-col gap-4">
    <!-- Welcome Banner + Live /readyz Health Components -->
    <NCard :bordered="false" class="shadow-sm">
      <div class="flex items-center justify-between flex-wrap gap-4">
        <div>
          <h2 class="text-lg font-semibold m-0">
            {{ t("dashboard.welcomeTitle", { name: authStore.displayName }) }}
          </h2>
          <div class="text-sm text-[var(--ca-text-muted)] mt-1 flex flex-wrap items-center gap-2">
            <span v-if="systemInfo">
              {{ systemInfo.appName }} · {{ t("dashboard.runtimeInfo") }}:
              <strong>{{ systemInfo.runtimeTarget }}</strong> · {{ t("dashboard.dbDialect") }}:
              <strong>{{ systemInfo.dbDialect }}</strong> · {{ L.serverTime }}:
              {{ formatDateTime(systemInfo.serverTimeMs) }}
            </span>
            <span v-else>{{ t("dashboard.welcomeSubtitle") }}</span>
          </div>
        </div>

        <NSpace align="center">
          <NTag
            :type="readyOk === true ? 'success' : readyOk === false ? 'error' : 'default'"
            :bordered="false"
          >
            {{ t("dashboard.healthStatus") }}:
            {{
              readyOk === true
                ? t("dashboard.healthUp")
                : readyOk === false
                  ? t("dashboard.healthDown")
                  : L.readyzChecking
            }}
          </NTag>
          <NTag
            v-for="chk in readyChecks"
            :key="chk.name"
            size="small"
            :bordered="false"
            :type="
              chk.status.toUpperCase() === 'UP' || chk.status.toUpperCase() === 'OK'
                ? 'success'
                : 'warning'
            "
          >
            {{ chk.name }}: {{ chk.status }}
          </NTag>
          <NButton size="small" :loading="loading" @click="loadDashboard">
            <template #icon>
              <DynamicIcon name="i-tabler-refresh" :size="15" />
            </template>
            {{ t("dashboard.refreshAll") }}
          </NButton>
        </NSpace>
      </div>
    </NCard>

    <!-- KPI Cards -->
    <NSpin :show="loading">
      <NGrid cols="1 s:2 l:4" responsive="screen" :x-gap="16" :y-gap="16">
        <NGi>
          <NCard :bordered="false" class="shadow-sm">
            <NStatistic :label="t('dashboard.kpiUsers')" :value="userTotal ?? '-'" />
            <div class="text-sm text-[var(--ca-text-muted)] mt-2">
              {{ L.kpiUsersDesc }}
            </div>
          </NCard>
        </NGi>
        <NGi>
          <NCard :bordered="false" class="shadow-sm">
            <NStatistic :label="t('dashboard.kpiJobs')" :value="jobTotal ?? '-'" />
            <div class="text-sm text-[var(--ca-text-muted)] mt-2">
              {{ t("dashboard.kpiJobsEnabled", { count: enabledJobCount }) }}
            </div>
          </NCard>
        </NGi>
        <NGi>
          <NCard :bordered="false" class="shadow-sm">
            <NStatistic :label="t('dashboard.kpiOpLogs')" :value="opLogTotal ?? '-'" />
            <div class="text-sm text-[var(--ca-text-muted)] mt-2">
              {{ L.kpiOpLogsDesc }}
            </div>
          </NCard>
        </NGi>
        <NGi>
          <NCard :bordered="false" class="shadow-sm">
            <NStatistic
              :label="t('dashboard.kpiPermissions')"
              :value="authStore.isSuperAdmin ? L.allPerms : authStore.permissions.length"
            />
            <div class="text-sm text-[var(--ca-text-muted)] mt-2">
              {{ L.kpiPermsDesc.replace("{rev}", String(authStore.revision)) }}
            </div>
          </NCard>
        </NGi>
      </NGrid>
    </NSpin>

    <!-- ECharts 6 Analytics Row -->
    <NGrid cols="1 l:3" responsive="screen" :x-gap="16" :y-gap="16">
      <NGi>
        <NCard :title="t('dashboard.chartOpStatusTitle')" :bordered="false" class="shadow-sm">
          <div
            v-show="recentOps.length > 0"
            ref="opStatusChartRef"
            class="w-full h-220px"
          />
          <NEmpty
            v-if="!loading && recentOps.length === 0"
            :description="L.noChartData"
            class="py-10"
          />
        </NCard>
      </NGi>

      <NGi>
        <NCard :title="t('dashboard.chartOpMethodTitle')" :bordered="false" class="shadow-sm">
          <div
            v-show="recentOps.length > 0"
            ref="opMethodChartRef"
            class="w-full h-220px"
          />
          <NEmpty
            v-if="!loading && recentOps.length === 0"
            :description="L.noChartData"
            class="py-10"
          />
        </NCard>
      </NGi>

      <NGi>
        <NCard :title="t('dashboard.chartJobStatusTitle')" :bordered="false" class="shadow-sm">
          <div
            v-show="recentJobs.length > 0"
            ref="jobStatusChartRef"
            class="w-full h-220px"
          />
          <NEmpty
            v-if="!loading && recentJobs.length === 0"
            :description="L.noChartData"
            class="py-10"
          />
        </NCard>
      </NGi>
    </NGrid>

    <!-- Recent Operations Table + Quick Navigation & Jobs -->
    <NGrid cols="1 l:3" responsive="screen" :x-gap="16" :y-gap="16">
      <NGi span="1 l:2">
        <NCard :title="t('dashboard.recentOpsTitle')" :bordered="false" class="shadow-sm">
          <template #header-extra>
            <NButton
              v-if="authStore.hasPerm('system:operateLog:query')"
              text
              type="primary"
              size="small"
              @click="router.push('/system/log-center/operation')"
            >
              {{ t("dashboard.viewAll") }}
            </NButton>
          </template>
          <NDataTable
            :columns="opColumns"
            :data="recentOps.slice(0, 8)"
            :loading="loading"
            :bordered="false"
            size="small"
            :pagination="false"
          />
        </NCard>
      </NGi>

      <NGi>
        <NCard :title="t('dashboard.quickLinksTitle')" :bordered="false" class="shadow-sm">
          <div class="grid grid-cols-2 gap-2.5">
            <button
              v-for="link in quickLinks"
              :key="link.path"
              type="button"
              class="flex items-center gap-2 p-3 rounded-lg border border-[var(--ca-border-color)] bg-transparent text-left text-sm text-[var(--ca-text-primary)] hover:border-blue-500 hover:text-blue-600 transition-colors cursor-pointer"
              @click="router.push(link.path)"
            >
              <DynamicIcon :name="link.icon" :size="18" class="text-blue-600 shrink-0" />
              <span class="truncate">{{ link.label }}</span>
            </button>
          </div>
          <div
            v-if="recentJobs.length > 0"
            class="mt-4 pt-4 border-t border-[var(--ca-border-color)]"
          >
            <div class="flex items-center justify-between mb-2">
              <span class="text-sm font-medium text-[var(--ca-text-muted)]">
                {{ t("dashboard.recentJobsTitle") }}
              </span>
              <NButton
                v-if="authStore.hasPerm('system:job:query')"
                text
                type="primary"
                size="small"
                @click="router.push('/system/job')"
              >
                {{ t("dashboard.viewAll") }}
              </NButton>
            </div>
            <div class="flex flex-col gap-2">
              <div
                v-for="job in recentJobs.slice(0, 4)"
                :key="job.id"
                class="flex items-center justify-between text-sm gap-2"
              >
                <span class="truncate">{{ job.jobName }}</span>
                <NTag
                  size="small"
                  :bordered="false"
                  :type="job.status === 1 ? 'success' : 'warning'"
                >
                  {{ job.cronExpr }}
                </NTag>
              </div>
            </div>
          </div>
        </NCard>
      </NGi>
    </NGrid>
  </div>
</template>
