/**
 * Explicit outcome of an async query or command.
 * `stale` indicates either a newer request superseded it or the Vue effect scope was disposed.
 */
export type AsyncTaskResult<T>
  = | { status: 'success', data: T }
    | { status: 'error', error: unknown }
    | { status: 'stale' }

/**
 * Outcome of a guarded form submission or mutating action.
 * Distinguishes validation failure (`invalid`) and re-entrant click (`busy`) from API errors.
 */
export type SubmitResult<T>
  = | AsyncTaskResult<T>
    | { status: 'invalid' }
    | { status: 'busy' }

export interface LatestRequestOptions<T> {
  /** Whether `loading` starts as `true` before the first run. Default: `false`. */
  initialLoading?: boolean
  /** Called synchronously when the latest active request resolves. */
  onSuccess?: (data: T) => void
  /** Called synchronously when the latest active request rejects. */
  onError?: (error: unknown) => void
}

export interface SubmitOptions<T> {
  /** Return `false` or throw/reject to halt submission without triggering `onError`. */
  validate?: () => unknown | Promise<unknown>
  /** Called synchronously when submission resolves while scope is still active. */
  onSuccess?: (data: T) => void
  /** Called synchronously when the request itself fails while scope is still active. */
  onError?: (error: unknown) => void
}
