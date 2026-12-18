import type { DictItemResp, DictTypeItem } from '@ciallo-admin/api-client'

export interface DictTypeTreeNode extends DictTypeItem {
  children?: DictTypeTreeNode[]
}

export interface DictItemTreeNode extends DictItemResp {
  children?: DictItemTreeNode[]
}

export interface DictTypeModalParams {
  /** Editing target; null/undefined means create */
  editing?: DictTypeItem | null
  /** Preselected parent when creating */
  parentId?: string
  allTypes: DictTypeItem[]
  canToggleStatus: boolean
}

export interface DictTypeModalResult {
  mode: 'create' | 'update'
  item: DictTypeItem
}

export interface DictItemModalParams {
  type: DictTypeItem
  /** Editing target; null/undefined means create */
  editing?: DictItemResp | null
  parentId?: string
  isTree: boolean
  /** Raw (flat) items of the tree type, used to build the parent options */
  treeItems: DictItemResp[]
  canToggleStatus: boolean
}

export interface DictItemModalResult {
  mode: 'create' | 'update'
  name: string
}

export interface DictItemMoveModalParams {
  type: DictTypeItem
  target: DictItemResp
  treeItems: DictItemResp[]
}

export interface DictItemMoveModalResult {
  name: string
}
