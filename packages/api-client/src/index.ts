import {

  CialloHttpError,

  createCialloClient,
  createClient,
  createSsrFetch,

  isCialloHttpError,
  isProblemDetails,

  parseNdjsonStream,
  parseProblemDetails,
  parseSseStream,

  readBrowserCookie,
  readJsonOrThrow,
  readProblemDetails,

  toApiError,
} from './generated/admin.client'
import type { ApiResult, CialloClient, CialloOperations, ClientOptions, ErrorContext, ErrorHook, OpBody, OpParams, OpQuery, OpResponse, ProblemDetails, RequestContext, RequestHook, RequestOptions, ResponseHook, RetryHook, SsrFetchOptions } from './generated/admin.client'

export {
  type ApiResult,
  type CialloClient,
  CialloHttpError,
  type CialloOperations,
  type ClientOptions,
  createCialloClient,
  createClient,
  createSsrFetch,
  type ErrorContext,
  type ErrorHook,
  isCialloHttpError,
  isProblemDetails,
  type OpBody,
  type OpParams,
  type OpQuery,
  type OpResponse,
  parseNdjsonStream,
  parseProblemDetails,
  parseSseStream,
  type ProblemDetails,
  readBrowserCookie,
  readJsonOrThrow,
  readProblemDetails,
  type RequestContext,
  type RequestHook,
  type RequestOptions,
  type ResponseHook,
  type RetryHook,
  type SsrFetchOptions,
  toApiError,
}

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

function extractProblemDetailsInternal(
  input: unknown,
  depth: number,
): ProblemDetails | null {
  if (depth > 4 || input === null || input === undefined) {
    return null
  }
  if (isProblemDetails(input)) {
    return input
  }
  if (isCialloHttpError(input)) {
    return input.problem
  }
  if (typeof input === 'object') {
    const record = input as Record<string, unknown>
    if ('problem' in record && isProblemDetails(record.problem)) {
      return record.problem
    }
    if ('error' in record && record.error !== input) {
      const nested = extractProblemDetailsInternal(record.error, depth + 1)
      if (nested)
        return nested
    }
    if ('cause' in record && record.cause !== input) {
      return extractProblemDetailsInternal(record.cause, depth + 1)
    }
  }
  return null
}

/**
 * Extracts RFC 9457 ProblemDetails from a CialloHttpError, ErrorContext,
 * ApiResult failure object, raw ProblemDetails, or wrapped Error cause.
 */
export function extractProblemDetails(input: unknown): ProblemDetails | null {
  return extractProblemDetailsInternal(input, 0)
}

/**
 * Extracts a human-readable error message from a ProblemDetails-bearing error or value.
 */
export function extractProblemMessage(
  input: unknown,
  fallback = 'Request failed',
): string {
  const problem = extractProblemDetails(input)
  if (problem) {
    const detail = problem.detail.trim()
    if (detail.length > 0)
      return detail
    const title = problem.title.trim()
    if (title.length > 0)
      return title
  }
  if (input instanceof Error && input.message.trim().length > 0) {
    return input.message
  }
  if (typeof input === 'string' && input.trim().length > 0) {
    return input
  }
  return fallback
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
    if (
      record.status === 403
      && typeof record.problem === 'object'
      && record.problem !== null
      && (record.problem as Record<string, unknown>).code === SAFE_AUTH_REQUIRED_CODE
    ) {
      return true
    }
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
  if (typeof input === 'object' && input !== null) {
    return (input as Record<string, unknown>).status === 401
  }
  return false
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
  /** Broadcast 401 events to `onAdminUnauthorized` listeners (default: true). */
  broadcastUnauthorized?: boolean
  onSafeAuthRequired?: (ctx: ErrorContext) => Promise<boolean>
  shouldRetry?: RetryHook
  onError?: ErrorHook
  onErrorMessage?: (message: string, ctx: ErrorContext) => void
  fetch?: typeof globalThis.fetch
}

function resolveAuthTokenProvider(
  opts: Pick<AdminApiClientOptions, 'getAuthToken' | 'getToken'>,
): AuthTokenProvider | undefined {
  return opts.getAuthToken ?? opts.getToken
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
  const tokenProvider = resolveAuthTokenProvider(opts)

  return createClient({
    baseUrl: opts.baseUrl ?? '',
    headers: opts.headers,
    credentials: opts.credentials,
    timeoutMs: opts.timeoutMs,
    fetch: opts.fetch,
    getAuthToken: tokenProvider,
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
      if (opts.shouldRetry) {
        return opts.shouldRetry(ctx)
      }
      return false
    },
    onError: async (ctx) => {
      if (ctx.status === 401 && ctx.request.meta?.skipUnauthorized !== true) {
        if (opts.onUnauthorized) {
          await opts.onUnauthorized(ctx)
        }
        if (opts.broadcastUnauthorized !== false) {
          broadcastAdminUnauthorized(ctx)
        }
      }
      if (opts.onError) {
        await opts.onError(ctx)
      }
      if (ctx.request.meta?.silent === true) {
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

/**
 * Extracts a filename from a `Content-Disposition` header (supports RFC 5987 `filename*` and `filename`).
 */
export function parseContentDispositionFilename(
  headerValue: string | null | undefined,
): string | null {
  if (!headerValue)
    return null
  const utf8Match = /filename\*\s*=\s*UTF-8''([^;]+)/i.exec(headerValue)
  if (utf8Match?.[1]) {
    try {
      return decodeURIComponent(utf8Match[1].trim().replace(/^"|"$/g, ''))
    }
    catch {
      return utf8Match[1].trim().replace(/^"|"$/g, '')
    }
  }
  const plainMatch = /filename\s*=\s*"([^"]+)"|filename\s*=\s*([^;]+)/i.exec(headerValue)
  const raw = plainMatch?.[1] ?? plainMatch?.[2]
  return raw
    ? raw.trim()
    : null
}

function buildUrlWithQuery(
  baseUrl: string,
  path: string,
  query?: Record<string, unknown>,
  filterQueryValue: (key: string, value: unknown) => boolean = defaultFilterQueryValue,
): string {
  let baseEnd = baseUrl.length
  while (baseEnd > 0 && baseUrl[baseEnd - 1] === '/') {
    baseEnd -= 1
  }
  const normalizedBase = baseUrl.slice(0, baseEnd)
  const pathPart = path.startsWith('/')
    ? path
    : `/${path}`
  const normalizedPath = /^https?:\/\//i.test(path)
    ? path
    : `${normalizedBase}${pathPart}`
  if (!query)
    return normalizedPath
  const usp = new URLSearchParams()
  for (const [key, value] of Object.entries(query)) {
    if (value === undefined || value === null)
      continue
    if (Array.isArray(value)) {
      for (const item of value) {
        if (item === undefined || item === null)
          continue
        if (!filterQueryValue(key, item))
          continue
        usp.append(key, String(item))
      }
    }
    else {
      if (!filterQueryValue(key, value))
        continue
      usp.set(key, String(value))
    }
  }
  const qs = usp.toString()
  if (!qs)
    return normalizedPath
  return normalizedPath.includes('?')
    ? `${normalizedPath}&${qs}`
    : `${normalizedPath}?${qs}`
}

async function resolveAuthHeader(
  opts: AdminApiClientOptions,
  headers: Record<string, string>,
): Promise<void> {
  const tokenProvider = resolveAuthTokenProvider(opts)
  if (!tokenProvider)
    return
  const headerName = opts.authHeaderName ?? 'Authorization'
  const target = headerName.toLowerCase()
  if (Object.keys(headers).some(k => k.toLowerCase() === target)) {
    return
  }
  const token = await tokenProvider()
  if (!token || token.length === 0)
    return
  const scheme
    = opts.authScheme ?? (target === 'authorization'
      ? 'Bearer'
      : '')
  headers[headerName]
    = scheme.length > 0 && !token.startsWith(`${scheme} `)
      ? `${scheme} ${token}`
      : token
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

/**
 * Creates binary/multipart/raw-proxy helpers sharing the same auth, 401 broadcast,
 * 403 `SAFE_AUTH_REQUIRED` replay, and RFC 9457 `ProblemDetails` conventions as `createAdminApiClient`.
 */
export function createAdminRawClient(
  opts: AdminApiClientOptions = {},
): AdminRawClient {
  const fetchImpl = opts.fetch ?? globalThis.fetch
  const baseUrl = opts.baseUrl ?? ''
  const maxRetries = Math.max(0, opts.maxRetries ?? 1)
  const filterQuery = opts.filterQueryValue ?? defaultFilterQueryValue

  async function executeRaw(
    method: string,
    path: string,
    body: BodyInit | undefined,
    reqOpts?: RawRequestOptions,
  ): Promise<Response> {
    const url = buildUrlWithQuery(baseUrl, path, reqOpts?.query, filterQuery)
    const isNonReplayableStream
      = typeof ReadableStream !== 'undefined' && body instanceof ReadableStream

    for (let attempt = 0; ; attempt++) {
      const headers: Record<string, string> = {
        ...(opts.headers ?? {}),
        ...(reqOpts?.headers ?? {}),
      }
      await resolveAuthHeader(opts, headers)

      const reqCtx: RequestContext = {
        method,
        path,
        url,
        headers,
        signal: reqOpts?.signal,
        meta: reqOpts?.meta
          ? { ...reqOpts.meta }
          : undefined,
      }
      if (opts.onRequest) {
        await opts.onRequest(reqCtx)
      }

      const retryAllowed
        = attempt < maxRetries
          && reqCtx.meta?.disableRetry !== true
          && !isNonReplayableStream
          && !reqOpts?.signal?.aborted

      const init: RequestInit = {
        method: reqCtx.method,
        headers: reqCtx.headers,
      }
      if (body !== undefined)
        init.body = body
      if (reqCtx.signal !== undefined)
        init.signal = reqCtx.signal
      const credentials = reqOpts?.credentials ?? opts.credentials
      if (credentials !== undefined)
        init.credentials = credentials

      let resp: Response
      try {
        resp = await fetchImpl(reqCtx.url, init)
      }
      catch (err) {
        const errCtx: ErrorContext = {
          request: reqCtx,
          status: 0,
          problem: null,
          error: err,
          attempt,
        }
        if (
          retryAllowed
          && opts.shouldRetry
          && (await opts.shouldRetry(errCtx))
        ) {
          continue
        }
        await dispatchRawError(errCtx)
        throw err
      }

      if (opts.onResponse) {
        await opts.onResponse(resp, reqCtx)
      }

      if (!resp.ok) {
        const problem = await readProblemDetails(
          typeof resp.clone === 'function'
            ? resp.clone()
            : resp,
        )
        const httpErr = new CialloHttpError(
          resp.status,
          problem,
          `HTTP ${resp.status}`,
        )
        const errCtx: ErrorContext = {
          request: reqCtx,
          status: resp.status,
          problem,
          response: resp,
          error: httpErr,
          attempt,
        }
        if (retryAllowed) {
          let shouldReplay = false
          if (
            errCtx.status === 403
            && errCtx.problem?.code === SAFE_AUTH_REQUIRED_CODE
            && opts.onSafeAuthRequired
          ) {
            try {
              shouldReplay = Boolean(await opts.onSafeAuthRequired(errCtx))
            }
            catch {
              shouldReplay = false
            }
          }
          else if (opts.shouldRetry) {
            shouldReplay = Boolean(await opts.shouldRetry(errCtx))
          }
          if (shouldReplay) {
            continue
          }
        }
        await dispatchRawError(errCtx)
        throw httpErr
      }

      return resp
    }
  }

  async function dispatchRawError(ctx: ErrorContext): Promise<void> {
    if (ctx.status === 401 && ctx.request.meta?.skipUnauthorized !== true) {
      if (opts.onUnauthorized) {
        await opts.onUnauthorized(ctx)
      }
      if (opts.broadcastUnauthorized !== false) {
        broadcastAdminUnauthorized(ctx)
      }
    }
    if (opts.onError) {
      await opts.onError(ctx)
    }
    if (ctx.request.meta?.silent === true) {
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
  }

  return {
    async uploadFile<T = unknown>(
      path: string,
      formData: FormData,
      requestOptions?: RawRequestOptions,
    ): Promise<T> {
      const headers = {
        ...(requestOptions?.headers ?? {}),
      }
      for (const key of Object.keys(headers)) {
        if (key.toLowerCase() === 'content-type') {
          delete headers[key]
        }
      }
      const resp = await executeRaw('POST', path, formData, {
        ...requestOptions,
        headers,
      })
      return readJsonOrThrow<T>(resp)
    },

    async fetchBlob(
      path: string,
      requestOptions?: RawRequestOptions,
    ): Promise<BlobFetchResult> {
      const resp = await executeRaw('GET', path, undefined, requestOptions)
      const blob = await resp.blob()
      const contentType
        = resp.headers.get('content-type')
          || blob.type
          || 'application/octet-stream'
      const filename = parseContentDispositionFilename(
        resp.headers.get('content-disposition'),
      )
      return {
        blob,
        contentType,
        filename,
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
      const method = (init.method ?? 'GET').toUpperCase()
      const headers: Record<string, string> = {
        ...(opts.headers ?? {}),
        ...(init.headers ?? {}),
      }
      if (init.responseMode) {
        headers['X-Proxy-Response-Mode'] = init.responseMode
      }
      await resolveAuthHeader(opts, headers)

      let payload: BodyInit | undefined
      if (init.body !== undefined && init.body !== null) {
        if (
          typeof init.body === 'string'
          || init.body instanceof URLSearchParams
          || (typeof FormData !== 'undefined' && init.body instanceof FormData)
          || (typeof Blob !== 'undefined' && init.body instanceof Blob)
          || init.body instanceof ArrayBuffer
          || ArrayBuffer.isView(init.body)
          || (typeof ReadableStream !== 'undefined'
            && init.body instanceof ReadableStream)
        ) {
          payload = init.body as BodyInit
        }
        else {
          if (
            !Object.keys(headers).some(
              k => k.toLowerCase() === 'content-type',
            )
          ) {
            headers['Content-Type'] = 'application/json'
          }
          payload = JSON.stringify(init.body)
        }
      }

      const url = buildUrlWithQuery(baseUrl, path, init.query, filterQuery)
      const fetchInit: RequestInit = {
        method,
        headers,
      }
      if (payload !== undefined)
        fetchInit.body = payload
      if (init.signal !== undefined)
        fetchInit.signal = init.signal
      const credentials = init.credentials ?? opts.credentials
      if (credentials !== undefined)
        fetchInit.credentials = credentials

      const resp = await fetchImpl(url, fetchInit)
      const upstreamRaw = resp.headers.get('x-proxy-upstream-status')
      const upstreamStatus
        = upstreamRaw !== null && /^\d+$/.test(upstreamRaw.trim())
          ? Number(upstreamRaw.trim())
          : null

      return {
        ok: resp.ok,
        status: resp.status,
        headers: resp.headers,
        contentType:
          resp.headers.get('content-type') || 'application/octet-stream',
        traceId: resp.headers.get('x-trace-id'),
        proxyCache: resp.headers.get('x-proxy-cache'),
        upstreamStatus,
        response: resp,
      }
    },

    async sendActionBeacon(path: string, payload: unknown): Promise<boolean> {
      try {
        const headers: Record<string, string> = {
          ...(opts.headers ?? {}),
          'Content-Type': 'application/json',
        }
        await resolveAuthHeader(opts, headers)
        const url = buildUrlWithQuery(baseUrl, path, undefined, filterQuery)
        const resp = await fetchImpl(url, {
          method: 'POST',
          headers,
          body: JSON.stringify(payload),
          keepalive: true,
          credentials: opts.credentials,
        })
        return resp.ok
      }
      catch {
        return false
      }
    },
  }
}
