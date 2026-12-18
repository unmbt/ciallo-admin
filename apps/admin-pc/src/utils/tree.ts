/** 树中有子节点的 ID；用于树表展开，不改变节点或转换 ID 精度。 */
export function getExpandableTreeKeys<T extends { id: string | number, children?: T[] }>(nodes: T[]): (string | number)[] {
  return nodes.flatMap(node => node.children?.length
    ? [
        node.id,
        ...getExpandableTreeKeys(node.children),
      ]
    : [])
}

export interface ExpandableTreeLike {
  key?: string | number
  id?: string | number
  children?: readonly ExpandableTreeLike[]
}

export interface MergeExpandedTreeKeysOptions {
  /** 始终保持展开的节点 key（如虚拟根节点 'ROOT'） */
  alwaysInclude?: readonly string[]
  /** 当保留后除 alwaysInclude 外无其他展开节点时，是否自动展开首个可展开节点，默认 true */
  autoExpandFirst?: boolean
  /** 候选自动展开的节点列表（默认取传入的 nodes） */
  firstExpandCandidates?: readonly ExpandableTreeLike[]
}

/**
 * 刷新树数据后保留仍然有效且可展开的历史展开 key，并在首次加载时自动展开首个非空分支。
 */
export function mergeExpandedTreeKeys(
  nodes: readonly ExpandableTreeLike[],
  prevKeys: readonly string[],
  options: MergeExpandedTreeKeysOptions = {},
): string[] {
  const { alwaysInclude = [], autoExpandFirst = true, firstExpandCandidates } = options
  const expandableSet = new Set<string>()

  function collect(list: readonly ExpandableTreeLike[]) {
    for (const node of list) {
      if (node.children?.length) {
        const rawKey = node.key ?? node.id
        if (rawKey !== undefined && rawKey !== null)
          expandableSet.add(String(rawKey))
        collect(node.children)
      }
    }
  }
  collect(nodes)

  const alwaysSet = new Set(alwaysInclude)
  const next = new Set<string>(alwaysInclude)
  for (const key of prevKeys) {
    if (expandableSet.has(key))
      next.add(key)
  }

  if (autoExpandFirst) {
    const hasExtraExpanded = [...next].some(key => !alwaysSet.has(key))
    if (!hasExtraExpanded) {
      const candidates = firstExpandCandidates ?? nodes
      const first = candidates.find(node => Array.isArray(node.children) && node.children.length > 0)
      const firstKey = first?.key ?? first?.id
      if (firstKey !== undefined && firstKey !== null)
        next.add(String(firstKey))
    }
  }

  return [...next]
}
