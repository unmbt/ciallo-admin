import assert from 'node:assert/strict'
import { describe, it } from 'node:test'
import {
  classifyFilePreview,
  computePagination,
  createAuthTokenManager,
  createBehaviorQueue,
  createMemoryStorage,
  createStorage,
  fileExtension,
  filterTreeByKeyword,
  findTreeAncestors,
  findTreeNode,
  flattenTree,
  formatAmount,
  formatDate,
  formatDateTime,
  formatDuration,
  formatFileSize,
  formatProblemMessage,
  formatTimestamp,
  getExpandableTreeKeys,
  getNavMenuKey,
  getRouteKey,
  isImageFile,
  isRoutePermitted,
  isValidCodeIdentifier,
  isValidCronExpression,
  isValidEmail,
  isValidHttpUrl,
  isValidPhoneCN,
  isValidSafeRoutePath,
  isValidUsername,
  listToTree,
  matchesFileAccept,
  matchPermission,
  normalizeMenuLocation,
  normalizePageQuery,
  normalizePageResult,
  normalizePath,
  parseSafeInt,
  permits,
  validateUploadFiles,
} from '../src/index'

describe('format utilities', () => {
  it('formats RFC 9457 ProblemDetails messages and timestamps', () => {
    assert.equal(formatProblemMessage(null), 'Unexpected error')
    assert.equal(
      formatProblemMessage({
        type: 'about:blank',
        title: 'Forbidden',
        status: 403,
        detail: 'Permission denied',
        code: 'FORBIDDEN',
        trace_id: 'tr-42',
      }),
      'Permission denied (trace: tr-42)',
    )
    assert.equal(formatTimestamp(0), '-')
    assert.equal(formatTimestamp('invalid'), '-')
    assert.notEqual(formatTimestamp('1700000000000'), '-')
  })

  it('formats dates, file sizes, durations, amounts, and safe ints', () => {
    const dt = new Date(2026, 3, 5, 9, 4, 7)
    assert.equal(formatDate(dt), '2026-04-05')
    assert.equal(formatDateTime(dt), '2026-04-05 09:04:07')
    assert.equal(formatDate(null), '-')

    assert.equal(formatFileSize(0), '0 B')
    assert.equal(formatFileSize(512), '512 B')
    assert.equal(formatFileSize(1536), '1.5 KB')
    assert.equal(formatFileSize(String(2 * 1024 * 1024)), '2.0 MB')
    assert.equal(formatFileSize(null), '-')

    assert.equal(formatDuration(250), '250ms')
    assert.equal(formatDuration(1500), '1.50s')
    assert.equal(formatDuration(125_000), '2m 5s')
    assert.equal(formatDuration(3_665_000), '1h 1m 5s')

    assert.equal(formatAmount(1234.5, 'en-US'), '1,234.50')
    assert.equal(parseSafeInt('128'), 128)
    assert.equal(parseSafeInt('-5', 10), 10)
    assert.equal(parseSafeInt('90071992547409931234', 0), 0)
  })
})

describe('pagination utilities', () => {
  it('normalizes page query bounds and PageResult<T>', () => {
    assert.deepEqual(normalizePageQuery({ pageNum: 0, pageSize: 999 }), {
      pageNum: 1,
      pageSize: 200,
    })
    assert.deepEqual(computePagination(2, 20, '45'), {
      pageNum: 2,
      pageSize: 20,
      totalCount: 45,
      totalPages: 3,
      hasPrev: true,
      hasNext: true,
    })
    const res = normalizePageResult({
      pageNum: 1,
      pageSize: 10,
      totalCount: '2',
      records: [
        { id: '1' },
        { id: '2' },
      ],
    })
    assert.equal(res.records.length, 2)
    assert.equal(res.pagination.totalPages, 1)
    assert.equal(res.pagination.hasNext, false)
  })
})

describe('tree utilities', () => {
  interface Item {
    id: string
    parentId: string
    name: string
    sort: number
  }

  const flat: Item[] = [
    {
      id: '90071992547409931',
      parentId: '0',
      name: 'System',
      sort: 2,
    },
    {
      id: '90071992547409932',
      parentId: '90071992547409931',
      name: 'Users',
      sort: 2,
    },
    {
      id: '90071992547409933',
      parentId: '90071992547409931',
      name: 'Roles',
      sort: 1,
    },
    {
      id: '90071992547409934',
      parentId: '0',
      name: 'Home',
      sort: 1,
    },
  ]

  it('builds sorted tree preserving Int64 string IDs and supports ancestors, filter, flatten, expandable keys', () => {
    const tree = listToTree(flat, {
      sortBy: (a, b) => a.sort - b.sort,
    })
    assert.equal(tree.length, 2)
    assert.equal(tree[0].name, 'Home')
    assert.equal(tree[1].name, 'System')
    assert.deepEqual(
      tree[1].children.map(c => c.name),
      ['Roles', 'Users'],
    )

    assert.equal(flattenTree(tree).length, 4)
    assert.equal(findTreeNode(tree, '90071992547409932')?.name, 'Users')
    assert.deepEqual(
      findTreeAncestors(tree, '90071992547409932').map(n => n.name),
      ['System', 'Users'],
    )
    assert.deepEqual(
      findTreeAncestors(tree, '90071992547409932', false).map(n => n.name),
      ['System'],
    )

    const filtered = filterTreeByKeyword(tree, 'user', (node, kw) =>
      node.name.toLowerCase().includes(kw))
    assert.equal(filtered.length, 1)
    assert.equal(filtered[0].name, 'System')
    assert.deepEqual(
      filtered[0].children.map(c => c.name),
      ['Users'],
    )
    assert.deepEqual(getExpandableTreeKeys(tree), ['90071992547409931'])
  })

  it('handles cyclic parent references without infinite loops', () => {
    const cyclic = [
      { id: '1', parentId: '2', name: 'A' },
      { id: '2', parentId: '1', name: 'B' },
      { id: '3', parentId: '3', name: 'Self' },
    ]
    const tree = listToTree(cyclic)
    assert.equal(flattenTree(tree).length, 3)
  })
})

describe('storage and authToken utilities', () => {
  it('persists typed values with prefix-scoped clear and cleans corrupt entries', () => {
    const backing = createMemoryStorage()
    backing.setItem('other_app_key', '"keep"')

    const stg = createStorage<{ flag: boolean, count: number }>(
      'local',
      'pc_',
      backing,
    )
    stg.set('flag', false)
    stg.set('count', 7)
    assert.equal(stg.get('flag'), false)
    assert.equal(stg.get('count'), 7)
    assert.equal(stg.has('flag'), true)

    backing.setItem('pc_count', '{not-json')
    assert.equal(stg.get('count'), null)
    assert.equal(stg.has('count'), false)

    stg.clear()
    assert.equal(stg.get('flag'), null)
    assert.equal(backing.getItem('other_app_key'), '"keep"')
  })

  it('manages auth tokens with expiry checks and subscriber broadcasts', () => {
    const backing = createMemoryStorage()
    const mgr = createAuthTokenManager({ prefix: 'test_', storage: backing })
    const seen: Array<string | null> = []
    const unsub = mgr.subscribe(t => seen.push(t))

    const future = Date.now() + 60_000
    mgr.setToken('abc.def', future)
    assert.equal(mgr.getToken(), 'abc.def')
    assert.equal(mgr.getAuthorizationHeader(), 'Bearer abc.def')
    assert.equal(mgr.hasValidToken(), true)
    assert.equal(mgr.isTokenExpired(future + 1), true)

    mgr.clearToken()
    assert.equal(mgr.getToken(), null)
    assert.deepEqual(seen, ['abc.def', null])
    unsub()
  })
})

describe('permission and menuRoute utilities', () => {
  it('matches exact, wildcard, and prefix permissions', () => {
    assert.equal(matchPermission(['system:user:*'], 'system:user:create'), true)
    assert.equal(matchPermission(['system:user:*'], 'system:role:create'), false)
    assert.equal(matchPermission(['*:*'], 'system:user:query'), true)
    assert.equal(permits(['system:user:query'], ['system:user:query', 'system:user:create'], false, false), true)
    assert.equal(permits(['system:user:query'], ['system:user:query', 'system:user:create'], false, true), false)
    assert.equal(permits([], 'system:user:delete', true), true)
  })

  it('normalizes menu locations and checks route permissions', () => {
    assert.equal(normalizePath('/system/users///'), '/system/users')
    assert.equal(
      normalizeMenuLocation('/system/logs?b=2&a=1#top'),
      '/system/logs?a=1&b=2',
    )
    assert.notEqual(
      normalizeMenuLocation('/system/logs?flag'),
      normalizeMenuLocation('/system/logs?flag='),
    )
    assert.equal(
      getRouteKey({
        path: '/system/users/',
        query: { status: '1', keyword: 'a' },
      }),
      '/system/users?keyword=a&status=1',
    )
    assert.equal(
      getNavMenuKey({ id: '10', routePath: '/system/users/', isExternal: 0 }),
      '/system/users',
    )
    assert.equal(
      getNavMenuKey({ id: '11', routePath: 'https://example.com', isExternal: 1 }),
      'menu-11',
    )

    const navMenus = [
      {
        id: '1',
        routePath: null,
        children: [
          { id: '2', routePath: '/system/users', isExternal: 0 },
        ],
      },
    ]
    assert.equal(
      isRoutePermitted({
        path: '/system/users',
        requiredPermissions: 'system:user:query',
        grantedPermissions: ['system:user:query'],
        navMenus,
      }),
      true,
    )
    assert.equal(
      isRoutePermitted({
        path: '/system/roles',
        grantedPermissions: ['system:user:query'],
        navMenus,
      }),
      false,
    )
  })
})

describe('validation and behaviorQueue utilities', () => {
  it('validates identifiers, urls, paths, cron, and upload files', () => {
    assert.equal(isValidUsername('admin_01'), true)
    assert.equal(isValidUsername('a'), false)
    assert.equal(isValidCodeIdentifier('sys:user_status'), true)
    assert.equal(isValidEmail('ops@example.com'), true)
    assert.equal(isValidPhoneCN('13800138000'), true)
    assert.equal(isValidHttpUrl('https://api.example.com/v1'), true)
    assert.equal(isValidHttpUrl('javascript:alert(1)'), false)
    assert.equal(isValidSafeRoutePath('/proxy/orders/list'), true)
    assert.equal(isValidSafeRoutePath('/proxy/../secret'), false)
    assert.equal(isValidCronExpression('*/15 * * * *'), true)
    assert.equal(isValidCronExpression('0 */5 * * * *'), true)
    assert.equal(isValidCronExpression('* * *'), false)

    assert.equal(fileExtension('/a/b/Archive.Tar.GZ?v=1'), 'gz')
    assert.equal(isImageFile('photo.webp'), true)
    assert.equal(classifyFilePreview({ filename: 'doc.pdf', contentType: 'application/pdf' }), 'pdf')
    assert.equal(classifyFilePreview({ filename: 'data.json', contentType: 'application/json' }), 'text')
    assert.equal(classifyFilePreview({ filename: 'app.zip', contentType: 'application/zip' }), 'download')

    const okFile = new File(['abc'], 'a.png', { type: 'image/png' })
    const emptyFile = new File([], 'empty.png', { type: 'image/png' })
    const badType = new File(['abc'], 'bad.exe', { type: 'application/octet-stream' })

    assert.equal(matchesFileAccept(okFile, 'image/*,.pdf'), true)
    assert.equal(matchesFileAccept(badType, 'image/*,.pdf'), false)

    const validated = validateUploadFiles([okFile, emptyFile, badType], {
      accept: 'image/*',
      remaining: 2,
      maxSizeMb: 5,
    })
    assert.equal(validated.accepted.length, 1)
    assert.equal(validated.rejected.length, 2)
  })

  it('buffers and flushes behavior events per session and drops on identity switch', async () => {
    let currentUser = 'user-1'
    const sent: Array<{ events: string[], identity: string }> = []

    const queue = createBehaviorQueue<string>({
      identity: () => currentUser,
      batchSize: 2,
      maxSize: 5,
      send: async (events, identity) => {
        sent.push({ events, identity })
      },
    })

    queue.push('ev-1')
    assert.equal(queue.size(), 1)
    queue.push('ev-2')
    await Promise.resolve()
    assert.equal(sent.length, 1)
    assert.deepEqual(sent[0], {
      events: ['ev-1', 'ev-2'],
      identity: 'user-1',
    })

    queue.push('ev-3')
    assert.equal(queue.size(), 1)
    currentUser = 'user-2'
    await queue.flush()
    assert.equal(queue.size(), 0)
    assert.equal(sent.length, 1)
    queue.dispose()
  })
})
