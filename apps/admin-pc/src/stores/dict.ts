import { defineStore } from 'pinia'
import { useDict } from '@web/common'
import { api } from '@/api/client'
import type { DictItemOption, DictMap } from '@web/common'

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value)
}

function normalizeLookupArray(raw: unknown): DictItemOption[] {
  if (!Array.isArray(raw))
    return []
  const items: DictItemOption[] = []
  for (const entry of raw) {
    if (!isRecord(entry))
      continue
    const value
      = typeof entry.value === 'string'
        ? entry.value
        : typeof entry.itemValue === 'string'
          ? entry.itemValue
          : String(entry.value ?? '')
    const label
      = typeof entry.name === 'string'
        ? entry.name
        : typeof entry.label === 'string'
          ? entry.label
          : value
    items.push({
      ...entry,
      id: String(entry.id ?? value),
      value,
      label,
      parentId: entry.parentId !== undefined
        ? String(entry.parentId)
        : undefined,
    })
  }
  return items
}

async function fetchDictsBatch(codes: readonly string[]): Promise<DictMap> {
  const out: DictMap = {}
  const batchRes = await api.safe.lookup.dictByCodes(
    {
      body: [...codes],
    },
    {
      meta: { silent: true },
    },
  )

  if (batchRes.ok && isRecord(batchRes.data)) {
    const missing: string[] = []
    for (const code of codes) {
      if (Object.hasOwn(batchRes.data, code)) {
        out[code] = normalizeLookupArray(batchRes.data[code])
      }
      else {
        missing.push(code)
      }
    }
    if (missing.length === 0) {
      return out
    }
    codes = missing
  }

  await Promise.all(
    codes.map(async (code) => {
      const pageRes = await api.safe.lookup.dictByCodePage(
        {
          params: { code },
          query: { pageNum: 1, pageSize: 200 },
        },
        {
          meta: { silent: true },
        },
      )
      out[code] = pageRes.ok
        ? pageRes.data.records.map(item => ({
            id: item.id,
            value: item.value,
            label: item.name,
            parentId: item.parentId,
          }))
        : []
    }),
  )

  return out
}

export const useDictStore = defineStore('dict', () => {
  const { dictMap, getDict, clearDict, getLabel } = useDict(fetchDictsBatch)

  return {
    dictMap,
    getDict,
    clearDict,
    getLabel,
  }
})
