import type { DataTableColumns, DataTableRowKey } from 'naive-ui'
import type { ExcelColumnDef } from '@/utils'
import type { CommonModalInstance } from '../common-modal/types'
import type { DetailDrawerInstance } from '../detail-drawer/types'

export type { DataTableColumns, DataTableRowKey }

/** Table density */
export type TableSize = 'small' | 'medium' | 'large'

export type DataTableColumn<Row extends Record<string, unknown> = Record<string, unknown>> = DataTableColumns<Row>[number]

/** Column entry shown in the "column settings" popover */
export interface ColumnSettingItem {
  /** Column identity */
  key: string
  /** Column title */
  title: string
  /** Whether the column is shown */
  checked: boolean
  /** Not operable (e.g. selection column) */
  disabled?: boolean
}

export interface DataTablePageChange {
  pageNum: number
  pageSize: number
}

/** Slot scope shared by the hosted search area slots */
export interface DataTableSlotContext<S extends object = Record<string, unknown>> {
  /** Draft search model; bind controls directly (`v-model:value="searchModel.keyword"`) */
  searchModel: S
  /** Committed (effective) search query */
  query: Readonly<S>
  /** Same as clicking [Search] */
  search: () => void
  /** Same as clicking [Reset] */
  reset: () => void
  /** Whether the advanced search area is expanded */
  isExpanded: boolean
  /** Open the built-in CommonModal */
  doOpen: CommonModalInstance['doOpen']
  /** Open the built-in CommonModal and await its close payload */
  doOpenAsync: CommonModalInstance['openAsync']
  /** Close the built-in CommonModal */
  doClose: CommonModalInstance['doClose']
  /** Open the built-in DetailDrawer */
  doOpenDetail: DetailDrawerInstance['doOpen']
  /** Open the built-in DetailDrawer and await its close payload */
  doOpenDetailAsync: DetailDrawerInstance['openAsync']
  /** Close the built-in DetailDrawer */
  doCloseDetail: DetailDrawerInstance['doClose']
}

/** Public instance exposed through `tableRef` */
export interface DataTableInstance<S extends object = Record<string, unknown>> {
  /** Committed (effective) search query */
  readonly query: Readonly<S>
  /** Draft search model */
  readonly searchModel: S
  /** Whether the advanced search area is expanded */
  readonly isExpanded: boolean
  /** Toggle the advanced search area */
  toggleExpand: () => void
  /** Same as clicking [Search] */
  search: () => void
  /** Same as clicking [Reset] */
  reset: () => void
  /** Open the built-in CommonModal (`CommonModalInstance.doOpen`); never mount an extra CommonModal in pages */
  doOpen: CommonModalInstance['doOpen']
  /** Open the built-in CommonModal and await its close payload */
  doOpenAsync: CommonModalInstance['openAsync']
  /** Close the built-in CommonModal */
  doClose: CommonModalInstance['doClose']
  /** Open the built-in DetailDrawer */
  doOpenDetail: DetailDrawerInstance['doOpen']
  /** Open the built-in DetailDrawer and await its close payload */
  doOpenDetailAsync: DetailDrawerInstance['openAsync']
  /** Close the built-in DetailDrawer */
  doCloseDetail: DetailDrawerInstance['doClose']
}

export interface DataTableProps<Row extends Record<string, unknown> = Record<string, unknown>, S extends object = Record<string, unknown>> {
  /** Native NDataTable props passthrough (e.g. `childrenKey`, `onLoad`) */
  tableProps?: Record<string, unknown>
  /** Controlled expanded row keys (tree tables); use `v-model:expanded-row-keys` */
  expandedRowKeys?: DataTableRowKey[]
  /** Initial / externally controlled search model (draft is cloned from it) */
  searchModel?: S
  /** Factory of the pristine search model; used on init and [Reset] */
  createSearchModel?: () => S
  /** Show the [Advanced] toggle (requires the `#advanced-search` slot) */
  showAdvancedSearch?: boolean
  /** Initial expanded state of the advanced search area */
  defaultExpanded?: boolean
  /** Show the [Search] / [Reset] buttons */
  showSearchActions?: boolean
  columns: DataTableColumns<Row>
  data: readonly Row[]
  loading?: boolean
  rowKey?: (row: Row) => DataTableRowKey
  pageNum?: number
  pageSize?: number
  totalCount?: string | number
  showPagination?: boolean
  scrollX?: number | string
  bordered?: boolean
  singleLine?: boolean
  striped?: boolean
  title?: string
  checkedRowKeys?: DataTableRowKey[]
  /** Optional Excel export filename (enables the toolbar `.xlsx` export button when provided). */
  exportFilename?: string
  /** Optional custom Excel column definitions (falls back to `columns` automatically). */
  exportColumns?: readonly ExcelColumnDef<Row>[]
}
