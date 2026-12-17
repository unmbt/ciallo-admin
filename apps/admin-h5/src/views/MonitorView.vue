<script setup lang="ts">
import { onMounted, ref, watch } from 'vue'
import { useRoute } from 'vue-router'
import { showConfirmDialog, showSuccessToast } from 'vant'
import type {
  CronPreviewResp,
  LoginLogItem,
  OpLogDetail,
  OpLogSummary,
  SysJobItem,
  SysJobLogItem,
} from '@ciallo-admin/api-client'
import { formatDateTime, formatDuration, parseTotalCount } from '@web/common'
import { api } from '../api/client'
import { useAuthStore } from '../stores/auth'

const route = useRoute()
const authStore = useAuthStore()

type MonitorTab = 'jobs' | 'oplogs' | 'loginlogs'
const activeTab = ref<MonitorTab>('jobs')

// ---------------- Scheduled Jobs ----------------
const jobs = ref<SysJobItem[]>([])
const jobLoading = ref<boolean>(false)
const jobRefreshing = ref<boolean>(false)

const cronPopupOpen = ref<boolean>(false)
const cronJob = ref<SysJobItem | null>(null)
const cronPreview = ref<CronPreviewResp | null>(null)
const cronLoading = ref<boolean>(false)

const jobLogsPopupOpen = ref<boolean>(false)
const jobLogsTarget = ref<SysJobItem | null>(null)
const jobLogs = ref<SysJobLogItem[]>([])
const jobLogsLoading = ref<boolean>(false)

async function loadJobs(): Promise<void> {
  if (!authStore.hasPerm('system:job:query'))
    return
  jobLoading.value = true
  try {
    const res = await api.systemJob.page({
      query: { pageNum: 1, pageSize: 50 },
    })
    jobs.value = res.records
  }
  catch {
    jobs.value = []
  }
  finally {
    jobLoading.value = false
    jobRefreshing.value = false
  }
}

async function openCronPreview(job: SysJobItem): Promise<void> {
  cronJob.value = job
  cronPopupOpen.value = true
  cronLoading.value = true
  cronPreview.value = null
  try {
    cronPreview.value = await api.systemJob.previewCron({
      body: {
        cronExpr: job.cronExpr,
        tzOffsetMins: job.tzOffsetMins,
        count: 5,
      },
    })
  }
  finally {
    cronLoading.value = false
  }
}

async function triggerJobNow(job: SysJobItem): Promise<void> {
  try {
    await showConfirmDialog({
      title: 'Run Job Now',
      message: `Trigger "${job.jobName}" (${job.jobCode}) immediately?`,
    })
  }
  catch {
    return
  }
  try {
    const res = await api.systemJob.trigger({
      params: { id: job.id },
    })
    showSuccessToast(res.accepted ? 'Triggered' : 'Skipped')
  }
  catch {
    // Error handled globally.
  }
}

async function openJobLogs(job: SysJobItem): Promise<void> {
  jobLogsTarget.value = job
  jobLogsPopupOpen.value = true
  jobLogsLoading.value = true
  jobLogs.value = []
  try {
    const res = await api.systemJob.logPage({
      query: { pageNum: 1, pageSize: 20, jobCode: job.jobCode },
    })
    jobLogs.value = res.records
  }
  finally {
    jobLogsLoading.value = false
  }
}

// ---------------- Operation Logs ----------------
const opKeyword = ref<string>('')
const opLogs = ref<OpLogSummary[]>([])
const opPage = ref<number>(1)
const opLoading = ref<boolean>(false)
const opFinished = ref<boolean>(false)
const opRefreshing = ref<boolean>(false)
const opDetailOpen = ref<boolean>(false)
const opDetail = ref<OpLogDetail | null>(null)
const opDetailLoading = ref<boolean>(false)

async function loadOpLogs(reset = false): Promise<void> {
  if (!authStore.hasPerm('system:operateLog:query')) {
    opFinished.value = true
    return
  }
  if (reset) {
    opPage.value = 1
    opLogs.value = []
    opFinished.value = false
  }
  opLoading.value = true
  try {
    const kw = opKeyword.value.trim()
    const res = await api.systemLog.opPage({
      query: {
        pageNum: opPage.value,
        pageSize: 15,
        operatorName: kw || undefined,
      },
    })
    opLogs.value = reset
      ? res.records
      : [
          ...opLogs.value,
          ...res.records,
        ]
    const total = parseTotalCount(res.totalCount)
    if (opLogs.value.length >= total || res.records.length === 0) {
      opFinished.value = true
    }
    else {
      opPage.value += 1
    }
  }
  catch {
    opFinished.value = true
  }
  finally {
    opLoading.value = false
    opRefreshing.value = false
  }
}

async function openOpDetail(item: OpLogSummary): Promise<void> {
  opDetailOpen.value = true
  opDetailLoading.value = true
  opDetail.value = null
  try {
    opDetail.value = await api.systemLog.opGet({
      params: { id: item.id },
    })
  }
  finally {
    opDetailLoading.value = false
  }
}

// ---------------- Login Logs ----------------
const loginKeyword = ref<string>('')
const loginLogs = ref<LoginLogItem[]>([])
const loginPage = ref<number>(1)
const loginLoading = ref<boolean>(false)
const loginFinished = ref<boolean>(false)
const loginRefreshing = ref<boolean>(false)

async function loadLoginLogs(reset = false): Promise<void> {
  if (!authStore.hasPerm('system:loginLog:query')) {
    loginFinished.value = true
    return
  }
  if (reset) {
    loginPage.value = 1
    loginLogs.value = []
    loginFinished.value = false
  }
  loginLoading.value = true
  try {
    const kw = loginKeyword.value.trim()
    const res = await api.systemLog.loginPage({
      query: {
        pageNum: loginPage.value,
        pageSize: 15,
        attemptedUsername: kw || undefined,
      },
    })
    loginLogs.value = reset
      ? res.records
      : [
          ...loginLogs.value,
          ...res.records,
        ]
    const total = parseTotalCount(res.totalCount)
    if (loginLogs.value.length >= total || res.records.length === 0) {
      loginFinished.value = true
    }
    else {
      loginPage.value += 1
    }
  }
  catch {
    loginFinished.value = true
  }
  finally {
    loginLoading.value = false
    loginRefreshing.value = false
  }
}

function statusTagType(status: string): 'success' | 'danger' | 'warning' | 'primary' {
  const s = status.toUpperCase()
  if (s === 'SUCCESS' || s === 'SUCCEEDED' || s === 'OK')
    return 'success'
  if (s === 'FAILURE' || s === 'FAILED' || s === 'ERROR')
    return 'danger'
  if (s === 'RUNNING' || s === 'SKIPPED')
    return 'warning'
  return 'primary'
}

function syncTabFromRoute(): void {
  const q = route.query.tab
  if (q === 'jobs' || q === 'oplogs' || q === 'loginlogs') {
    activeTab.value = q
  }
}

watch(activeTab, (tab) => {
  if (tab === 'jobs' && jobs.value.length === 0) {
    void loadJobs()
  }
  else if (tab === 'oplogs' && opLogs.value.length === 0) {
    void loadOpLogs(true)
  }
  else if (tab === 'loginlogs' && loginLogs.value.length === 0) {
    void loadLoginLogs(true)
  }
})

onMounted(() => {
  syncTabFromRoute()
  if (activeTab.value === 'jobs') {
    void loadJobs()
  }
  else if (activeTab.value === 'oplogs') {
    void loadOpLogs(true)
  }
  else {
    void loadLoginLogs(true)
  }
})
</script>

<template>
  <div>
    <van-tabs v-model:active="activeTab" sticky offset-top="46">
      <!-- Scheduled Jobs Tab -->
      <van-tab title="Jobs" name="jobs">
        <div v-if="!authStore.hasPerm('system:job:query')" class="h5-page">
          <van-empty description="Requires system:job:query permission" />
        </div>
        <van-pull-refresh v-else v-model="jobRefreshing" @refresh="loadJobs">
          <div class="h5-page space-y-2.5">
            <van-loading v-if="jobLoading && jobs.length === 0" class="py-10 text-center" />
            <van-empty v-else-if="jobs.length === 0" description="No scheduled jobs" />
            <div v-for="job in jobs" :key="job.id" class="h5-card p-3.5">
              <div class="flex items-start justify-between gap-2">
                <div class="min-w-0">
                  <div class="font-semibold text-sm text-slate-900 truncate">
                    {{ job.jobName }}
                  </div>
                  <div class="text-xs text-slate-500 h5-mono mt-0.5">
                    {{ job.jobCode }} · {{ job.cronExpr }}
                  </div>
                  <div class="text-xs text-slate-400 mt-0.5">
                    Handler: {{ job.handlerKey }}
                  </div>
                </div>
                <van-tag :type="job.status === 1 ? 'success' : 'warning'" plain>
                  {{ job.status === 1 ? "Active" : "Paused" }}
                </van-tag>
              </div>
              <div class="flex gap-2 mt-3 pt-2.5 border-t border-slate-100">
                <van-button
                  size="mini"
                  plain
                  type="primary"
                  icon="calendar-o"
                  @click="openCronPreview(job)"
                >
                  Next 5 Runs
                </van-button>
                <van-button
                  size="mini"
                  plain
                  icon="notes-o"
                  @click="openJobLogs(job)"
                >
                  Logs
                </van-button>
                <van-button
                  v-if="authStore.hasAnyPerm(['system:job:trigger', 'system:job:manage'])"
                  size="mini"
                  type="primary"
                  icon="play-circle-o"
                  @click="triggerJobNow(job)"
                >
                  Run Now
                </van-button>
              </div>
            </div>
          </div>
        </van-pull-refresh>
      </van-tab>

      <!-- Operation Logs Tab -->
      <van-tab title="Op Logs" name="oplogs">
        <div v-if="!authStore.hasPerm('system:operateLog:query')" class="h5-page">
          <van-empty description="Requires system:operateLog:query permission" />
        </div>
        <template v-else>
          <van-search
            v-model="opKeyword"
            placeholder="Filter by operator username"
            show-action
            @search="loadOpLogs(true)"
            @clear="loadOpLogs(true)"
          >
            <template #action>
              <div class="text-blue-600 text-sm" @click="loadOpLogs(true)">
                Filter
              </div>
            </template>
          </van-search>
          <van-pull-refresh v-model="opRefreshing" @refresh="loadOpLogs(true)">
            <div class="h5-page">
              <van-list
                v-model:loading="opLoading"
                :finished="opFinished"
                finished-text="No more operation logs"
                @load="loadOpLogs(false)"
              >
                <div v-if="opLogs.length > 0" class="h5-card">
                  <van-cell
                    v-for="item in opLogs"
                    :key="item.id"
                    :title="item.title || `${item.requestMethod || ''} ${item.requestPath || ''}`"
                    :label="`${item.operatorName || 'system'} · ${formatDuration(Number(item.durationMs))} · ${formatDateTime(Number(item.operateAt))}`"
                    is-link
                    @click="openOpDetail(item)"
                  >
                    <template #value>
                      <van-tag :type="statusTagType(item.status)" plain>
                        {{ item.status }}
                      </van-tag>
                    </template>
                  </van-cell>
                </div>
                <van-empty v-else-if="!opLoading" description="No operation logs" />
              </van-list>
            </div>
          </van-pull-refresh>
        </template>
      </van-tab>

      <!-- Login Logs Tab -->
      <van-tab title="Login Logs" name="loginlogs">
        <div v-if="!authStore.hasPerm('system:loginLog:query')" class="h5-page">
          <van-empty description="Requires system:loginLog:query permission" />
        </div>
        <template v-else>
          <van-search
            v-model="loginKeyword"
            placeholder="Filter by attempted username"
            show-action
            @search="loadLoginLogs(true)"
            @clear="loadLoginLogs(true)"
          >
            <template #action>
              <div class="text-blue-600 text-sm" @click="loadLoginLogs(true)">
                Filter
              </div>
            </template>
          </van-search>
          <van-pull-refresh v-model="loginRefreshing" @refresh="loadLoginLogs(true)">
            <div class="h5-page">
              <van-list
                v-model:loading="loginLoading"
                :finished="loginFinished"
                finished-text="No more login logs"
                @load="loadLoginLogs(false)"
              >
                <div v-if="loginLogs.length > 0" class="h5-card">
                  <van-cell
                    v-for="item in loginLogs"
                    :key="item.id"
                    :title="item.operatorName || item.attemptedUsername || 'unknown'"
                    :label="`${item.clientIp || 'local'} · ${formatDateTime(Number(item.loginAt))}${item.failureReason ? ` · ${item.failureReason}` : ''}`"
                  >
                    <template #value>
                      <van-tag :type="statusTagType(item.status)" plain>
                        {{ item.status }}
                      </van-tag>
                    </template>
                  </van-cell>
                </div>
                <van-empty v-else-if="!loginLoading" description="No login logs" />
              </van-list>
            </div>
          </van-pull-refresh>
        </template>
      </van-tab>
    </van-tabs>

    <!-- Cron Next-5 Runs Popup -->
    <van-popup
      v-model:show="cronPopupOpen"
      position="bottom"
      round
      closeable
      :style="{ maxHeight: '65vh' }"
    >
      <div class="p-4">
        <h3 class="text-base font-semibold m-0">
          Next 5 Scheduled Runs
        </h3>
        <p v-if="cronJob" class="text-xs text-slate-500 h5-mono mt-1 mb-3">
          {{ cronJob.jobName }} · {{ cronJob.cronExpr }} (UTC{{ cronJob.tzOffsetMins >= 0 ? "+" : "" }}{{ cronJob.tzOffsetMins / 60 }})
        </p>
        <van-loading v-if="cronLoading" class="py-6 text-center" />
        <template v-else-if="cronPreview">
          <p v-if="!cronPreview.valid" class="text-xs text-red-600">
            {{ cronPreview.errorMessage || "Invalid cron expression" }}
          </p>
          <van-cell-group v-else inset>
            <van-cell
              v-for="(ts, idx) in cronPreview.nextRunsMs"
              :key="ts"
              :title="`Run #${idx + 1}`"
              :value="formatDateTime(Number(ts))"
            />
          </van-cell-group>
        </template>
      </div>
    </van-popup>

    <!-- Job Logs Popup -->
    <van-popup
      v-model:show="jobLogsPopupOpen"
      position="bottom"
      round
      closeable
      :style="{ maxHeight: '75vh' }"
    >
      <div class="p-4">
        <h3 class="text-base font-semibold m-0 mb-3">
          Execution Logs · {{ jobLogsTarget?.jobCode }}
        </h3>
        <van-loading v-if="jobLogsLoading" class="py-6 text-center" />
        <van-empty v-else-if="jobLogs.length === 0" description="No execution records yet" />
        <van-cell-group v-else inset>
          <van-cell
            v-for="log in jobLogs"
            :key="log.id"
            :title="`${log.triggerType} · ${formatDuration(Number(log.durationMs))}`"
            :label="`${formatDateTime(Number(log.startedAt))}${log.errorDetail ? ` · ${log.errorDetail}` : log.message ? ` · ${log.message}` : ''}`"
          >
            <template #value>
              <van-tag :type="statusTagType(log.status)" plain>
                {{ log.status }}
              </van-tag>
            </template>
          </van-cell>
        </van-cell-group>
      </div>
    </van-popup>

    <!-- OpLog Detail Popup -->
    <van-popup
      v-model:show="opDetailOpen"
      position="bottom"
      round
      closeable
      :style="{ maxHeight: '80vh' }"
    >
      <div class="p-4">
        <h3 class="text-base font-semibold m-0 mb-3">
          Operation Log Detail
        </h3>
        <van-loading v-if="opDetailLoading" class="py-6 text-center" />
        <template v-else-if="opDetail">
          <van-cell-group inset>
            <van-cell title="Module" :value="opDetail.operation.moduleName" />
            <van-cell title="Title" :value="opDetail.operation.title" />
            <van-cell
              title="Endpoint"
              :value="`${opDetail.operation.requestMethod || ''} ${opDetail.operation.requestPath || ''}`"
            />
            <van-cell title="Operator" :value="opDetail.operation.operatorName || 'system'" />
            <van-cell title="Status" :value="opDetail.operation.status" />
            <van-cell
              title="Duration"
              :value="formatDuration(Number(opDetail.operation.durationMs))"
            />
            <van-cell title="Trace ID" :value="opDetail.operation.traceId || '—'" />
          </van-cell-group>
          <div v-if="opDetail.requestParams" class="mt-3">
            <div class="text-xs font-semibold text-slate-500 mb-1">
              Sanitized Params
            </div>
            <pre class="rounded-lg bg-slate-100 p-2.5 text-xs h5-mono whitespace-pre-wrap break-all m-0">{{ opDetail.requestParams }}</pre>
          </div>
        </template>
      </div>
    </van-popup>
  </div>
</template>
