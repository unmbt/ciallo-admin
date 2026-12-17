import {
  computed,
  getCurrentScope,
  onScopeDispose,
  ref,

  shallowRef,
} from 'vue'
import type { Ref } from 'vue'
import type {
  DictCodes,
  DictFetcher,
  DictItemOption,
  DictMap,
  DictRefsResult,
  DictSource,
} from '../types/dict'

interface DictPendingRequest {
  promise: Promise<DictItemOption[]>
  resolve: (items: DictItemOption[]) => void
  reject: (reason: unknown) => void
}

type DictBatch = [string, DictPendingRequest][]

export interface UseDictReturn extends DictSource {
  dictMap: Ref<Partial<DictMap>>
  clearDict: () => void
  getLabel: (code: string, value: string | number | null | undefined, fallback?: string) => string
}

/**
 * Creates a reactive dictionary cache with microtask batching and generation-based invalidation.
 */
function hasOwnKey(obj: object, key: string): boolean {
  return Object.hasOwn(obj, key)
}

export function useDict(fetcher: DictFetcher): UseDictReturn {
  const dictMap = ref<Partial<DictMap>>({})
  const pending = new Map<string, DictPendingRequest>()
  const queued = new Map<string, DictPendingRequest>()
  let generation = 0

  function assertCurrent(requestGeneration: number): void {
    if (requestGeneration !== generation) {
      throw new Error('Dictionary request invalidated; please reload')
    }
  }

  async function fetchBatch(batch: DictBatch): Promise<void> {
    try {
      const data = await fetcher(batch.map(([code]) => code))
      for (const [code] of batch) {
        if (!hasOwnKey(data, code) || !Array.isArray(data[code])) {
          throw new Error(`Dictionary response missing valid list for code: ${code}`)
        }
      }
      for (const [code, entry] of batch) {
        if (pending.get(code) === entry) {
          dictMap.value = { ...dictMap.value, [code]: data[code] }
          entry.resolve(data[code])
        }
      }
    }
    catch (error) {
      for (const [code, entry] of batch) {
        if (pending.get(code) === entry) {
          entry.reject(error)
        }
      }
    }
    finally {
      for (const [code, entry] of batch) {
        if (pending.get(code) === entry) {
          pending.delete(code)
        }
      }
    }
  }

  function flush(): void {
    const batch = [...queued]
    queued.clear()
    const maxBatchCodes = 100
    for (let i = 0; i < batch.length; i += maxBatchCodes) {
      void fetchBatch(batch.slice(i, i + maxBatchCodes))
    }
  }

  function loadDict(code: string): Promise<DictItemOption[]> {
    if (hasOwnKey(dictMap.value, code)) {
      return Promise.resolve(dictMap.value[code] ?? [])
    }
    const existing = pending.get(code)
    if (existing) {
      return existing.promise
    }

    let resolve!: DictPendingRequest['resolve']
    let reject!: DictPendingRequest['reject']
    const promise = new Promise<DictItemOption[]>((onResolve, onReject) => {
      resolve = onResolve
      reject = onReject
    })
    const entry: DictPendingRequest = { promise, resolve, reject }
    pending.set(code, entry)
    queued.set(code, entry)
    if (queued.size === 1) {
      queueMicrotask(flush)
    }
    return promise
  }

  async function getDict<Code extends string>(
    codes: DictCodes<Code>,
  ): Promise<DictMap<Code>> {
    const requestGeneration = generation
    const uniqueCodes = [
      ...new Set(typeof codes === 'string'
        ? [codes]
        : codes),
    ]
    if (uniqueCodes.length === 0) {
      return {} as DictMap<Code>
    }
    const settled = await Promise.allSettled(
      uniqueCodes.map(code => loadDict(code)),
    )
    assertCurrent(requestGeneration)

    const failed = settled.filter(
      (result): result is PromiseRejectedResult => result.status === 'rejected',
    )
    if (failed.length > 0 && failed.length === settled.length) {
      throw failed[0].reason
    }

    const entries = settled.map(
      (result, index) =>
        [
          uniqueCodes[index],
          result.status === 'fulfilled'
            ? result.value
            : [],
        ] as const,
    )
    return Object.fromEntries(entries) as DictMap<Code>
  }

  function clearDict(): void {
    generation += 1
    dictMap.value = {}
    const error = new Error('Dictionary request invalidated; please reload')
    for (const entry of pending.values()) {
      entry.reject(error)
    }
    pending.clear()
    queued.clear()
  }

  function getLabel(
    code: string,
    value: string | number | null | undefined,
    fallback = '-',
  ): string {
    if (value === null || value === undefined || value === '')
      return fallback
    const list = dictMap.value[code]
    if (!list)
      return String(value)
    const target = String(value)
    const hit = list.find(item => item.value === target)
    return hit
      ? hit.label
      : String(value)
  }

  return {
    dictMap,
    getDict,
    clearDict,
    getLabel,
  }
}

/**
 * Immediately triggers loading for a static set of dictionary codes and exposes
 * per-code reactive `ComputedRef<DictItemOption[]>` properties plus `$loading`, `$error`, and `$reload`.
 */
export function useDictRefs<const Code extends string>(
  codes: readonly Code[],
  source: DictSource,
): DictRefsResult<Code> {
  const requested = [
    ...new Set(codes),
  ]
  if (requested.some(code => code.startsWith('$'))) {
    throw new Error('Dictionary codes must not start with "$"')
  }

  const loading = ref(false)
  const error = shallowRef<unknown>(null)
  let disposed = false
  let requestId = 0

  if (getCurrentScope()) {
    onScopeDispose(() => {
      disposed = true
    })
  }

  async function reload(): Promise<DictMap<Code>> {
    const current = ++requestId
    loading.value = true
    error.value = null
    try {
      return await source.getDict(requested)
    }
    catch (cause) {
      if (!disposed && current === requestId) {
        error.value = cause
      }
      throw cause
    }
    finally {
      if (!disposed && current === requestId) {
        loading.value = false
      }
    }
  }

  const lists = Object.fromEntries(
    requested.map(code => [
      code,
      computed<DictItemOption[]>(() => {
        const map = source.dictMap.value
        return hasOwnKey(map, code)
          ? (map[code] ?? [])
          : []
      }),
    ]),
  )

  void reload().catch(() => {})

  return {
    ...lists,
    $loading: computed(() => loading.value),
    $error: computed(() => error.value),
    $reload: reload,
  } as DictRefsResult<Code>
}

/**
 * Adapts a single-code lookup fetcher (e.g. `client.lookup.dictByCodePage`)
 * into a batch `DictFetcher` consumable by `useDict`.
 */
export function createDictLookupFetcher(
  fetchByCode: (code: string) => Promise<readonly DictItemOption[]>,
): DictFetcher {
  return async (codes: readonly string[]): Promise<DictMap> => {
    const settled: Array<[string, DictItemOption[]]> = await Promise.all(
      codes.map(async (code): Promise<[string, DictItemOption[]]> => [
        code,
        [
          ...(await fetchByCode(code)),
        ],
      ]),
    )
    return Object.fromEntries(settled)
  }
}
