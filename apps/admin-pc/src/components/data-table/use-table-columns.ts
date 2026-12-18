import { computed, ref, watch } from 'vue'
import type { ColumnSetting, DataTableColumn, DataTableColumns } from './types'

function isConfigurable(column: DataTableColumn<any>): boolean {
  const record = column as { type?: string, key?: unknown }
  return !record.type && typeof record.key === 'string' && record.key.length > 0
}

function columnKey(column: DataTableColumn<any>): string {
  return String((column as { key: string }).key)
}

function columnTitle(column: DataTableColumn<any>): string {
  const record = column as { title?: unknown, key?: unknown }
  return typeof record.title === 'string' && record.title
    ? record.title
    : String(record.key)
}

function buildSettings(columns: DataTableColumns<any>, previous: ColumnSetting[]): ColumnSetting[] {
  const prevMap = new Map(previous.map(item => [item.key, item]))
  const fresh = columns.filter(isConfigurable).map(column => ({
    key: columnKey(column),
    title: columnTitle(column),
    checked: prevMap.get(columnKey(column))?.checked ?? true,
  }))
  const known = previous
    .map(item => fresh.find(entry => entry.key === item.key))
    .filter((entry): entry is ColumnSetting => entry !== undefined)
  const added = fresh.filter(entry => !prevMap.has(entry.key))
  return [
    ...known,
    ...added,
  ]
}

/** Column visibility & ordering state for the column settings popover. */
export function useTableColumns<Row extends Record<string, unknown>>(getColumns: () => DataTableColumns<Row>) {
  const columnSettings = ref<ColumnSetting[]>([])

  watch(
    getColumns,
    (columns) => {
      columnSettings.value = buildSettings(columns, columnSettings.value)
    },
    { immediate: true },
  )

  const visibleColumns = computed<DataTableColumns<Row>>(() => {
    const columns = getColumns()
    const leading = columns.filter(column => !isConfigurable(column))
    const byKey = new Map(columns.filter(isConfigurable).map(column => [
      columnKey(column),
      column,
    ]))
    const ordered = columnSettings.value
      .filter(item => item.checked)
      .map(item => byKey.get(item.key))
      .filter((column): column is DataTableColumn<Row> => column !== undefined)
    return [
      ...leading,
      ...ordered,
    ] as DataTableColumns<Row>
  })

  function move(index: number, delta: -1 | 1): void {
    const target = index + delta
    const list = [...columnSettings.value]
    if (target < 0 || target >= list.length)
      return
    const [item] = list.splice(index, 1)
    list.splice(target, 0, item!)
    columnSettings.value = list
  }

  function resetColumns(): void {
    columnSettings.value = buildSettings(getColumns(), [])
  }

  return {
    columnSettings,
    visibleColumns,
    move,
    resetColumns,
  }
}
