import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import type { NaiveUiBridge } from '@/api/ui-bridge'
import type { AdminApiClientOptions, ErrorContext } from '@ciallo-admin/api-client'

const capturedOptions: AdminApiClientOptions[] = []

vi.mock('@ciallo-admin/api-client', () => ({
  createAdminApiClient: vi.fn((options: AdminApiClientOptions) => {
    capturedOptions.push(options)
    return { kind: 'api', options }
  }),
  createAdminRawClient: vi.fn((options: AdminApiClientOptions) => {
    capturedOptions.push(options)
    return { kind: 'raw', options }
  }),
}))

function createMockBridge() {
  const message = {
    error: vi.fn(),
    success: vi.fn(),
    warning: vi.fn(),
    info: vi.fn(),
  }
  const bridge = {
    message,
    dialog: {},
    notification: {},
    loadingBar: {},
  } as unknown as NaiveUiBridge
  return { bridge, message }
}

function createErrorContext(overrides: Partial<ErrorContext> = {}): ErrorContext {
  return {
    request: {
      url: '/api/v1/test',
      method: 'GET',
      headers: {},
    } as ErrorContext['request'],
    status: 401,
    problem: null,
    error: new Error('fail'),
    attempt: 0,
    ...overrides,
  }
}

describe('api ui-bridge & client wiring', () => {
  beforeEach(() => {
    vi.resetModules()
    capturedOptions.length = 0
    window.localStorage.clear()
  })

  afterEach(() => {
    vi.clearAllMocks()
    window.localStorage.clear()
  })

  it('falls back to console.error before bridge registration and delegates messages after', async () => {
    const errorSpy = vi.spyOn(console, 'error').mockImplementation(() => {})
    const bridgeMod = await import('@/api/ui-bridge')

    expect(bridgeMod.getNaiveUiBridge()).toBeNull()
    bridgeMod.showErrorMessage('boot error')
    bridgeMod.showSuccessMessage('ignored')
    bridgeMod.showWarningMessage('ignored')
    bridgeMod.showInfoMessage('ignored')
    expect(errorSpy).toHaveBeenCalledWith('[admin-pc]', 'boot error')

    const { bridge, message } = createMockBridge()
    bridgeMod.setNaiveUiBridge(bridge)
    expect(bridgeMod.getNaiveUiBridge()).toBe(bridge)

    bridgeMod.showErrorMessage('err')
    bridgeMod.showSuccessMessage('ok')
    bridgeMod.showWarningMessage('warn')
    bridgeMod.showInfoMessage('info')

    expect(message.error).toHaveBeenCalledWith('err')
    expect(message.success).toHaveBeenCalledWith('ok')
    expect(message.warning).toHaveBeenCalledWith('warn')
    expect(message.info).toHaveBeenCalledWith('info')
  })

  it('deduplicates concurrent SafeAuth verification prompts with single-flight semantics', async () => {
    const bridgeMod = await import('@/api/ui-bridge')

    // No prompter registered -> resolves false
    await expect(bridgeMod.requestSafeAuthVerification({ scope: 'user:delete' })).resolves.toBe(false)

    let resolvePrompt!: (value: boolean) => void
    const prompter = vi.fn(() => new Promise<boolean>((resolve) => {
      resolvePrompt = resolve
    }))
    bridgeMod.registerSafeAuthPrompter(prompter)

    const p1 = bridgeMod.requestSafeAuthVerification({ scope: 'admin', detail: 'Verify' })
    const p2 = bridgeMod.requestSafeAuthVerification({ scope: 'other' })
    expect(p1).toBe(p2)
    expect(prompter).toHaveBeenCalledTimes(1)
    expect(prompter).toHaveBeenCalledWith({ scope: 'admin', detail: 'Verify' })

    resolvePrompt(true)
    await expect(Promise.all([p1, p2])).resolves.toEqual([true, true])

    // Subsequent call after settlement starts a fresh prompt
    prompter.mockResolvedValueOnce(false)
    await expect(bridgeMod.requestSafeAuthVerification()).resolves.toBe(false)
    expect(prompter).toHaveBeenCalledTimes(2)

    // Unregistering reverts to false
    bridgeMod.registerSafeAuthPrompter(null)
    await expect(bridgeMod.requestSafeAuthVerification()).resolves.toBe(false)
  })

  it('deduplicates re-entrant unauthorized dispatches and recovers after handler rejection', async () => {
    const bridgeMod = await import('@/api/ui-bridge')
    const ctx = createErrorContext()

    // No handler -> no-op
    await bridgeMod.dispatchUnauthorized(ctx)

    let resolveHandler!: () => void
    const handler = vi.fn(() => new Promise<void>((resolve) => {
      resolveHandler = resolve
    }))
    bridgeMod.registerUnauthorizedHandler(handler)

    const first = bridgeMod.dispatchUnauthorized(ctx)
    const second = bridgeMod.dispatchUnauthorized(ctx)
    await second
    expect(handler).toHaveBeenCalledTimes(1)

    resolveHandler()
    await first

    // After rejection, unauthorizedHandling flag is cleared in finally
    handler.mockRejectedValueOnce(new Error('redirect failed'))
    await expect(bridgeMod.dispatchUnauthorized(ctx)).rejects.toThrow('redirect failed')

    handler.mockResolvedValueOnce(undefined)
    await bridgeMod.dispatchUnauthorized(ctx)
    expect(handler).toHaveBeenCalledTimes(3)
  })

  it('wires tokenManager and shared client callbacks for api and rawApi', async () => {
    const bridgeMod = await import('@/api/ui-bridge')
    const clientMod = await import('@/api/client')

    expect(clientMod.api).toBeDefined()
    expect(clientMod.rawApi).toBeDefined()
    expect(capturedOptions).toHaveLength(2)

    const options = capturedOptions[0]!
    expect(capturedOptions[1]).toBe(options)

    // tokenManager stores under ciallo_pc_ prefix in localStorage
    expect(options.getAuthToken?.()).toBeNull()
    clientMod.tokenManager.setToken('tok-123')
    expect(options.getAuthToken?.()).toBe('tok-123')
    const storedKeys = Object.keys(window.localStorage)
    expect(storedKeys.some(key => key.startsWith('ciallo_pc_'))).toBe(true)

    // onUnauthorized clears token and invokes registered handler
    const onUnauth = vi.fn()
    bridgeMod.registerUnauthorizedHandler(onUnauth)
    const unauthCtx = createErrorContext({ status: 401 })
    await options.onUnauthorized?.(unauthCtx)
    expect(clientMod.tokenManager.getToken()).toBeNull()
    expect(onUnauth).toHaveBeenCalledWith(unauthCtx)

    // onSafeAuthRequired trims scope and omits whitespace-only scopes
    const prompter = vi.fn().mockResolvedValue(true)
    bridgeMod.registerSafeAuthPrompter(prompter)
    const safeCtx = createErrorContext({
      status: 403,
      problem: {
        title: 'Forbidden',
        status: 403,
        scope: '  role:assign  ',
        detail: 'Re-enter',
      } as unknown as ErrorContext['problem'],
    })
    await expect(options.onSafeAuthRequired?.(safeCtx)).resolves.toBe(true)
    expect(prompter).toHaveBeenLastCalledWith({ scope: 'role:assign', detail: 'Re-enter' })

    const blankScopeCtx = createErrorContext({
      status: 403,
      problem: {
        title: 'Forbidden',
        status: 403,
        scope: '   ',
        detail: 'Confirm',
      } as unknown as ErrorContext['problem'],
    })
    await options.onSafeAuthRequired?.(blankScopeCtx)
    expect(prompter).toHaveBeenLastCalledWith({ scope: undefined, detail: 'Confirm' })

    // onErrorMessage suppresses 401 (handled by onUnauthorized redirect) unless skipUnauthorized is true,
    // and routes non-401 errors to bridge.message.error
    const { bridge, message } = createMockBridge()
    bridgeMod.setNaiveUiBridge(bridge)
    options.onErrorMessage?.('Session expired', unauthCtx)
    expect(message.error).not.toHaveBeenCalled()

    const err500Ctx = createErrorContext({ status: 500 })
    options.onErrorMessage?.('Request failed', err500Ctx)
    expect(message.error).toHaveBeenCalledWith('Request failed')

    const login401Ctx = createErrorContext({
      status: 401,
      request: {
        url: '/api/v1/auth/login',
        path: '/api/v1/auth/login',
        method: 'POST',
        headers: {},
        meta: { skipUnauthorized: true },
      } as ErrorContext['request'],
    })
    options.onErrorMessage?.('Invalid credentials', login401Ctx)
    expect(message.error).toHaveBeenCalledWith('Invalid credentials')
  })
})
