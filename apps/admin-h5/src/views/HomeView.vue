<script setup lang="ts">
import { computed, onMounted, ref } from 'vue'
import { useRouter } from 'vue-router'
import type { SystemInfoResp } from '@ciallo-admin/api-client'
import { formatDateTime } from '@web/common'
import { api } from '../api/client'
import { useAuthStore } from '../stores/auth'

interface QuickShortcut {
  id: string
  label: string
  icon: string
  to: string
  perm?: string
}

const router = useRouter()
const authStore = useAuthStore()

const refreshing = ref<boolean>(false)
const sysInfo = ref<SystemInfoResp | null>(null)
const readyOk = ref<boolean | null>(null)
const readySummary = ref<string>('Checking...')
const userCount = ref<string>('—')
const fileCount = ref<string>('—')
const jobCount = ref<string>('—')
const opLogCount = ref<string>('—')

const shortcuts = computed<QuickShortcut[]>(() => {
  const all: QuickShortcut[] = [
    {
      id: 'users',
      label: 'Users',
      icon: 'friends-o',
      to: '/directory?tab=users',
      perm: 'system:user:query',
    },
    {
      id: 'dicts',
      label: 'Dicts',
      icon: 'orders-o',
      to: '/directory?tab=dicts',
    },
    {
      id: 'regions',
      label: 'Regions',
      icon: 'location-o',
      to: '/directory?tab=regions',
    },
    {
      id: 'files',
      label: 'Files',
      icon: 'photo-o',
      to: '/files',
      perm: 'system:file:query',
    },
    {
      id: 'jobs',
      label: 'Jobs',
      icon: 'clock-o',
      to: '/monitor?tab=jobs',
      perm: 'system:job:query',
    },
    {
      id: 'oplog',
      label: 'Op Logs',
      icon: 'notes-o',
      to: '/monitor?tab=oplogs',
      perm: 'system:operateLog:query',
    },
    {
      id: 'loginlog',
      label: 'Login Logs',
      icon: 'shield-o',
      to: '/monitor?tab=loginlogs',
      perm: 'system:loginLog:query',
    },
    {
      id: 'profile',
      label: 'Profile',
      icon: 'user-o',
      to: '/profile',
    },
  ]
  return all.filter(item => !item.perm || authStore.hasPerm(item.perm))
})

function parseReadySummary(data: unknown): { ok: boolean, text: string } {
  if (typeof data === 'object' && data !== null) {
    const rec = data as Record<string, unknown>
    const status = typeof rec.status === 'string'
      ? rec.status.toUpperCase()
      : ''
    if (status === 'UP' || status === 'OK' || rec.ok === true) {
      return { ok: true, text: status || 'READY' }
    }
    if (status.length > 0) {
      return { ok: false, text: status }
    }
  }
  return { ok: true, text: 'READY' }
}

async function loadDashboard(): Promise<void> {
  const silentOpts = {
    meta: { silent: true },
  }
  const [infoRes, readyRes] = await Promise.all([
    api.safe.systemInfo.get(silentOpts),
    api.safe.getReadyz(silentOpts),
  ])

  if (infoRes.ok) {
    sysInfo.value = infoRes.data
  }

  if (readyRes.ok) {
    const parsed = parseReadySummary(readyRes.data)
    readyOk.value = parsed.ok
    readySummary.value = parsed.text
  }
  else {
    readyOk.value = false
    readySummary.value = `HTTP ${readyRes.status || 'ERR'}`
  }

  const kpiTasks: Array<Promise<void>> = []
  if (authStore.hasPerm('system:user:query')) {
    kpiTasks.push(
      api.safe.systemUser
        .page({
          query: { pageNum: 1, pageSize: 1 },
        }, silentOpts)
        .then((res) => {
          userCount.value = res.ok ? res.data.totalCount : '—'
        }),
    )
  }
  if (authStore.hasPerm('system:file:query')) {
    kpiTasks.push(
      api.safe.systemFile
        .page({
          query: { pageNum: 1, pageSize: 1 },
        }, silentOpts)
        .then((res) => {
          fileCount.value = res.ok ? res.data.totalCount : '—'
        }),
    )
  }
  if (authStore.hasPerm('system:job:query')) {
    kpiTasks.push(
      api.safe.systemJob
        .page({
          query: { pageNum: 1, pageSize: 1 },
        }, silentOpts)
        .then((res) => {
          jobCount.value = res.ok ? res.data.totalCount : '—'
        }),
    )
  }
  if (authStore.hasPerm('system:operateLog:query')) {
    kpiTasks.push(
      api.safe.systemLog
        .opPage({
          query: { pageNum: 1, pageSize: 1 },
        }, silentOpts)
        .then((res) => {
          opLogCount.value = res.ok ? res.data.totalCount : '—'
        }),
    )
  }
  await Promise.all(kpiTasks)
}

async function onRefresh(): Promise<void> {
  refreshing.value = true
  try {
    await loadDashboard()
  }
  finally {
    refreshing.value = false
  }
}

onMounted(() => {
  void loadDashboard()
})
</script>

<template>
  <van-pull-refresh v-model="refreshing" @refresh="onRefresh">
    <div class="h5-page space-y-3">
      <!-- Welcome Hero -->
      <div class="rounded-2xl bg-gradient-to-br from-[#2563eb] to-[#1d4ed8] text-white p-4 shadow-md">
        <div class="flex items-start justify-between gap-2">
          <div>
            <div class="text-xs opacity-80">
              Welcome back
            </div>
            <div class="text-lg font-bold mt-0.5">
              {{ authStore.displayName }}
            </div>
            <div class="flex flex-wrap gap-1.5 mt-2">
              <van-tag
                v-if="authStore.isSuperAdmin"
                color="rgba(255,255,255,0.22)"
                text-color="#ffffff"
                round
              >
                Super Admin
              </van-tag>
              <van-tag
                v-for="role in authStore.roles.slice(0, 3)"
                :key="role"
                color="rgba(255,255,255,0.18)"
                text-color="#ffffff"
                round
              >
                {{ role }}
              </van-tag>
            </div>
          </div>
          <van-tag
            :type="readyOk === true ? 'success' : readyOk === false ? 'danger' : 'primary'"
            round
          >
            {{ readySummary }}
          </van-tag>
        </div>

        <div
          v-if="sysInfo"
          class="mt-3 pt-3 border-t border-white/15 grid grid-cols-3 gap-2 text-xs"
        >
          <div>
            <div class="opacity-70">
              App
            </div>
            <div class="font-medium truncate">
              {{ sysInfo.appName }}
            </div>
          </div>
          <div>
            <div class="opacity-70">
              Runtime
            </div>
            <div class="font-medium uppercase">
              {{ sysInfo.runtimeTarget }}
            </div>
          </div>
          <div>
            <div class="opacity-70">
              Database
            </div>
            <div class="font-medium uppercase">
              {{ sysInfo.dbDialect }}
            </div>
          </div>
        </div>
      </div>

      <!-- KPI Grid -->
      <div class="grid grid-cols-2 gap-2.5">
        <div
          class="h5-card p-3 cursor-pointer"
          @click="router.push('/directory?tab=users')"
        >
          <div class="text-xs text-slate-500 flex items-center justify-between">
            <span>Users</span>
            <van-icon name="friends-o" class="text-blue-600" />
          </div>
          <div class="text-xl font-bold text-slate-900 mt-1 h5-mono">
            {{ userCount }}
          </div>
        </div>

        <div
          class="h5-card p-3 cursor-pointer"
          @click="router.push('/files')"
        >
          <div class="text-xs text-slate-500 flex items-center justify-between">
            <span>Files</span>
            <van-icon name="photo-o" class="text-emerald-600" />
          </div>
          <div class="text-xl font-bold text-slate-900 mt-1 h5-mono">
            {{ fileCount }}
          </div>
        </div>

        <div
          class="h5-card p-3 cursor-pointer"
          @click="router.push('/monitor?tab=jobs')"
        >
          <div class="text-xs text-slate-500 flex items-center justify-between">
            <span>Scheduled Jobs</span>
            <van-icon name="clock-o" class="text-amber-600" />
          </div>
          <div class="text-xl font-bold text-slate-900 mt-1 h5-mono">
            {{ jobCount }}
          </div>
        </div>

        <div
          class="h5-card p-3 cursor-pointer"
          @click="router.push('/monitor?tab=oplogs')"
        >
          <div class="text-xs text-slate-500 flex items-center justify-between">
            <span>Operation Logs</span>
            <van-icon name="notes-o" class="text-indigo-600" />
          </div>
          <div class="text-xl font-bold text-slate-900 mt-1 h5-mono">
            {{ opLogCount }}
          </div>
        </div>
      </div>

      <!-- Quick Actions -->
      <div class="h5-card">
        <div class="px-3.5 pt-3 pb-2 text-xs font-semibold text-slate-500 uppercase tracking-wider">
          Quick Shortcuts
        </div>
        <van-grid :column-num="4" :border="false">
          <van-grid-item
            v-for="item in shortcuts"
            :key="item.id"
            :icon="item.icon"
            :text="item.label"
            @click="router.push(item.to)"
          />
        </van-grid>
      </div>

      <!-- Server Time Footer -->
      <div v-if="sysInfo" class="h5-card">
        <van-cell
          title="Server Clock"
          :value="formatDateTime(Number(sysInfo.serverTimeMs))"
          icon="clock-o"
        />
        <van-cell
          title="Granted Permissions"
          :value="authStore.isSuperAdmin ? 'ALL (*)' : String(authStore.permissions.length)"
          icon="certificate"
        />
      </div>
    </div>
  </van-pull-refresh>
</template>
