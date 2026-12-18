import { describe, expect, it } from 'vitest'
import { buildDictTypeTree, buildGenericTree, filterDictTypeTree } from '@/utils/reference-tree'
import type { DictTypeItem } from '@ciallo-admin/api-client'

function makeDictType(overrides: Partial<DictTypeItem> & { id: string, code: string, name: string }): DictTypeItem {
  return {
    parentId: '0',
    structure: 'LIST',
    status: 1,
    sortOrder: 0,
    version: '1',
    ...overrides,
  }
}

describe('utils/reference-tree', () => {
  it('buildDictTypeTree builds hierarchy preserving order, handles out-of-order children and self-references', () => {
    const items: DictTypeItem[] = [
      makeDictType({
        id: '2',
        parentId: '1',
        code: 'child_a',
        name: 'Child A',
      }),
      makeDictType({
        id: '1',
        parentId: '0',
        code: 'root_1',
        name: 'Root 1',
      }),
      makeDictType({
        id: '3',
        parentId: '1',
        code: 'child_b',
        name: 'Child B',
      }),
      makeDictType({
        id: '4',
        parentId: '4',
        code: 'self_ref',
        name: 'Self Ref',
      }),
      makeDictType({
        id: '5',
        parentId: '999',
        code: 'orphan',
        name: 'Orphan',
      }),
    ]

    const tree = buildDictTypeTree(items)
    expect(tree.map(n => n.id)).toEqual(['1', '4', '5'])
    expect(tree[0]?.children?.map(n => n.id)).toEqual(['2', '3'])
    expect(tree[1]?.children).toBeUndefined()
    // Does not mutate source items
    expect('children' in items[1]!).toBe(false)
  })

  it('filterDictTypeTree filters by keyword and status, retaining ancestors without mutating source', () => {
    const source = buildDictTypeTree([
      makeDictType({
        id: '1',
        parentId: '0',
        code: 'sys',
        name: 'System',
        status: 1,
      }),
      makeDictType({
        id: '2',
        parentId: '1',
        code: 'sys_status',
        name: 'User Status',
        status: 0,
      }),
      makeDictType({
        id: '3',
        parentId: '1',
        code: 'sys_gender',
        name: 'Gender',
        status: 1,
      }),
      makeDictType({
        id: '4',
        parentId: '0',
        code: 'biz',
        name: 'Business',
        status: 1,
      }),
    ])

    // Match by trimmed case-insensitive name -> keeps parent 1, drops sibling 3 and root 4
    const byName = filterDictTypeTree(source, { keyword: '  STATUS ' })
    expect(byName.map(n => n.id)).toEqual(['1'])
    expect(byName[0]?.children?.map(n => n.id)).toEqual(['2'])

    // Match by code
    const byCode = filterDictTypeTree(source, { keyword: 'BIZ' })
    expect(byCode.map(n => n.id)).toEqual(['4'])
    expect(byCode[0]?.children).toBeUndefined()

    // Status filter accepts string/number and keeps parent of matching disabled child
    const disabled = filterDictTypeTree(source, { status: '0' })
    expect(disabled.map(n => n.id)).toEqual(['1'])
    expect(disabled[0]?.children?.map(n => n.id)).toEqual(['2'])

    // 'ALL', null, undefined, '' do not filter by status
    expect(filterDictTypeTree(source, { status: 'ALL' })).toHaveLength(2)
    expect(filterDictTypeTree(source, { status: null })).toHaveLength(2)
    expect(filterDictTypeTree(source, { status: '' })).toHaveLength(2)

    // Combined keyword + status
    expect(filterDictTypeTree(source, { keyword: 'status', status: 1 })).toEqual([])

    // Original tree unchanged
    expect(source[0]?.children).toHaveLength(2)
  })

  it('buildGenericTree supports numeric/string IDs, null/undefined parents, and self-references', () => {
    const flat = [
      { id: 1, parentId: null, label: 'Root' },
      { id: '2', parentId: 1, label: 'Child' },
      { id: 3, parentId: undefined, label: 'Second Root' },
      { id: 4, parentId: 4, label: 'Self' },
    ]
    const tree = buildGenericTree(flat)
    expect(tree.map(n => n.id)).toEqual([1, 3, 4])
    expect(tree[0]?.children?.map(n => n.id)).toEqual(['2'])
  })
})
