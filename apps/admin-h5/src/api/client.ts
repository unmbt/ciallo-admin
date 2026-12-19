import { showFailToast } from 'vant'
import {

  createAdminApiClient,
  createAdminRawClient,

} from '@ciallo-admin/api-client'
import { createAuthTokenManager } from '@web/common'
import { requestSafeAuth } from './safeAuth'
import type { AdminApiClientOptions, ErrorContext } from '@ciallo-admin/api-client'

export const tokenManager = createAuthTokenManager({
  prefix: 'ciallo_h5_',
})

type UnauthorizedHandler = (ctx: ErrorContext) => void | Promise<void>
let unauthorizedHandler: UnauthorizedHandler | null = null

export function setUnauthorizedHandler(handler: UnauthorizedHandler): void {
  unauthorizedHandler = handler
}

const sharedClientOptions: AdminApiClientOptions = {
  baseUrl: import.meta.env.VITE_API_BASE_URL || '',
  getAuthToken: () => tokenManager.getToken(),
  onUnauthorized: async (ctx) => {
    tokenManager.clearToken()
    if (unauthorizedHandler) {
      await unauthorizedHandler(ctx)
    }
  },
  onSafeAuthRequired: async (ctx) => {
    const detail = ctx.problem?.detail
    return requestSafeAuth(detail)
  },
  onErrorMessage: (message, ctx) => {
    if (ctx.status === 401 && ctx.request.meta?.skipUnauthorized !== true) {
      return
    }
    showFailToast(message)
  },
}

export const api = createAdminApiClient(sharedClientOptions)
export const rawApi = createAdminRawClient(sharedClientOptions)
