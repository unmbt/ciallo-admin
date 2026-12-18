<script setup lang="ts">
import { onMounted, ref } from 'vue'
import { useRouter } from 'vue-router'
import { showConfirmDialog, showSuccessToast, showToast } from 'vant'
import { formatDateTime } from '@web/common'
import { api } from '../api/client'
import { requestSafeAuth } from '../api/safeAuth'
import { useAuthStore } from '../stores/auth'
import type {
  StorageInstanceResp,
  SystemInfoResp,
} from '@ciallo-admin/api-client'

const router = useRouter()
const authStore = useAuthStore()

const sysInfo = ref<SystemInfoResp | null>(null)
const storages = ref<StorageInstanceResp[]>([])
const showAllPerms = ref<boolean>(false)
const refreshing = ref<boolean>(false)

async function loadMeta(): Promise<void> {
  const silent = {
    meta: { silent: true },
  }
  const infoRes = await api.safe.systemInfo.get(silent)
  if (infoRes.ok) {
    sysInfo.value = infoRes.data
  }
  if (authStore.hasPerm('system:file:storage:query')) {
    const stRes = await api.safe.systemStorage.systemFileListStorages(silent)
    if (stRes.ok) {
      storages.value = stRes.data
    }
  }
}

async function handleRefreshSession(): Promise<void> {
  refreshing.value = true
  try {
    await Promise.all([
      authStore.fetchCurrentUser(),
      loadMeta(),
    ])
    showSuccessToast('Session refreshed')
  }
  finally {
    refreshing.value = false
  }
}

async function handleVerifySafeAuth(): Promise<void> {
  const verified = await requestSafeAuth(
    'Enter your password to verify SafeAuth secondary protection.',
  )
  if (verified) {
    showSuccessToast('SafeAuth window active')
  }
  else {
    showToast('Cancelled')
  }
}

async function handleLogout(): Promise<void> {
  try {
    await showConfirmDialog({
      title: 'Sign Out',
      message: 'Sign out of Ciallo Admin H5 on this device?',
    })
  }
  catch {
    return
  }
  await authStore.logout()
  await router.replace('/login')
}

onMounted(() => {
  void loadMeta()
})
</script>

<template>
  <div class="h5-page space-y-3">
    <!-- User Identity Card -->
    <div class="h5-card p-4 flex items-center gap-3.5">
      <div class="w-12 h-12 rounded-full bg-blue-600 text-white flex items-center justify-center text-lg font-bold shrink-0">
        {{ authStore.displayName.slice(0, 1).toUpperCase() }}
      </div>
      <div class="min-w-0 flex-1">
        <div class="flex items-center gap-2">
          <span class="font-semibold text-base text-slate-900 truncate">
            {{ authStore.displayName }}
          </span>
          <van-tag v-if="authStore.isSuperAdmin" type="primary" round>
            Super Admin
          </van-tag>
        </div>
        <div class="text-xs text-slate-500 mt-0.5 h5-mono">
          @{{ authStore.userInfo?.userName || "—" }}
        </div>
        <div
          v-if="authStore.userInfo?.lastLoginAt"
          class="text-xs text-slate-400 mt-0.5"
        >
          Last login: {{ formatDateTime(Number(authStore.userInfo.lastLoginAt)) }}
          {{ authStore.userInfo.lastLoginIp ? `(${authStore.userInfo.lastLoginIp})` : "" }}
        </div>
      </div>
    </div>

    <!-- Roles & Permissions -->
    <div class="h5-card p-3.5">
      <div class="text-xs font-semibold text-slate-500 uppercase tracking-wider mb-2">
        Roles ({{ authStore.roles.length }})
      </div>
      <div class="flex flex-wrap gap-1.5">
        <van-tag
          v-for="r in authStore.roles"
          :key="r"
          type="primary"
          plain
          round
        >
          {{ r }}
        </van-tag>
        <span v-if="authStore.roles.length === 0" class="text-xs text-slate-400">
          No roles assigned
        </span>
      </div>

      <div class="mt-3 pt-3 border-t border-slate-100">
        <div class="flex items-center justify-between mb-2">
          <span class="text-xs font-semibold text-slate-500 uppercase tracking-wider">
            Permissions ({{ authStore.isSuperAdmin ? "ALL" : authStore.permissions.length }})
          </span>
          <button
            v-if="authStore.permissions.length > 8"
            type="button"
            class="border-0 bg-transparent text-xs text-blue-600 p-0"
            @click="showAllPerms = !showAllPerms"
          >
            {{ showAllPerms ? "Collapse" : "Show all" }}
          </button>
        </div>
        <div class="flex flex-wrap gap-1.5">
          <van-tag
            v-for="p in showAllPerms ? authStore.permissions : authStore.permissions.slice(0, 8)"
            :key="p"
            type="default"
            plain
          >
            {{ p }}
          </van-tag>
          <span
            v-if="!authStore.isSuperAdmin && authStore.permissions.length === 0"
            class="text-xs text-slate-400"
          >
            No explicit permissions
          </span>
        </div>
      </div>
    </div>

    <!-- System Runtime & Storage Info -->
    <div class="h5-card">
      <van-cell
        title="Backend Service"
        :value="sysInfo?.appName || '—'"
        icon="cluster-o"
      />
      <van-cell
        title="Runtime / Dialect"
        :value="sysInfo ? `${sysInfo.runtimeTarget} / ${sysInfo.dbDialect}` : '—'"
        icon="setting-o"
      />
      <van-cell
        v-if="storages.length > 0"
        title="Default Storage"
        :value="storages.find((s) => s.isDefault)?.storageName || storages[0]?.storageName || '—'"
        icon="bag-o"
      />
    </div>

    <!-- Security & Session Actions -->
    <div class="h5-card">
      <van-cell
        title="Verify SafeAuth Password"
        label="Pre-authorize sensitive operations"
        is-link
        icon="shield-o"
        @click="handleVerifySafeAuth"
      />
      <van-cell
        title="Refresh Session & Permissions"
        is-link
        icon="replay"
        @click="handleRefreshSession"
      />
    </div>

    <div class="pt-1">
      <van-button
        block
        round
        plain
        type="danger"
        :loading="refreshing"
        @click="handleLogout"
      >
        Sign Out
      </van-button>
    </div>
  </div>
</template>
