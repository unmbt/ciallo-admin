import { createPinia, setActivePinia } from 'pinia'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { useDictStore } from '@/stores/dict'

const mocks = vi.hoisted(() => ({
  dictByCodes: vi.fn(),
  dictByCodePage: vi.fn(),
}))

vi.mock('@/api/client', () => ({
  api: {
    safe: {
      lookup: {
        dictByCodes: mocks.dictByCodes,
        dictByCodePage: mocks.dictByCodePage,
      },
    },
  },
}))

describe('useDictStore', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    setActivePinia(createPinia())
  })

  it('normalizes batch dictionary responses, caches entries, and resolves labels', async () => {
    mocks.dictByCodes.mockResolvedValueOnce({
      ok: true,
      data: {
        status: [
          {
            id: 1,
            value: '1',
            name: 'Enabled',
            parentId: 0,
          },
          { itemValue: '0', label: 'Disabled' },
          { value: '2' },
          null,
          'invalid-entry',
        ],
      },
    })

    const store = useDictStore()
    const result = await store.getDict(['status'])

    expect(mocks.dictByCodes).toHaveBeenCalledWith(
      {
        body: ['status'],
      },
      {
        meta: { silent: true },
      },
    )
    expect(result.status).toEqual([
      {
        id: '1',
        value: '1',
        name: 'Enabled',
        label: 'Enabled',
        parentId: '0',
      },
      {
        id: '0',
        itemValue: '0',
        value: '0',
        label: 'Disabled',
        parentId: undefined,
      },
      {
        id: '2',
        value: '2',
        label: '2',
        parentId: undefined,
      },
    ])
    expect(store.getLabel('status', '1')).toBe('Enabled')
    expect(store.getLabel('status', 0)).toBe('Disabled')
    expect(store.getLabel('status', '999', 'Unknown')).toBe('999')
    expect(store.getLabel('status', null, 'Unknown')).toBe('Unknown')
    expect(store.getLabel('status', '')).toBe('-')

    // Subsequent read hits cache without another API call
    await store.getDict(['status'])
    expect(mocks.dictByCodes).toHaveBeenCalledTimes(1)
  })

  it('batches concurrent getDict requests into a single dictByCodes call', async () => {
    mocks.dictByCodes.mockResolvedValueOnce({
      ok: true,
      data: {
        gender: [
          { value: 'M', name: 'Male' },
        ],
        role: [
          { value: 'admin', name: 'Admin' },
        ],
      },
    })

    const store = useDictStore()
    const [r1, r2] = await Promise.all([
      store.getDict(['gender']),
      store.getDict(['role']),
    ])

    expect(mocks.dictByCodes).toHaveBeenCalledTimes(1)
    const sentBody = (mocks.dictByCodes.mock.calls[0]?.[0] as { body: string[] }).body
    expect(sentBody.sort()).toEqual(['gender', 'role'])
    expect(r1.gender[0]?.label).toBe('Male')
    expect(r2.role[0]?.label).toBe('Admin')
  })

  it('falls back to dictByCodePage for missing batch codes and returns empty list on page failure', async () => {
    mocks.dictByCodes.mockResolvedValueOnce({
      ok: true,
      data: {
        a: [
          { value: '1', name: 'One' },
        ],
      },
    })
    mocks.dictByCodePage.mockImplementation(async ({ params }: { params: { code: string } }) => {
      if (params.code === 'b') {
        return {
          ok: true,
          data: {
            records: [
              {
                id: '10',
                value: 'x',
                name: 'X Label',
                parentId: '0',
              },
            ],
          },
        }
      }
      return { ok: false, status: 500 }
    })

    const store = useDictStore()
    const result = await store.getDict(['a', 'b', 'c'])

    expect(result.a).toHaveLength(1)
    expect(result.b).toEqual([
      {
        id: '10',
        value: 'x',
        label: 'X Label',
        parentId: '0',
      },
    ])
    expect(result.c).toEqual([])
    expect(mocks.dictByCodePage).toHaveBeenCalledTimes(2)
  })

  it('falls back to dictByCodePage when batch endpoint fails and refetches after clearDict', async () => {
    mocks.dictByCodes.mockResolvedValueOnce({ ok: false, status: 503 })
    mocks.dictByCodePage.mockResolvedValueOnce({
      ok: true,
      data: {
        records: [
          {
            id: '1',
            value: 'ok',
            name: 'OK',
            parentId: '0',
          },
        ],
      },
    })

    const store = useDictStore()
    const first = await store.getDict(['health'])
    expect(first.health[0]?.label).toBe('OK')

    store.clearDict()
    mocks.dictByCodes.mockResolvedValueOnce({
      ok: true,
      data: {
        health: [
          { id: '2', value: 'ok', name: 'Healthy' },
        ],
      },
    })
    const second = await store.getDict(['health'])
    expect(second.health[0]?.label).toBe('Healthy')
    expect(mocks.dictByCodes).toHaveBeenCalledTimes(2)
  })
})
