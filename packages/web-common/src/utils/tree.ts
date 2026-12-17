import type { TreeItemLike, TreeNode } from '../types/common'

export interface ListToTreeOptions<T extends TreeItemLike> {
  /** Parent IDs explicitly treated as roots (in addition to missing/dangling parents). Default: `["0", 0, "", null, undefined]`. */
  rootParentIds?: ReadonlyArray<string | number | null | undefined>
  /** Optional comparator applied recursively to root nodes and every children array. */
  sortBy?: (a: T, b: T) => number
}

function keyOf(id: string | number | null | undefined): string | null {
  if (id === null || id === undefined)
    return null
  return String(id)
}

/**
 * Builds a tree from flat items without mutating inputs or losing Int64 string precision.
 * Guards against self-parenting and cyclic parent references.
 */
export function listToTree<T extends TreeItemLike>(
  items: readonly T[],
  options: ListToTreeOptions<T> = {},
): TreeNode<T>[] {
  const rootParentKeys = new Set<string>(
    (options.rootParentIds ?? ['0', 0, '']).map(v =>
      v === null || v === undefined
        ? ''
        : String(v),
    ),
  )

  const nodeMap = new Map<string, TreeNode<T>>()
  const orderedNodes: TreeNode<T>[] = []

  for (const item of items) {
    const idKey = keyOf(item.id)
    if (idKey === null || nodeMap.has(idKey))
      continue
    const node: TreeNode<T> = { ...item, children: [] }
    nodeMap.set(idKey, node)
    orderedNodes.push(node)
  }

  // Detect ancestor cycles before linking so cyclic nodes remain reachable as roots.
  function createsCycle(nodeKey: string, parentKey: string): boolean {
    let cursor: string | null = parentKey
    const visited = new Set<string>([nodeKey])
    while (cursor !== null) {
      if (visited.has(cursor))
        return true
      visited.add(cursor)
      const parentNode = nodeMap.get(cursor)
      if (!parentNode)
        return false
      const nextParentKey = keyOf(parentNode.parentId)
      if (nextParentKey === null || rootParentKeys.has(nextParentKey)) {
        return false
      }
      cursor = nextParentKey
    }
    return false
  }

  const roots: TreeNode<T>[] = []
  for (const node of orderedNodes) {
    const idKey = String(node.id)
    const parentKey = keyOf(node.parentId)
    if (
      parentKey === null
      || parentKey === ''
      || rootParentKeys.has(parentKey)
      || parentKey === idKey
    ) {
      roots.push(node)
      continue
    }
    const parent = nodeMap.get(parentKey)
    if (!parent || createsCycle(idKey, parentKey)) {
      roots.push(node)
    }
    else {
      parent.children.push(node)
    }
  }

  if (options.sortBy) {
    const comparator = options.sortBy
    const sortRecursive = (nodes: TreeNode<T>[]): void => {
      nodes.sort(comparator)
      for (const node of nodes) {
        if (node.children.length > 0) {
          sortRecursive(node.children)
        }
      }
    }
    sortRecursive(roots)
  }

  return roots
}

/**
 * Depth-first pre-order flattening of a tree.
 */
export function flattenTree<T extends { children?: readonly T[] }>(
  nodes: readonly T[],
): T[] {
  const result: T[] = []
  const visit = (list: readonly T[]): void => {
    for (const node of list) {
      result.push(node)
      if (node.children && node.children.length > 0) {
        visit(node.children)
      }
    }
  }
  visit(nodes)
  return result
}

/**
 * Finds the first node whose stringified `id` matches `targetId`.
 */
export function findTreeNode<
  T extends { id: string | number, children?: readonly T[] },
>(nodes: readonly T[], targetId: string | number): T | undefined {
  const target = String(targetId)
  for (const node of nodes) {
    if (String(node.id) === target)
      return node
    if (node.children && node.children.length > 0) {
      const found = findTreeNode(node.children, target)
      if (found)
        return found
    }
  }
  return undefined
}

/**
 * Returns the ancestor path from root down to `targetId`.
 * When `includeSelf` is `true` (default), `targetId` itself is the last element.
 */
export function findTreeAncestors<
  T extends { id: string | number, children?: readonly T[] },
>(nodes: readonly T[], targetId: string | number, includeSelf = true): T[] {
  const target = String(targetId)

  function dfs(list: readonly T[], path: T[]): T[] | null {
    for (const node of list) {
      if (String(node.id) === target) {
        return includeSelf
          ? [...path, node]
          : [...path]
      }
      if (node.children && node.children.length > 0) {
        const found = dfs(node.children, [...path, node])
        if (found)
          return found
      }
    }
    return null
  }

  return dfs(nodes, []) ?? []
}

/**
 * Filters a tree by keyword, retaining every node that matches or has a matching descendant.
 * Returns cloned branches without mutating the original tree.
 */
export function filterTreeByKeyword<T extends { children?: readonly T[] }>(
  nodes: readonly T[],
  keyword: string,
  matcher: (node: T, normalizedKeyword: string) => boolean,
): T[] {
  const normalized = keyword.trim().toLowerCase()
  if (normalized.length === 0) {
    return nodes.map(node => ({
      ...node,
      ...(node.children
        ? {
            children: filterTreeByKeyword(node.children, '', matcher),
          }
        : {}),
    }))
  }

  const filtered: T[] = []
  for (const node of nodes) {
    const matchedChildren = node.children
      ? filterTreeByKeyword(node.children, normalized, matcher)
      : []
    if (matcher(node, normalized) || matchedChildren.length > 0) {
      filtered.push({
        ...node,
        ...(node.children !== undefined
          ? { children: matchedChildren }
          : {}),
      })
    }
  }
  return filtered
}

/**
 * Collects IDs of all nodes that have at least one child (preserving original ID type/precision).
 */
export function getExpandableTreeKeys<
  T extends { id: string | number, children?: readonly T[] },
>(nodes: readonly T[]): Array<T['id']> {
  const keys: Array<T['id']> = []
  for (const node of nodes) {
    if (node.children && node.children.length > 0) {
      keys.push(node.id)
      keys.push(...getExpandableTreeKeys(node.children))
    }
  }
  return keys
}
