import type { DataTableColumns, DataTableRowKey } from 'naive-ui'
import type { ExcelColumnDef } from '@/utils/excel'

export type { DataTableColumns, DataTableRowKey }

/** Table density */
export type TableSize = 'small' | 'medium' | 'large'

export type DataTableColumn<Row extends Record<string, unknown> = Record<string, unknown>> = DataTableColumns<Row>[number]

/** Column entry shown in the "column settings" popover */
export interface ColumnSetting {
  key: string
  title: string
  checked: boolean
}

export interface DataTablePageChange {
  pageNum: number
  pageSize: number
}

/** Slot scope shared by the hosted search area slots */
export interface DataTableSlotContext<S extends object = Record<string, unknown>> {
  /** Draft search model; bind controls directly (`v-model:value="searchModel.keyword"`) */
  searchModel: S
  /** Same as clicking [Search] */
  search: () => void
  /** Same as clicking [Reset] */
  reset: () => void
  /** Whether the advanced search area is expanded */
  isExpanded: boolean
}

export interface DataTableProps<Row extends Record<string, unknown> = Record<string, unknown>, S extends object = Record<string, unknown>> {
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
