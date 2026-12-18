import { describe, expect, it } from 'vitest'
import {
  normalizeEntityList,
  normalizeEntityRecord,
  normalizeMultiDataBlocks,
  readEntityField,
  readEntityFlag,
  readEntityNullableString,
  readEntityNumber,
  readEntityString,
} from '@/utils/entity'
import { filterTreeByKeyword, parseDateRange } from '@/utils/filter'

describe('utils/filter', () => {
  it('filterTreeByKeyword returns original reference for blank keyword, keeps whole subtree on self-match, and prunes siblings otherwise', () => {
    interface Node {
      name: string
      code?: string
      children?: Node[]
    }
    const tree: Node[] = [
      {
        name: 'System',
        code: 'SYS',
        children: [
          { name: 'Users', code: 'USR' },
          { name: 'Roles', code: 'ROL' },
        ],
      },
      {
        name: 'Audit',
        code: 'AUD',
        children: [
          { name: 'Login Logs', code: 'LOG' },
        ],
      },
    ]

    expect(filterTreeByKeyword(tree, '')).toBe(tree)
    expect(filterTreeByKeyword(tree, '   ')).toBe(tree)

    // Self-match keeps all children
    const selfMatched = filterTreeByKeyword(tree, 'sys')
    expect(selfMatched).toHaveLength(1)
    expect(selfMatched[0]?.children?.map(c => c.name)).toEqual(['Users', 'Roles'])

    // Descendant match keeps ancestor and only matching child
    const childMatched = filterTreeByKeyword(tree, 'role')
    expect(childMatched).toHaveLength(1)
    expect(childMatched[0]?.name).toBe('System')
    expect(childMatched[0]?.children?.map(c => c.name)).toEqual(['Roles'])

    // Custom getLabel accessor
    const byCode = filterTreeByKeyword(tree, 'log', node => node.code ?? '')
    expect(byCode.map(n => n.name)).toEqual(['Audit'])
    expect(byCode[0]?.children?.map(c => c.name)).toEqual(['Login Logs'])
  })

  it('parseDateRange normalizes null, undefined, empty strings, and valid tuples', () => {
    expect(parseDateRange()).toEqual([undefined, undefined])
    expect(parseDateRange(null)).toEqual([undefined, undefined])
    expect(parseDateRange(['', ''])).toEqual([undefined, undefined])
    expect(parseDateRange(['2026-01-01', ''])).toEqual(['2026-01-01', undefined])
    expect(parseDateRange(['2026-01-01', '2026-01-31'])).toEqual(['2026-01-01', '2026-01-31'])
  })
})

describe('utils/entity', () => {
  it('readEntityField resolves exact > lowercase > uppercase and handles nullish sources', () => {
    expect(readEntityField(null, 'id')).toBeUndefined()
    expect(readEntityField(undefined, 'id')).toBeUndefined()

    const mixed = { UserName: 'Exact', username: 'lower', USERNAME: 'UPPER' }
    expect(readEntityField(mixed, 'UserName')).toBe('Exact')
    expect(readEntityField({ username: 'lower', USERNAME: 'UPPER' }, 'UserName')).toBe('lower')
    expect(readEntityField({ USERNAME: 'UPPER' }, 'UserName')).toBe('UPPER')
    expect(readEntityField({ count: 0 }, 'COUNT')).toBe(0)
  })

  it('readEntityString, readEntityNullableString, readEntityNumber, and readEntityFlag normalize values safely', () => {
    const src = {
      NAME: 'Alice',
      EMPTY: '',
      ZERO: 0,
      NUM_STR: '42.5',
      BAD_NUM: 'abc',
      INF: Infinity,
      FLAG_ZERO: 0,
      FLAG_ONE: '1',
      FLAG_BAD: '2',
    }

    expect(readEntityString(src, 'name')).toBe('Alice')
    expect(readEntityString(src, 'zero')).toBe('0')
    expect(readEntityString(src, 'empty', 'fallback')).toBe('fallback')
    expect(readEntityString(src, 'missing', 'fallback')).toBe('fallback')

    expect(readEntityNullableString(src, 'name')).toBe('Alice')
    expect(readEntityNullableString(src, 'empty')).toBeNull()
    expect(readEntityNullableString(src, 'missing')).toBeNull()

    expect(readEntityNumber(src, 'zero')).toBe(0)
    expect(readEntityNumber(src, 'num_str')).toBe(42.5)
    expect(readEntityNumber(src, 'bad_num', -1)).toBe(-1)
    expect(readEntityNumber(src, 'inf')).toBeNull()
    expect(readEntityNumber(src, 'empty', 9)).toBe(9)

    expect(readEntityFlag(src, 'flag_zero')).toBe('0')
    expect(readEntityFlag(src, 'flag_one', '0')).toBe('1')
    expect(readEntityFlag(src, 'flag_bad', '0')).toBe('0')
    expect(readEntityFlag(src, 'empty')).toBe('1')
  })

  it('normalizes records, lists, and multi-data blocks while keeping canonical keys and aliases', () => {
    const aliases = { username: 'userName', dept_id: 'deptId' }

    expect(normalizeEntityRecord(null)).toBeNull()
    const arr = [
      { A: 1 },
    ]
    expect(normalizeEntityRecord(arr)).toBe(arr)

    // Canonical key wins over uppercase duplicate regardless of property order
    const rec1 = normalizeEntityRecord({ USERNAME: 'upper', userName: 'camel', ID: '1' }, aliases)
    expect(rec1).toEqual({ userName: 'camel', id: '1' })

    const rec2 = normalizeEntityRecord({ userName: 'camel', USERNAME: 'upper' }, aliases)
    expect(rec2).toEqual({ userName: 'camel' })

    expect(normalizeEntityList(null)).toEqual([])
    expect(normalizeEntityList([
      { DEPT_ID: '10' },
    ], aliases)).toEqual([
      { deptId: '10' },
    ])

    const multi = {
      users: {
        total: 1,
        data: [
          { ID: '1', USERNAME: 'bob' },
        ],
      },
      meta: { version: 2 },
      plain: 'keep',
    }
    expect(normalizeMultiDataBlocks(null)).toBeNull()
    expect(normalizeMultiDataBlocks(multi, aliases)).toEqual({
      users: {
        total: 1,
        data: [
          { id: '1', userName: 'bob' },
        ],
      },
      meta: { version: 2 },
      plain: 'keep',
    })
  })
})
