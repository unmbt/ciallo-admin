export interface BehaviorQueueOptions<T> {
  /** Returns the active session/user identity; empty string indicates unauthenticated. */
  identity: () => string
  /** Sends a batch of queued events using the captured session identity. */
  send: (events: T[], identity: string) => Promise<unknown>
  /** Maximum buffered events per session. Default: `100`. */
  maxSize?: number
  /** Maximum events per flush batch (matches server 1..50 limit). Default: `20`. */
  batchSize?: number
  /** Optional debounce delay in milliseconds to auto-flush pushed events. */
  flushDelayMs?: number
}

export interface BehaviorQueue<T> {
  push: (event: T, identity?: string) => void
  flush: () => Promise<void>
  clear: () => void
  dispose: () => void
  size: () => number
}

/**
 * Bounded, best-effort client action telemetry queue scoped to a single session identity.
 * Automatically discards buffered events when the session changes and never retries failed sends.
 */
export function createBehaviorQueue<T>(
  options: BehaviorQueueOptions<T>,
): BehaviorQueue<T> {
  const maxSize = Math.max(1, options.maxSize ?? 100)
  const batchSize = Math.max(1, options.batchSize ?? 20)
  const flushDelayMs = options.flushDelayMs ?? 0

  let owner = ''
  let pending: T[] = []
  let sending = false
  let timerId: ReturnType<typeof setTimeout> | undefined

  function cancelTimer(): void {
    if (timerId !== undefined) {
      clearTimeout(timerId)
      timerId = undefined
    }
  }

  function clear(): void {
    cancelTimer()
    pending = []
    owner = ''
  }

  function scheduleFlush(): void {
    if (flushDelayMs <= 0 || timerId !== undefined)
      return
    timerId = setTimeout(() => {
      timerId = undefined
      void flush()
    }, flushDelayMs)
  }

  function push(event: T, identity = options.identity()): void {
    const current = options.identity()
    if (!identity || identity !== current)
      return
    if (owner !== current) {
      cancelTimer()
      pending = []
      owner = current
    }
    if (pending.length < maxSize) {
      pending.push(event)
    }
    if (pending.length >= batchSize) {
      cancelTimer()
      void flush()
    }
    else {
      scheduleFlush()
    }
  }

  async function flush(): Promise<void> {
    cancelTimer()
    const identity = options.identity()
    if (!identity || owner !== identity) {
      clear()
      return
    }
    if (sending || pending.length === 0)
      return
    const events = pending.splice(0, batchSize)
    sending = true
    try {
      await options.send(events, identity)
    }
    catch {
      // Best-effort telemetry: drop failed batch without blocking user workflows or leaking across accounts.
    }
    finally {
      sending = false
      if (pending.length > 0 && owner === options.identity() && flushDelayMs > 0) {
        scheduleFlush()
      }
    }
  }

  function dispose(): void {
    clear()
  }

  return {
    push,
    flush,
    clear,
    dispose,
    size: () => pending.length,
  }
}
