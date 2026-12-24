import { defineStore } from 'pinia'
import { createBehaviorQueue, usePermission } from '@web/common'
import { api, rawApi, tokenManager } from '@/api/client'
import type {
  ActionEventItem,
  LoginReq,
  NavMenuItem,
  UserProfileResp,
} from '@ciallo-admin/api-client'

export interface TrackActionInput {
  eventType: 'PAGE_VIEW' | 'COPY' | 'PRINT' | 'EXPORT' | 'CLICK'
  actionCode: string
  actionName: string
  targetId?: string
  pagePath?: string
  pageName?: string
  result?: 'TRIGGERED' | 'SUCCESS' | 'FAILURE'
  detail?: Record<string, unknown>
  failureReason?: string
}

let fallbackEventSeq = 0

function generateEventId(): string {
  if (typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function') {
    return crypto.randomUUID()
  }
  fallbackEventSeq += 1
  return `${Date.now().toString(36)}-${fallbackEventSeq.toString(36)}`
}

export const useAuthStore = defineStore('auth', () => {
  const token = ref<string | null>(tokenManager.getToken())
  const userInfo = ref<UserProfileResp | null>(null)
  const roles = ref<string[]>([])
  const permissions = ref<string[]>([])
  const isSuperAdminFlag = ref<boolean>(false)
  const revision = ref<string>('0')
  const navMenus = ref<NavMenuItem[]>([])
  const initialized = ref<boolean>(false)
  const routesRegistered = ref<boolean>(false)

  let initPromise: Promise<boolean> | null = null

  const permChecker = usePermission(permissions, isSuperAdminFlag)

  const isLoggedIn = computed(() => Boolean(token.value))
  const displayName = computed(
    () => userInfo.value?.nickName || userInfo.value?.userName || 'Admin',
  )

  const actionQueue = createBehaviorQueue<ActionEventItem>({
    identity: () =>
      token.value && userInfo.value
        ? `${userInfo.value.id}:${token.value.slice(0, 12)}`
        : '',
    batchSize: 15,
    maxSize: 100,
    flushDelayMs: 4000,
    send: async (events) => {
      await rawApi.sendActionBeacon('/api/v1/system/logs/actions/beacon', {
        clientApp: 'admin-pc',
        events,
      })
    },
  })

  function hasPerm(code: string): boolean {
    return permChecker.hasPermission(code)
  }

  function hasAnyPerm(codes: readonly string[]): boolean {
    return permChecker.hasAnyPermission(codes)
  }

  function hasAllPerms(codes: readonly string[]): boolean {
    return permChecker.hasAllPermissions(codes)
  }

  function setTokenValue(nextToken: string, expiresAt?: string | null): void {
    tokenManager.setToken(nextToken, expiresAt)
    token.value = tokenManager.getToken()
  }

  async function login(payload: LoginReq): Promise<void> {
    const resp = await api.auth.login(
      { body: payload },
      {
        meta: { skipUnauthorized: true },
      },
    )
    setTokenValue(resp.token, resp.expiresAt)
    userInfo.value = resp.userInfo
    initialized.value = false
    routesRegistered.value = false
    await initUserInfo(true)
  }

  async function initUserInfo(force = false): Promise<boolean> {
    if (!tokenManager.getToken()) {
      resetSession()
      return false
    }
    if (initialized.value && !force) {
      return true
    }
    if (initPromise && !force) {
      return initPromise
    }

    initPromise = (async () => {
      const res = await api.safe.auth.currentUser({
        meta: { silent: true },
      })
      if (!res.ok) {
        if (res.status === 401) {
          resetSession()
        }
        return false
      }
      userInfo.value = res.data.userInfo
      roles.value = res.data.roles
      permissions.value = res.data.permissions
      isSuperAdminFlag.value = res.data.isSuperAdmin
      revision.value = res.data.revision
      navMenus.value = res.data.navMenus
      initialized.value = true
      return true
    })().finally(() => {
      initPromise = null
    })

    return initPromise
  }

  async function refreshNavMenus(): Promise<NavMenuItem[]> {
    const res = await api.safe.auth.navMenus({
      meta: { silent: true },
    })
    if (res.ok) {
      navMenus.value = res.data
    }
    return navMenus.value
  }

  function trackAction(input: TrackActionInput): void {
    if (!token.value || !userInfo.value)
      return
    actionQueue.push({
      eventId: generateEventId(),
      occurredAt: String(Date.now()),
      eventType: input.eventType,
      actionCode: input.actionCode,
      actionName: input.actionName,
      targetId: input.targetId,
      pagePath: input.pagePath,
      pageName: input.pageName,
      result: input.result ?? 'SUCCESS',
      detailJson: input.detail
        ? JSON.stringify(input.detail)
        : undefined,
      failureReason: input.failureReason,
    })
  }

  async function flushActions(): Promise<void> {
    await actionQueue.flush()
  }

  function resetSession(): void {
    actionQueue.clear()
    tokenManager.clearToken()
    token.value = null
    userInfo.value = null
    roles.value = []
    permissions.value = []
    isSuperAdminFlag.value = false
    revision.value = '0'
    navMenus.value = []
    initialized.value = false
    routesRegistered.value = false
  }

  async function logout(callServer = true): Promise<void> {
    await flushActions()
    if (callServer && token.value) {
      await api.safe.auth.logout({
        meta: { silent: true, skipUnauthorized: true },
      })
    }
    resetSession()
  }

  return {
    token,
    userInfo,
    roles,
    permissions,
    isSuperAdmin: permChecker.isSuperAdmin,
    revision,
    navMenus,
    initialized,
    routesRegistered,
    isLoggedIn,
    displayName,
    hasPerm,
    hasAnyPerm,
    hasAllPerms,
    login,
    initUserInfo,
    refreshNavMenus,
    trackAction,
    flushActions,
    logout,
    resetSession,
  }
})
