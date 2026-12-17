import type { DictTypeItem } from '@ciallo-admin/api-client'

export type DictTypeNode = DictTypeItem & {
  children?: DictTypeNode[]
}

export interface DictTypeTreeQuery {
  keyword?: string | null
  status?: number | string | 'ALL' | null
}

/**
 * Builds a category tree from flat `DictTypeItem` records while preserving backend order.
 */
export function buildDictTypeTree(items: readonly DictTypeItem[]): DictTypeNode[] {
  const nodes = new Map<string, DictTypeNode>(
    items.map(item => [
      String(item.id),
      { ...item },
    ]),
  )
  const roots: DictTypeNode[] = []

  for (const item of items) {
    const node = nodes.get(String(item.id))
    if (!node)
      continue
    const parentId = String(item.parentId ?? '')
    const parent = parentId && parentId !== String(item.id)
      ? nodes.get(parentId)
      : undefined
    if (parent) {
      parent.children ??= []
      parent.children.push(node)
    }
    else {
      roots.push(node)
    }
  }

  return roots
}

/**
 * Filters a `DictTypeNode` tree by keyword/status, retaining matched nodes and their ancestors
 * without mutating the source tree.
 */
export function filterDictTypeTree(
  nodes: readonly DictTypeNode[],
  query: Readonly<DictTypeTreeQuery>,
): DictTypeNode[] {
  const keyword = query.keyword?.trim().toLocaleLowerCase() ?? ''
  const hasStatusFilter = query.status !== null && query.status !== undefined && query.status !== '' && query.status !== 'ALL'
  const expectedStatus = hasStatusFilter
    ? Number(query.status)
    : null

  return nodes.flatMap((node) => {
    const children = node.children
      ? filterDictTypeTree(node.children, query)
      : undefined
    const matchesKeyword
      = !keyword
        || node.name.toLocaleLowerCase().includes(keyword)
        || node.code.toLocaleLowerCase().includes(keyword)
    const matchesStatus = expectedStatus === null || node.status === expectedStatus

    if ((matchesKeyword && matchesStatus) || (children && children.length > 0)) {
      return [
        {
          ...node,
          children: children && children.length > 0
            ? children
            : undefined,
        },
      ]
    }
    return []
  })
}

export interface TreeRecordLike {
  id: string | number
  parentId?: string | number | null
}

export type GenericTreeNode<T extends TreeRecordLike> = T & {
  children?: GenericTreeNode<T>[]
}

/**
 * Generic flat-list to tree builder preserving insertion order.
 */
export function buildGenericTree<T extends TreeRecordLike>(
  items: readonly T[],
): GenericTreeNode<T>[] {
  const nodes = new Map<string, GenericTreeNode<T>>(
    items.map(item => [
      String(item.id),
      { ...item },
    ]),
  )
  const roots: GenericTreeNode<T>[] = []

  for (const item of items) {
    const id = String(item.id)
    const node = nodes.get(id)
    if (!node)
      continue
    const parentKey = item.parentId === null || item.parentId === undefined
      ? ''
      : String(item.parentId)
    const parent = parentKey && parentKey !== id
      ? nodes.get(parentKey)
      : undefined
    if (parent) {
      parent.children ??= []
      parent.children.push(node)
    }
    else {
      roots.push(node)
    }
  }

  return roots
}
