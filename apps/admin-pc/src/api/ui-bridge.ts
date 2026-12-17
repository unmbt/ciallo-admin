import type { ErrorContext } from '@ciallo-admin/api-client'
import type {
  useDialog,
  useLoadingBar,
  useMessage,
  useNotification,
} from 'naive-ui'

export interface NaiveUiBridge {
  message: ReturnType<typeof useMessage>
  dialog: ReturnType<typeof useDialog>
  notification: ReturnType<typeof useNotification>
  loadingBar: ReturnType<typeof useLoadingBar>
}

export interface SafeAuthPromptRequest {
  scope?: string
  detail?: string
}

export type SafeAuthPrompter = (req: SafeAuthPromptRequest) => Promise<boolean>
export type UnauthorizedHandler = (ctx: ErrorContext) => void | Promise<void>

let naiveBridge: NaiveUiBridge | null = null
let safeAuthPrompter: SafeAuthPrompter | null = null
let inflightSafeAuth: Promise<boolean> | null = null
let unauthorizedHandler: UnauthorizedHandler | null = null
let unauthorizedHandling = false

export function setNaiveUiBridge(bridge: NaiveUiBridge): void {
  naiveBridge = bridge
}

export function getNaiveUiBridge(): NaiveUiBridge | null {
  return naiveBridge
}

export function showErrorMessage(content: string): void {
  if (naiveBridge) {
    naiveBridge.message.error(content)
  }
  else {
    console.error('[admin-pc]', content)
  }
}

export function showSuccessMessage(content: string): void {
  naiveBridge?.message.success(content)
}

export function showWarningMessage(content: string): void {
  naiveBridge?.message.warning(content)
}

export function showInfoMessage(content: string): void {
  naiveBridge?.message.info(content)
}

export function registerSafeAuthPrompter(
  prompter: SafeAuthPrompter | null,
): void {
  safeAuthPrompter = prompter
}

/**
 * Triggers the global SafeAuth password modal with single-flight deduplication
 * so concurrent 403 SAFE_AUTH_REQUIRED challenges share a single prompt.
 */
export function requestSafeAuthVerification(
  req: SafeAuthPromptRequest = {},
): Promise<boolean> {
  if (!safeAuthPrompter) {
    return Promise.resolve(false)
  }
  if (inflightSafeAuth) {
    return inflightSafeAuth
  }
  const run = safeAuthPrompter(req).finally(() => {
    if (inflightSafeAuth === run) {
      inflightSafeAuth = null
    }
  })
  inflightSafeAuth = run
  return run
}

export function registerUnauthorizedHandler(
  handler: UnauthorizedHandler | null,
): void {
  unauthorizedHandler = handler
}

export async function dispatchUnauthorized(ctx: ErrorContext): Promise<void> {
  if (!unauthorizedHandler || unauthorizedHandling) {
    return
  }
  unauthorizedHandling = true
  try {
    await unauthorizedHandler(ctx)
  }
  finally {
    unauthorizedHandling = false
  }
}
