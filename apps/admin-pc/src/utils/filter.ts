/**
 * 树形数据按关键字过滤，保留命中节点的祖先分类。
 * 节点自身命中时保留整棵子树，否则仅保留命中分支。
 */
export function filterTreeByKeyword<T extends { children?: T[] }>(
  nodes: T[],
  keyword: string,
  getLabel: (node: T) => string = node => (node as { name?: string }).name ?? '',
): T[] {
  const normalized = keyword.trim().toLowerCase()
  if (!normalized)
    return nodes

  const result: T[] = []
  for (const node of nodes) {
    const matchedChildren = node.children
      ? filterTreeByKeyword(node.children, keyword, getLabel)
      : []
    const selfMatched = getLabel(node).toLowerCase().includes(normalized)
    if (selfMatched || matchedChildren.length > 0) {
      result.push({
        ...node,
        children: selfMatched ? node.children : matchedChildren,
      })
    }
  }
  return result
}

/** 拆包日期/时间范围筛选值，空值统一归一化为 [undefined, undefined]。 */
export function parseDateRange(range?: readonly [string, string] | null): [string | undefined, string | undefined] {
  if (!range)
    return [undefined, undefined]
  return [range[0] || undefined, range[1] || undefined]
}
