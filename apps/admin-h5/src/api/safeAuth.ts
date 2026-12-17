import { reactive } from 'vue'

export interface SafeAuthDialogState {
  visible: boolean
  reason: string
}

export const safeAuthState = reactive<SafeAuthDialogState>({
  visible: false,
  reason: 'This sensitive operation requires secondary password verification.',
})

let pendingPromise: Promise<boolean> | null = null
let pendingResolver: ((verified: boolean) => void) | null = null

/**
 * Opens the global SafeAuth password dialog and resolves `true` when verified
 * or `false` when cancelled. Concurrent requests coalesce onto a single prompt.
 */
export function requestSafeAuth(reason?: string): Promise<boolean> {
  if (pendingPromise) {
    return pendingPromise
  }
  safeAuthState.reason
    = reason && reason.trim().length > 0
      ? reason.trim()
      : 'This sensitive operation requires secondary password verification.'
  safeAuthState.visible = true
  pendingPromise = new Promise<boolean>((resolve) => {
    pendingResolver = resolve
  })
  return pendingPromise
}

export function resolveSafeAuth(verified: boolean): void {
  safeAuthState.visible = false
  const resolve = pendingResolver
  pendingResolver = null
  pendingPromise = null
  if (resolve) {
    resolve(verified)
  }
}
