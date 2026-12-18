import type { RegionItem } from '@ciallo-admin/api-client'

export interface RegionTreeRow extends RegionItem {
  isLeaf?: boolean
  children?: RegionTreeRow[]
}

export interface RegionFormModalParams {
  /** Editing target; null/undefined means create */
  editing?: RegionItem | null
  /** Parent region when creating a child; null means a root province */
  parent?: RegionItem | null
  canToggleStatus: boolean
}

export interface RegionFormModalResult {
  mode: 'create' | 'update'
  name: string
}

export interface RegionMoveModalParams {
  target: RegionItem
}

export interface RegionMoveModalResult {
  name: string
}

export interface RegionImportDrawerParams {
  /** Called after an import was published so the host list can reload */
  onPublished?: () => void
}
