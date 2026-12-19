import { computed, ref } from 'vue'
import { defineStore } from 'pinia'
import { permits } from '@web/common'
import { api, tokenManager } from '../api/client'
import type {
  CurrentUserResp,
  NavMenuItem,
  UserProfileResp,
} from '@ciallo-admin/api-client'

export const useAuthStore = defineStore('h5-auth', () => {
  const token = ref<string>(tokenManager.getToken() ?? '')
  const userInfo = ref<UserProfileResp | null>(null)
  const roles = ref<string[]>([])
  const permissions = ref<string[]>([])
  const isSuperAdmin = ref<boolean>(false)
  const navMenus = ref<NavMenuItem[]>([])
  const initialized = ref<boolean>(false)
  const loading = ref<boolean>(false)
  const lastAuthError = ref<string>('')

  const isAuthenticated = computed<boolean>(() => token.value.length > 0)
  const displayName = computed<string>(
    () => userInfo.value?.nickName || userInfo.value?.userName || 'Admin',
  )

  function setToken(nextToken: string, expiresAtMs?: string): void {
    token.value = nextToken
    if (nextToken.length > 0) {
      tokenManager.setToken(nextToken, expiresAtMs ?? null)
    }
    else {
      tokenManager.clearToken()
    }
  }

  function applyCurrentUser(data: CurrentUserResp): void {
    userInfo.value = data.userInfo
    roles.value = [...data.roles]
    permissions.value = [...data.permissions]
    isSuperAdmin.value = data.isSuperAdmin
    navMenus.value = [...data.navMenus]
    initialized.value = true
  }

  function clearSession(): void {
    token.value = ''
    userInfo.value = null
    roles.value = []
    permissions.value = []
    isSuperAdmin.value = false
    navMenus.value = []
    initialized.value = false
    lastAuthError.value = ''
    tokenManager.clearToken()
  }

  async function login(userName: string, password: string): Promise<void> {
    loading.value = true
    try {
      const resp = await api.auth.login(
        {
          body: {
            userName: userName.trim(),
            password,
          },
        },
        {
          meta: { skipUnauthorized: true },
        },
      )
      setToken(resp.token, resp.expiresAt)
      userInfo.value = resp.userInfo
      await fetchCurrentUser()
    }
    finally {
      loading.value = false
    }
  }

  async function fetchCurrentUser(): Promise<CurrentUserResp | null> {
    if (!token.value) {
      clearSession()
      return null
    }
    loading.value = true
    lastAuthError.value = ''
    try {
      const res = await api.safe.auth.currentUser({
        meta: { silent: true },
      })
      if (!res.ok) {
        if (res.status === 401) {
          clearSession()
        }
        else {
          lastAuthError.value = res.status >= 500
            ? 'Server temporarily unavailable, please retry.'
            : 'Network error, please check connection and retry.'
        }
        return null
      }
      applyCurrentUser(res.data)
      return res.data
    }
    catch {
      lastAuthError.value = 'Network error, please check connection and retry.'
      return null
    }
    finally {
      loading.value = false
    }
  }

  async function logout(): Promise<void> {
    try {
      if (token.value) {
        await api.auth.logout({
          meta: { silent: true, skipUnauthorized: true },
        })
      }
    }
    catch {
      // Clear local session even if server-side token already expired.
    }
    finally {
      clearSession()
    }
  }

  function hasPerm(code: string): boolean {
    if (isSuperAdmin.value)
      return true
    return permits(permissions.value, code)
  }

  function hasAnyPerm(codes: readonly string[]): boolean {
    if (isSuperAdmin.value)
      return true
    return codes.some(code => permits(permissions.value, code))
  }

  return {
    token,
    userInfo,
    roles,
    permissions,
    isSuperAdmin,
    navMenus,
    initialized,
    loading,
    lastAuthError,
    isAuthenticated,
    displayName,
    setToken,
    clearSession,
    login,
    fetchCurrentUser,
    logout,
    hasPerm,
    hasAnyPerm,
  }
})
