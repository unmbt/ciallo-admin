import assert from 'node:assert/strict'
import { describe, it } from 'vitest'
import {
  CialloHttpError,
  createAdminApiClient,
  createAdminRawClient,

  extractProblemDetails,
  extractProblemMessage,
  isSafeAuthRequired,
  isUnauthorizedError,
  onAdminUnauthorized,
  parseContentDispositionFilename,

  SAFE_AUTH_REQUIRED_CODE,
} from '../src/index'
import type { ErrorContext, ProblemDetails } from '../src/index'

function jsonResponse(body: unknown, status = 200, headers: Record<string, string> = {}): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'content-type': 'application/json', ...headers },
  })
}

function problemResponse(problem: ProblemDetails, headers: Record<string, string> = {}): Response {
  return new Response(JSON.stringify(problem), {
    status: problem.status,
    headers: { 'content-type': 'application/problem+json', ...headers },
  })
}

describe('problemDetails helpers', () => {
  it('extracts ProblemDetails from CialloHttpError, ApiResult, ErrorContext, and cause chain', () => {
    const problem: ProblemDetails = {
      type: 'https://ciallo.dev/problems/conflict',
      title: 'Conflict',
      status: 409,
      detail: 'Username already exists',
      code: 'CONFLICT',
      trace_id: 'trace-123',
    }
    const httpErr = new CialloHttpError(409, problem, 'HTTP 409')
    const wrapped = new Error('wrapper', { cause: httpErr })

    assert.deepEqual(extractProblemDetails(problem), problem)
    assert.deepEqual(extractProblemDetails(httpErr), problem)
    assert.deepEqual(extractProblemDetails({ ok: false, status: 409, problem }), problem)
    assert.deepEqual(extractProblemDetails(wrapped), problem)
    assert.equal(extractProblemDetails(new Error('plain')), null)

    assert.equal(extractProblemMessage(httpErr), 'Username already exists')
    assert.equal(extractProblemMessage(new Error('boom')), 'boom')
    assert.equal(extractProblemMessage(null, 'fallback'), 'fallback')
  })

  it('detects 403 SAFE_AUTH_REQUIRED and 401 UNAUTHORIZED', () => {
    const safeProblem: ProblemDetails = {
      type: 'about:blank',
      title: 'Forbidden',
      status: 403,
      detail: 'Safe auth required',
      code: SAFE_AUTH_REQUIRED_CODE,
    }
    const unauthProblem: ProblemDetails = {
      type: 'about:blank',
      title: 'Unauthorized',
      status: 401,
      detail: 'Session expired',
      code: 'UNAUTHORIZED',
    }

    assert.equal(isSafeAuthRequired(safeProblem), true)
    assert.equal(isSafeAuthRequired(new CialloHttpError(403, safeProblem, '403')), true)
    assert.equal(isSafeAuthRequired(unauthProblem), false)

    assert.equal(isUnauthorizedError(unauthProblem), true)
    assert.equal(isUnauthorizedError(new CialloHttpError(401, null, '401')), true)
    assert.equal(isUnauthorizedError(safeProblem), false)
  })

  it('parses Content-Disposition filename and RFC 5987 filename*', () => {
    assert.equal(
      parseContentDispositionFilename('attachment; filename="report.csv"'),
      'report.csv',
    )
    assert.equal(
      parseContentDispositionFilename('attachment; filename*=UTF-8\'\'%E6%B5%8B%E8%AF%95.pdf'),
      '测试.pdf',
    )
    assert.equal(parseContentDispositionFilename('inline'), null)
  })
})

describe('createAdminApiClient', () => {
  it('injects Bearer token via getAuthToken and strips empty query params', async () => {
    let seenUrl = ''
    let seenAuth = ''

    const client = createAdminApiClient({
      baseUrl: 'https://admin.example.test',
      getAuthToken: async () => 'tok-secret-1',
      fetch: async (input, init) => {
        seenUrl = String(input)
        const headers = new Headers(init?.headers)
        seenAuth = headers.get('authorization') ?? ''
        return jsonResponse({
          pageNum: 1,
          pageSize: 20,
          totalCount: '1',
          records: [],
        })
      },
    })

    const page = await client.systemUser.page({
      query: { pageNum: 1, pageSize: 20, keyword: '' },
    })

    assert.equal(page.totalCount, '1')
    assert.equal(seenAuth, 'Bearer tok-secret-1')
    assert.equal(seenUrl, 'https://admin.example.test/api/v1/system/users?pageNum=1&pageSize=20')
  })

  it('coordinates Eden onUnauthorized, suppresses onErrorMessage by default on 401, and honors meta.silent / skipUnauthorized', async () => {
    const broadcastEvents: ErrorContext[] = []
    const unsubscribe = onAdminUnauthorized((ctx) => {
      broadcastEvents.push(ctx)
    })

    const messages: string[] = []
    let callbackCount = 0

    try {
      // Default: suppressOnErrorWhenUnauthorized = true -> 401 triggers onUnauthorized + broadcast, NOT onErrorMessage
      const client = createAdminApiClient({
        baseUrl: 'https://admin.example.test',
        onUnauthorized: () => {
          callbackCount += 1
        },
        onErrorMessage: (msg) => {
          messages.push(msg)
        },
        fetch: async () =>
          problemResponse({
            type: 'about:blank',
            title: 'Unauthorized',
            status: 401,
            detail: 'Token expired',
            code: 'UNAUTHORIZED',
          }),
      })

      const resDefault = await client.safe.systemInfo.get()
      assert.equal(resDefault.ok, false)
      assert.equal(callbackCount, 1)
      assert.equal(broadcastEvents.length, 1)
      assert.equal(messages.length, 0)

      // skipUnauthorized: true (e.g. login form wrong credentials) skips onUnauthorized and delivers onErrorMessage
      const resSkipUnauth = await client.safe.systemInfo.get({
        meta: { skipUnauthorized: true },
      })
      assert.equal(resSkipUnauth.ok, false)
      assert.equal(callbackCount, 1)
      assert.equal(broadcastEvents.length, 1)
      assert.deepEqual(messages, ['Token expired'])

      // Explicit suppressOnErrorWhenUnauthorized: false invokes BOTH onUnauthorized and onErrorMessage (unless silent)
      const loudMessages: string[] = []
      const loudClient = createAdminApiClient({
        baseUrl: 'https://admin.example.test',
        suppressOnErrorWhenUnauthorized: false,
        onUnauthorized: () => {
          callbackCount += 1
        },
        onErrorMessage: (msg) => {
          loudMessages.push(msg)
        },
        fetch: async () =>
          problemResponse({
            type: 'about:blank',
            title: 'Unauthorized',
            status: 401,
            detail: 'Token expired',
            code: 'UNAUTHORIZED',
          }),
      })

      const resSilent = await loudClient.safe.systemInfo.get({
        meta: { silent: true },
      })
      assert.equal(resSilent.ok, false)
      assert.equal(callbackCount, 2)
      assert.equal(loudMessages.length, 0)

      const resLoud = await loudClient.safe.systemInfo.get()
      assert.equal(resLoud.ok, false)
      assert.equal(callbackCount, 3)
      assert.deepEqual(loudMessages, ['Token expired'])
    }
    finally {
      unsubscribe()
    }
  })

  it('replays once on 403 SAFE_AUTH_REQUIRED when onSafeAuthRequired resolves true', async () => {
    let calls = 0
    let safePromptCount = 0
    const errorMessages: string[] = []

    const client = createAdminApiClient({
      baseUrl: 'https://admin.example.test',
      getToken: () => 'tok-live',
      onSafeAuthRequired: async () => {
        safePromptCount += 1
        return true
      },
      onErrorMessage: (msg) => {
        errorMessages.push(msg)
      },
      fetch: async () => {
        calls += 1
        if (calls === 1) {
          return problemResponse({
            type: 'about:blank',
            title: 'Forbidden',
            status: 403,
            detail: 'Please confirm password',
            code: SAFE_AUTH_REQUIRED_CODE,
          })
        }
        return new Response(null, { status: 204 })
      },
    })

    await client.systemUser.delete({
      params: { id: '42' },
    })
    assert.equal(calls, 2)
    assert.equal(safePromptCount, 1)
    assert.equal(errorMessages.length, 0)
  })

  it('does not retry when onSafeAuthRequired cancels or throws', async () => {
    let calls = 0
    const errorMessages: string[] = []

    const client = createAdminApiClient({
      baseUrl: 'https://admin.example.test',
      onSafeAuthRequired: async () => {
        throw new Error('modal crashed')
      },
      onErrorMessage: (msg) => {
        errorMessages.push(msg)
      },
      fetch: async () => {
        calls += 1
        return problemResponse({
          type: 'about:blank',
          title: 'Forbidden',
          status: 403,
          detail: 'Safe auth required',
          code: SAFE_AUTH_REQUIRED_CODE,
        })
      },
    })

    const result = await client.safe.systemUser.delete({
      params: { id: '99' },
    })
    assert.equal(result.ok, false)
    assert.equal(calls, 1)
    assert.deepEqual(errorMessages, ['Safe auth required'])
  })
})

describe('createAdminRawClient', () => {
  it('uploads FormData with SAFE_AUTH_REQUIRED single replay', async () => {
    let attempts = 0
    let sawAuth = ''
    const raw = createAdminRawClient({
      baseUrl: 'https://admin.example.test',
      getAuthToken: () => 'tok-upload',
      onSafeAuthRequired: async () => true,
      fetch: async (_input, init) => {
        attempts += 1
        const headers = new Headers(init?.headers)
        sawAuth = headers.get('authorization') ?? ''
        assert.equal(headers.has('content-type'), false)
        if (attempts === 1) {
          return problemResponse({
            type: 'about:blank',
            title: 'Forbidden',
            status: 403,
            detail: 'Confirm safe password',
            code: SAFE_AUTH_REQUIRED_CODE,
          })
        }
        return jsonResponse({ id: '1001', originalFilename: 'demo.txt' }, 201)
      },
    })

    const fd = new FormData()
    fd.append('file', new Blob(['hello'], { type: 'text/plain' }), 'demo.txt')
    const uploaded = await raw.uploadFile<{ id: string, originalFilename: string }>(
      '/api/v1/system/files/upload',
      fd,
    )

    assert.equal(attempts, 2)
    assert.equal(sawAuth, 'Bearer tok-upload')
    assert.equal(uploaded.id, '1001')
  })

  it('fetches blob with Content-Disposition metadata and invokes raw proxy with headers', async () => {
    const raw = createAdminRawClient({
      baseUrl: 'https://admin.example.test',
      getAuthToken: () => 'tok-raw',
      fetch: async (input, init) => {
        const url = String(input)
        if (url.includes('/files/7/preview')) {
          return new Response('csv,data', {
            status: 200,
            headers: {
              'content-type': 'text/csv; charset=utf-8',
              'content-disposition': 'inline; filename="regions.csv"',
              'etag': '"abc123"',
            },
          })
        }
        const headers = new Headers(init?.headers)
        assert.equal(headers.get('x-proxy-response-mode'), 'RAW')
        return new Response('{"ok":true}', {
          status: 200,
          headers: {
            'content-type': 'application/json',
            'x-trace-id': 'tr-9',
            'x-proxy-cache': 'HIT',
            'x-proxy-upstream-status': '200',
          },
        })
      },
    })

    const blobRes = await raw.fetchBlob('/api/v1/system/files/7/preview')
    assert.equal(blobRes.filename, 'regions.csv')
    assert.equal(blobRes.etag, '"abc123"')
    assert.equal(await blobRes.blob.text(), 'csv,data')

    const proxyRes = await raw.invokeProxyRaw('/api/v1/service-proxy/demo/by-key/ping', {
      method: 'POST',
      responseMode: 'RAW',
      body: { hello: 'world' },
    })
    assert.equal(proxyRes.ok, true)
    assert.equal(proxyRes.traceId, 'tr-9')
    assert.equal(proxyRes.proxyCache, 'HIT')
    assert.equal(proxyRes.upstreamStatus, 200)
  })

  it('sendActionBeacon returns false on network failure without throwing and passes keepalive', async () => {
    let sawKeepalive = false
    let sawAuth = ''
    const rawOk = createAdminRawClient({
      baseUrl: 'https://admin.example.test',
      getAuthToken: () => 'tok-beacon',
      fetch: async (_input, init) => {
        sawKeepalive = init?.keepalive === true
        sawAuth = new Headers(init?.headers).get('authorization') ?? ''
        return new Response(null, { status: 204 })
      },
    })
    assert.equal(await rawOk.sendActionBeacon('/api/v1/system/logs/actions/events', { events: [] }), true)
    assert.equal(sawKeepalive, true)
    assert.equal(sawAuth, 'Bearer tok-beacon')

    const raw = createAdminRawClient({
      baseUrl: 'https://admin.example.test',
      fetch: async () => {
        throw new Error('offline')
      },
    })
    const ok = await raw.sendActionBeacon('/api/v1/system/logs/actions/events', { events: [] })
    assert.equal(ok, false)
  })

  it('invokeProxyRaw returns non-2xx responses without throwing and runs hooks/timeoutMs', async () => {
    let reqHookCalled = false
    let respHookCalled = false
    let errHookCalled = false
    const raw = createAdminRawClient({
      baseUrl: 'https://admin.example.test',
      onRequest: () => {
        reqHookCalled = true
      },
      onResponse: () => {
        respHookCalled = true
      },
      onError: () => {
        errHookCalled = true
      },
      fetch: async () =>
        problemResponse({
          type: 'about:blank',
          title: 'Conflict',
          status: 409,
          detail: 'Version mismatch',
          code: 'VERSION_CONFLICT',
        }, { 'x-trace-id': 'tr-409' }),
    })

    const res = await raw.invokeProxyRaw('/api/v1/system/jobs/1', {
      method: 'DELETE',
      query: { version: 3 },
      timeoutMs: 5000,
    })
    assert.equal(res.ok, false)
    assert.equal(res.status, 409)
    assert.equal(res.traceId, 'tr-409')
    assert.equal(reqHookCalled, true)
    assert.equal(respHookCalled, true)
    assert.equal(errHookCalled, true)
  })
})
