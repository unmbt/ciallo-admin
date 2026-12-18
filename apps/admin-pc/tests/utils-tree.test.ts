import { describe, expect, it } from 'vitest'
import { getExpandableTreeKeys, mergeExpandedTreeKeys } from '@/utils/tree'
import type { ExpandableTreeLike } from '@/utils/tree'

interface SimpleNode {
  id: string | number
  children?: SimpleNode[]
}

describe('utils/tree', () => {
  it('getExpandableTreeKeys collects only nodes with non-empty children and preserves ID types', () => {
    const tree: SimpleNode[] = [
      {
        id: '9007199254740993',
        children: [
          { id: 10, children: [] },
          {
            id: 20,
            children: [
              { id: 'leaf' },
            ],
          },
        ],
      },
      { id: 'empty-root' },
    ]

    const keys = getExpandableTreeKeys(tree)
    expect(keys).toEqual(['9007199254740993', 20])
    expect(typeof keys[0]).toBe('string')
    expect(typeof keys[1]).toBe('number')
  })

  it('mergeExpandedTreeKeys retains valid expandable keys and drops leaves or removed nodes', () => {
    const nodes: ExpandableTreeLike[] = [
      {
        key: 'a',
        children: [
          { key: 'a1' },
        ],
      },
      {
        id: 'b',
        children: [
          { id: 'b1' },
        ],
      },
      { key: 'c', children: [] },
    ]

    expect(mergeExpandedTreeKeys(nodes, ['b', 'c', 'gone'])).toEqual(['b'])
  })

  it('auto-expands the first expandable node only when no non-alwaysInclude key remains', () => {
    const nodes: ExpandableTreeLike[] = [
      { key: 'leaf' },
      {
        key: 'first-branch',
        children: [
          { key: 'x' },
        ],
      },
      {
        key: 'second-branch',
        children: [
          { key: 'y' },
        ],
      },
    ]

    expect(mergeExpandedTreeKeys(nodes, [])).toEqual(['first-branch'])
    expect(mergeExpandedTreeKeys(nodes, [], {
      alwaysInclude: ['ROOT'],
    })).toEqual(['ROOT', 'first-branch'])
    expect(mergeExpandedTreeKeys(nodes, ['second-branch'], {
      alwaysInclude: ['ROOT'],
    })).toEqual(['ROOT', 'second-branch'])
    expect(mergeExpandedTreeKeys(nodes, [], {
      autoExpandFirst: false,
      alwaysInclude: ['ROOT'],
    })).toEqual(['ROOT'])
  })

  it('supports key precedence over id, custom firstExpandCandidates, and empty trees', () => {
    const candidates: ExpandableTreeLike[] = [
      {
        key: 'cand-key',
        id: 'cand-id',
        children: [
          { id: 'sub' },
        ],
      },
    ]
    const nodes: ExpandableTreeLike[] = [
      {
        key: 'root',
        children: candidates,
      },
    ]

    expect(
      mergeExpandedTreeKeys(nodes, [], {
        alwaysInclude: ['root'],
        firstExpandCandidates: candidates,
      }),
    ).toEqual(['root', 'cand-key'])

    expect(mergeExpandedTreeKeys([], ['old'])).toEqual([])
    expect(mergeExpandedTreeKeys([], [], {
      alwaysInclude: ['ROOT'],
    })).toEqual(['ROOT'])
  })
})
