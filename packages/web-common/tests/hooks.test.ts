import assert from 'node:assert/strict'
import { describe, it } from 'node:test'
import { effectScope, ref } from 'vue'
import {
  createDictLookupFetcher,
  useBoolean,
  useDict,
  useDictRefs,
  useFilePreview,
  useLatestRequest,
  useLoading,
  usePagination,
  usePermission,
  useSubmit,
  useUploadQueue,
} from '../src/index'

function deferred<T>() {
  let resolve!: (value: T) => void
  let reject!: (reason?: unknown) => void
  const promise = new Promise<T>((res, rej) => {
    resolve = res
    reject = rej
  })
  return { promise, resolve, reject }
}

describe('usePermission, useBoolean, useLoading, usePagination', () => {
  it('evaluates permissions reactively with wildcards and superAdmin flag', () => {
    const perms = ref<string[]>(['system:user:*'])
    const isAdmin = ref(false)
    const checker = usePermission(perms, isAdmin)

    assert.equal(checker.isSuperAdmin.value, false)
    assert.equal(checker.hasPermission('system:user:create'), true)
    assert.equal(checker.hasPermission('system:role:delete'), false)
    assert.equal(
      checker.hasAllPermissions(['system:user:create', 'system:user:query']),
      true,
    )
    assert.equal(
      checker.hasAllPermissions(['system:user:create', 'system:role:query']),
      false,
    )

    isAdmin.value = true
    assert.equal(checker.isSuperAdmin.value, true)
    assert.equal(checker.hasPermission('system:role:delete'), true)
  })

  it('toggles useBoolean and guards useLoading.withLoading on reject', async () => {
    const b = useBoolean(false)
    b.toggle()
    assert.equal(b.bool.value, true)
    b.setFalse()
    assert.equal(b.bool.value, false)

    const { loading, withLoading } = useLoading()
    assert.equal(loading.value, false)
    await assert.rejects(
      () =>
        withLoading(async () => {
          assert.equal(loading.value, true)
          throw new Error('boom')
        }),
      /boom/,
    )
    assert.equal(loading.value, false)
  })

  it('tracks reactive server-side pagination state', () => {
    const pager = usePagination({ initialPageSize: 10 })
    assert.deepEqual(pager.queryParams.value, { pageNum: 1, pageSize: 10 })

    const records = pager.applyPageResult({
      pageNum: 2,
      pageSize: 10,
      totalCount: '35',
      records: ['a', 'b'],
    })
    assert.deepEqual(records, ['a', 'b'])
    assert.equal(pager.totalPages.value, 4)
    assert.equal(pager.hasPrev.value, true)
    assert.equal(pager.hasNext.value, true)

    pager.setPageSize(25)
    assert.equal(pager.pageNum.value, 1)
    assert.equal(pager.pageSize.value, 25)
    pager.reset()
    assert.equal(pager.totalCount.value, 0)
  })
})

describe('useSubmit and useLatestRequest', () => {
  it('prevents concurrent submissions, handles validation failure, and marks disposed scope stale', async () => {
    const scope = effectScope()
    const d = deferred<string>()
    let calls = 0

    const handle = scope.run(() =>
      useSubmit(
        async () => {
          calls += 1
          return d.promise
        },
        {
          validate: () => calls === 0,
        },
      ),
    )!

    const first = handle.submit()
    const second = await handle.submit()
    assert.equal(second.status, 'busy')
    assert.equal(handle.canClose(), false)

    d.resolve('saved')
    const firstResult = await first
    assert.deepEqual(firstResult, { status: 'success', data: 'saved' })
    assert.equal(handle.canClose(), true)

    const invalidResult = await handle.submit()
    assert.equal(invalidResult.status, 'invalid')
    assert.equal(calls, 1)

    scope.stop()
    const staleResult = await handle.submit()
    assert.equal(staleResult.status, 'stale')
  })

  it('discards stale out-of-order results in useLatestRequest', async () => {
    const scope = effectScope()
    const first = deferred<string>()
    const second = deferred<string>()
    const successes: string[] = []
    let call = 0

    const req = scope.run(() =>
      useLatestRequest(
        async () => {
          call += 1
          return call === 1
            ? first.promise
            : second.promise
        },
        {
          onSuccess: v => successes.push(v),
        },
      ),
    )!

    const p1 = req.run()
    const p2 = req.run()

    second.resolve('newer')
    first.resolve('older')

    assert.deepEqual(await p2, { status: 'success', data: 'newer' })
    assert.deepEqual(await p1, { status: 'stale' })
    assert.deepEqual(successes, ['newer'])
    assert.equal(req.loading.value, false)
    scope.stop()
  })
})

describe('useDict and useDictRefs', () => {
  it('batches concurrent dictionary lookups in one microtask, caches results, and invalidates on clearDict', async () => {
    const batches: string[][] = []
    const fetcher = createDictLookupFetcher(async (code) => {
      return [
        { id: '1', value: '1', label: `${code}:Enabled` },
        { id: '2', value: '0', label: `${code}:Disabled` },
      ]
    })

    const dict = useDict(async (codes) => {
      batches.push([...codes])
      return fetcher(codes)
    })

    const [a, b] = await Promise.all([
      dict.getDict('sys_user_status'),
      dict.getDict(['sys_gender', 'sys_user_status']),
    ])

    assert.equal(batches.length, 1)
    assert.deepEqual(batches[0].sort(), ['sys_gender', 'sys_user_status'])
    assert.equal(a.sys_user_status.length, 2)
    assert.equal(b.sys_gender.length, 2)
    assert.equal(dict.getLabel('sys_user_status', '1'), 'sys_user_status:Enabled')

    // Second lookup hits cache without calling fetcher
    await dict.getDict('sys_user_status')
    assert.equal(batches.length, 1)

    const scope = effectScope()
    const refs = scope.run(() => useDictRefs(['sys_user_status'] as const, dict))!
    assert.equal(refs.sys_user_status.value.length, 2)

    dict.clearDict()
    assert.equal(refs.sys_user_status.value.length, 0)
    await refs.$reload()
    assert.equal(batches.length, 2)
    assert.equal(refs.sys_user_status.value.length, 2)
    scope.stop()
  })
})

describe('useFilePreview and useUploadQueue', () => {
  it('classifies text and image previews and revokes object URLs on reload/dispose', async () => {
    const scope = effectScope()
    const preview = scope.run(() => useFilePreview())!

    await preview.load({
      filename: 'notes.txt',
      contentType: 'text/plain',
      fetchBlob: async () => ({
        blob: new Blob(['hello preview'], { type: 'text/plain' }),
      }),
    })
    assert.equal(preview.kind.value, 'text')
    assert.equal(preview.textContent.value, 'hello preview')
    assert.equal(preview.objectUrl.value, null)

    await preview.load({
      filename: 'avatar.png',
      contentType: 'image/png',
      fetchBlob: async () => ({
        blob: new Blob([
          new Uint8Array([137, 80, 78, 71]),
        ], { type: 'image/png' }),
      }),
    })
    assert.equal(preview.kind.value, 'image')
    assert.ok(preview.objectUrl.value?.startsWith('blob:'))

    scope.stop()
    assert.equal(preview.state.value, null)
    assert.equal(preview.objectUrl.value, null)
  })

  it('enforces bounded concurrency and supports retrying failed uploads', async () => {
    const scope = effectScope()
    let inFlight = 0
    let peakInFlight = 0
    let failOnce = true

    const queue = scope.run(() =>
      useUploadQueue<string>(async (file) => {
        inFlight += 1
        peakInFlight = Math.max(peakInFlight, inFlight)
        await new Promise(r => setTimeout(r, 10))
        inFlight -= 1
        if (file.name === 'b.txt' && failOnce) {
          failOnce = false
          throw new Error('transient error')
        }
        return `uploaded:${file.name}`
      }, 2),
    )!

    const files = [
      new File(['1'], 'a.txt'),
      new File(['2'], 'b.txt'),
      new File(['3'], 'c.txt'),
      new File(['4'], 'd.txt'),
    ]
    await queue.enqueue(files)

    assert.ok(peakInFlight <= 2)
    const failedItem = queue.items.value.find(i => i.name === 'b.txt')
    assert.equal(failedItem?.status, 'error')
    assert.ok(failedItem?.file)

    const okItem = queue.items.value.find(i => i.name === 'a.txt')
    assert.equal(okItem?.status, 'success')
    assert.equal(okItem?.file, undefined)

    await queue.retry(failedItem!.id)
    const retried = queue.items.value.find(i => i.name === 'b.txt')
    assert.equal(retried?.status, 'success')
    assert.equal(retried?.result, 'uploaded:b.txt')

    queue.clear()
    assert.equal(queue.items.value.length, 0)
    scope.stop()
  })
})
