import {
  createClient,
  extractProblemDetails,
  extractProblemMessage,
  isCialloHttpError,
  parseContentDispositionFilename,
  readJsonOrThrow,
} from './generated/admin.client'
import type {
  CialloClient,
  ErrorContext,
  ErrorHook,
  RequestHook,
  ResponseHook,
  RetryHook,
} from './generated/admin.client'

export * from './generated/admin.client'

export const SAFE_AUTH_REQUIRED_CODE = 'SAFE_AUTH_REQUIRED'
export const UNAUTHORIZED_CODE = 'UNAUTHORIZED'

export type AuthTokenProvider = () =>
  | string
  | null
  | undefined
  | Promise<string | null | undefined>

export type UnauthorizedListener = (ctx: ErrorContext) => void

const unauthorizedListeners = new Set<UnauthorizedListener>()

/**
 * Subscribe to global 401 unauthorized broadcasts emitted by admin API clients.
 * Returns an unsubscribe function.
 */
export function onAdminUnauthorized(listener: UnauthorizedListener): () => void {
  unauthorizedListeners.add(listener)
  return () => {
    unauthorizedListeners.delete(listener)
  }
}

/**
 * Broadcasts a 401 unauthorized event to all registered listeners.
 */
export function broadcastAdminUnauthorized(ctx: ErrorContext): void {
  for (const listener of [...unauthorizedListeners]) {
    try {
      listener(ctx)
    }
    catch {
      // Isolate listener errors so other subscribers still receive the 401 broadcast.
    }
  }
}

/**
 * Checks whether an error, ErrorContext, or ProblemDetails represents
 * a 403 SAFE_AUTH_REQUIRED challenge.
 */
export function isSafeAuthRequired(input: unknown): boolean {
  const problem = extractProblemDetails(input)
  if (problem) {
    return problem.status === 403 && problem.code === SAFE_AUTH_REQUIRED_CODE
  }
  if (typeof input === 'object' && input !== null) {
    const record = input as Record<string, unknown>
    return (
      record.status === 403
      && typeof record.problem === 'object'
      && record.problem !== null
      && (record.problem as Record<string, unknown>).code === SAFE_AUTH_REQUIRED_CODE
    )
  }
  return false
}

/**
 * Checks whether an error, ErrorContext, or ProblemDetails represents a 401 unauthorized failure.
 */
export function isUnauthorizedError(input: unknown): boolean {
  if (isCialloHttpError(input)) {
    return input.status === 401 || input.problem?.code === UNAUTHORIZED_CODE
  }
  const problem = extractProblemDetails(input)
  if (problem) {
    return problem.status === 401 || problem.code === UNAUTHORIZED_CODE
  }
  return typeof input === 'object' && input !== null && (input as Record<string, unknown>).status === 401
}

export interface AdminApiClientOptions {
  baseUrl?: string
  headers?: Record<string, string>
  credentials?: RequestCredentials
  timeoutMs?: number
  maxRetries?: number
  /** Alias for `getAuthToken` kept for backward compatibility. */
  getToken?: AuthTokenProvider
  /** Preferred token provider matching Eden `ClientOptions.getAuthToken`. */
  getAuthToken?: AuthTokenProvider
  authHeaderName?: string
  authScheme?: string
  filterQueryValue?: (key: string, value: unknown) => boolean
  onRequest?: RequestHook
  onResponse?: ResponseHook
  onUnauthorized?: (ctx: ErrorContext) => void | Promise<void>
  /** Suppress `onError` / `onErrorMessage` after `onUnauthorized` handles a 401 (default: true). */
  suppressOnErrorWhenUnauthorized?: boolean
  /** Broadcast 401 events to `onAdminUnauthorized` listeners (default: true). */
  broadcastUnauthorized?: boolean
  onSafeAuthRequired?: (ctx: ErrorContext) => Promise<boolean>
  shouldRetry?: RetryHook
  onError?: ErrorHook
  onErrorMessage?: (message: string, ctx: ErrorContext) => void
  fetch?: typeof globalThis.fetch
}

function defaultFilterQueryValue(_key: string, value: unknown): boolean {
  return value !== '' && value !== null && value !== undefined
}

/**
 * Creates a strictly-typed Ciallo Admin API client with:
 * - Automatic Bearer token injection (`getAuthToken` / `getToken`)
 * - Empty query parameter filtering (`filterQueryValue`)
 * - 403 `SAFE_AUTH_REQUIRED` single-replay flow (`shouldRetry`)
 * - Unified 401 unauthorized callback + broadcast & global error notification hook (`onError`, honoring `meta.silent`)
 */
export function createAdminApiClient(
  opts: AdminApiClientOptions = {},
): CialloClient {
  return createClient({
    baseUrl: opts.baseUrl ?? '',
    headers: opts.headers,
    credentials: opts.credentials,
    timeoutMs: opts.timeoutMs,
    fetch: opts.fetch,
    getAuthToken: opts.getAuthToken ?? opts.getToken,
    authHeaderName: opts.authHeaderName,
    authScheme: opts.authScheme,
    filterQueryValue: opts.filterQueryValue ?? defaultFilterQueryValue,
    maxRetries: opts.maxRetries ?? 1,
    onRequest: opts.onRequest,
    onResponse: opts.onResponse,
    shouldRetry: async (ctx) => {
      if (
        ctx.status === 403
        && ctx.problem?.code === SAFE_AUTH_REQUIRED_CODE
        && opts.onSafeAuthRequired
      ) {
        try {
          return Boolean(await opts.onSafeAuthRequired(ctx))
        }
        catch {
          return false
        }
      }
      return opts.shouldRetry
        ? opts.shouldRetry(ctx)
        : false
    },
    onUnauthorized: async (ctx) => {
      if (ctx.request.meta?.skipUnauthorized === true) {
        return
      }
      if (opts.onUnauthorized) {
        await opts.onUnauthorized(ctx)
      }
      if (opts.broadcastUnauthorized !== false) {
        broadcastAdminUnauthorized(ctx)
      }
      if (opts.suppressOnErrorWhenUnauthorized !== false) {
        ctx.handled = true
      }
    },
    suppressOnErrorWhenUnauthorized: false,
    onError: async (ctx) => {
      if (opts.onError) {
        await opts.onError(ctx)
      }
      if (ctx.handled || ctx.request.meta?.silent === true) {
        return
      }
      if (opts.onErrorMessage) {
        const message = extractProblemMessage(
          ctx.problem ?? ctx.error,
          ctx.status > 0
            ? `HTTP ${ctx.status}`
            : 'Request failed',
        )
        opts.onErrorMessage(message, ctx)
      }
    },
  })
}

export interface RawRequestOptions {
  query?: Record<string, unknown>
  headers?: Record<string, string>
  signal?: AbortSignal
  timeoutMs?: number
  meta?: Record<string, unknown>
  credentials?: RequestCredentials
}

export interface BlobFetchResult {
  blob: Blob
  contentType: string
  filename: string | null
  status: number
  etag: string | null
  response: Response
}

export interface BlobUrlResult {
  url: string
  contentType: string
  filename: string | null
  status: number
  revoke: () => void
}

export type ProxyResponseMode = 'STANDARD' | 'RAW'

export interface ProxyRawRequestInit extends RawRequestOptions {
  method?: string
  body?: BodyInit | Record<string, unknown> | null
  responseMode?: ProxyResponseMode
}

export interface ProxyRawResponse {
  ok: boolean
  status: number
  headers: Headers
  contentType: string
  traceId: string | null
  proxyCache: string | null
  upstreamStatus: number | null
  response: Response
}

export interface AdminRawClient {
  uploadFile: <T = unknown>(
    path: string,
    formData: FormData,
    requestOptions?: RawRequestOptions,
  ) => Promise<T>
  fetchBlob: (
    path: string,
    requestOptions?: RawRequestOptions,
  ) => Promise<BlobFetchResult>
  fetchFileBlobUrl: (
    path: string,
    requestOptions?: RawRequestOptions,
  ) => Promise<BlobUrlResult>
  invokeProxyRaw: (
    path: string,
    init?: ProxyRawRequestInit,
  ) => Promise<ProxyRawResponse>
  sendActionBeacon: (path: string, payload: unknown) => Promise<boolean>
}

const PROXY_RESPONSE_CAPTURE = Symbol('cialloProxyResponseCapture')
const KEEPALIVE_HEADER = 'x-ciallo-internal-keepalive'

function hasHeader(headers: Record<string, string>, name: string): boolean {
  const lower = name.toLowerCase()
  return Object.keys(headers).some(k => k.toLowerCase() === lower)
}

function toProxyRawResponse(resp: Response): ProxyRawResponse {
  const upstreamRaw = resp.headers.get('x-proxy-upstream-status')
  const upstreamStatus
    = upstreamRaw !== null && /^\d+$/.test(upstreamRaw.trim())
      ? Number(upstreamRaw.trim())
      : null
  return {
    ok: resp.ok,
    status: resp.status,
    headers: resp.headers,
    contentType: resp.headers.get('content-type') || 'application/octet-stream',
    traceId: resp.headers.get('x-trace-id'),
    proxyCache: resp.headers.get('x-proxy-cache'),
    upstreamStatus,
    response: resp,
  }
}

/**
 * Creates binary/multipart/raw-proxy helpers backed by Eden `client.raw`, inheriting
 * auth injection, query filtering, `timeoutMs`, `SAFE_AUTH_REQUIRED` replay, 401 broadcast,
 * and `onRequest` / `onResponse` / `onError` hooks.
 */
export function createAdminRawClient(
  opts: AdminApiClientOptions = {},
): AdminRawClient {
  const baseFetch = opts.fetch ?? globalThis.fetch
  const client = createAdminApiClient({
    ...opts,
    fetch: (input, init) => {
      if (init?.headers) {
        const hdrs = new Headers(init.headers)
        if (hdrs.has(KEEPALIVE_HEADER)) {
          hdrs.delete(KEEPALIVE_HEADER)
          return baseFetch(input, { ...init, headers: hdrs, keepalive: true })
        }
      }
      return baseFetch(input, init)
    },
    onResponse: async (resp, reqCtx) => {
      const meta = reqCtx.meta as Record<PropertyKey, unknown> | undefined
      const capture = meta?.[PROXY_RESPONSE_CAPTURE]
      if (typeof capture === 'function') {
        (capture as (r: Response) => void)(resp)
      }
      if (opts.onResponse) {
        await opts.onResponse(resp, reqCtx)
      }
    },
  })

  return {
    async uploadFile<T = unknown>(
      path: string,
      formData: FormData,
      requestOptions?: RawRequestOptions,
    ): Promise<T> {
      const resp = await client.raw('POST', path, {
        ...requestOptions,
        body: formData,
      })
      return readJsonOrThrow<T>(resp)
    },

    async fetchBlob(
      path: string,
      requestOptions?: RawRequestOptions,
    ): Promise<BlobFetchResult> {
      const resp = await client.raw('GET', path, requestOptions)
      const blob = await resp.blob()
      return {
        blob,
        contentType: resp.headers.get('content-type') || blob.type || 'application/octet-stream',
        filename: parseContentDispositionFilename(resp.headers.get('content-disposition')),
        status: resp.status,
        etag: resp.headers.get('etag'),
        response: resp,
      }
    },

    async fetchFileBlobUrl(
      path: string,
      requestOptions?: RawRequestOptions,
    ): Promise<BlobUrlResult> {
      const result = await this.fetchBlob(path, requestOptions)
      const url = URL.createObjectURL(result.blob)
      let revoked = false
      return {
        url,
        contentType: result.contentType,
        filename: result.filename,
        status: result.status,
        revoke: () => {
          if (!revoked) {
            revoked = true
            URL.revokeObjectURL(url)
          }
        },
      }
    },

    async invokeProxyRaw(
      path: string,
      init: ProxyRawRequestInit = {},
    ): Promise<ProxyRawResponse> {
      const headers: Record<string, string> = {
        ...(init.headers ?? {}),
      }
      if (init.responseMode) {
        headers['X-Proxy-Response-Mode'] = init.responseMode
      }
      const body = init.body === null
        ? undefined
        : init.body
      const contentType
        = typeof body === 'string' && !hasHeader(headers, 'content-type')
          ? 'text/plain;charset=UTF-8'
          : undefined

      let captured: Response | undefined
      const meta: Record<PropertyKey, unknown> = {
        silent: true,
        disableRetry: true,
        ...(init.meta ?? {}),
        [PROXY_RESPONSE_CAPTURE]: (resp: Response) => {
          captured = resp
        },
      }

      try {
        const resp = await client.raw((init.method ?? 'GET').toUpperCase(), path, {
          query: init.query,
          headers,
          body,
          contentType,
          signal: init.signal,
          timeoutMs: init.timeoutMs,
          credentials: init.credentials,
          meta: meta as Record<string, unknown>,
        })
        return toProxyRawResponse(resp)
      }
      catch (err) {
        if (captured && isCialloHttpError(err)) {
          return toProxyRawResponse(captured)
        }
        throw err
      }
    },

    async sendActionBeacon(path: string, payload: unknown): Promise<boolean> {
      try {
        const resp = await client.raw('POST', path, {
          body: payload,
          headers: { [KEEPALIVE_HEADER]: '1' },
          meta: { silent: true, disableRetry: true, skipUnauthorized: true },
        })
        return resp.ok
      }
      catch {
        return false
      }
    },
  }
}
