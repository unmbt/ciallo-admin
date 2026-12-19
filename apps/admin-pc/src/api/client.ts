import {

  createAdminApiClient,
  createAdminRawClient,

} from '@ciallo-admin/api-client'
import { createAuthTokenManager } from '@web/common'
import {
  dispatchUnauthorized,
  requestSafeAuthVerification,
  showErrorMessage,
} from './ui-bridge'
import type { AdminApiClientOptions, ErrorContext } from '@ciallo-admin/api-client'

export const tokenManager = createAuthTokenManager({
  prefix: 'ciallo_pc_',
  storageType: 'local',
})

function extractSafeScope(ctx: ErrorContext): string | undefined {
  const rawScope = ctx.problem?.scope
  return typeof rawScope === 'string' && rawScope.trim().length > 0
    ? rawScope.trim()
    : undefined
}

const sharedClientOptions: AdminApiClientOptions = {
  baseUrl: import.meta.env.VITE_API_BASE_URL || '',
  getAuthToken: () => tokenManager.getToken(),
  onUnauthorized: async (ctx) => {
    tokenManager.clearToken()
    await dispatchUnauthorized(ctx)
  },
  onSafeAuthRequired: async (ctx) => {
    return requestSafeAuthVerification({
      scope: extractSafeScope(ctx),
      detail: ctx.problem?.detail,
    })
  },
  onErrorMessage: (message, ctx) => {
    if (ctx.status === 401 && ctx.request.meta?.skipUnauthorized !== true) {
      return
    }
    showErrorMessage(message)
  },
}

/**
 * Strongly-typed Eden API client for all 128 backend operations across 16 namespaces.
 */
export const api = createAdminApiClient(sharedClientOptions)

/**
 * Low-level binary/multipart/raw-proxy/beacon helper sharing the same auth,
 * 401 redirect, and 403 SAFE_AUTH_REQUIRED replay wiring.
 */
export const rawApi = createAdminRawClient(sharedClientOptions)
