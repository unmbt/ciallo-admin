import type { DataTableColumns } from 'naive-ui'
import type { ColumnSettingItem } from './types'

export function useTableColumns<T>(props: { columns?: DataTableColumns<T> }) {
  const { t } = useI18n()
  const columnSettings = ref<ColumnSettingItem[]>([])
  const dragIndex = ref<number | null>(null)
  const dragOverIndex = ref<number | null>(null)

  function identity(column: DataTableColumns<T>[number], index: number): string {
    if ('key' in column && column.key !== undefined)
      return `key:${typeof column.key}:${column.key}`
    if (column.type)
      return `type:${column.type}`
    return `index:${index}`
  }

  function columnTitle(column: DataTableColumns<T>[number], index: number): string {
    if ('title' in column && typeof column.title === 'string')
      return column.title
    if (column.type === 'selection')
      return t('common.columnSelection')
    if (column.type === 'expand')
      return t('common.columnExpand')
    return t('common.columnIndex', { index: index + 1 })
  }

  const entries = computed(() => (props.columns ?? []).map((column, index) => ({
    key: identity(column, index),
    column,
    title: columnTitle(column, index),
  })))

  function endDrag() {
    dragIndex.value = null
    dragOverIndex.value = null
  }

  function reconcile(reset = false) {
    const defaults = entries.value.map(({ key, title, column }) => ({
      key,
      title,
      checked: true,
      disabled: column.type === 'selection',
    }))
    if (reset) {
      columnSettings.value = defaults
    }
    else {
      const available = new Map(defaults.map(item => [item.key, item]))
      const retained: ColumnSettingItem[] = []
      for (const previous of columnSettings.value) {
        const item = available.get(previous.key)
        if (item) {
          retained.push({ ...item, checked: item.disabled || previous.checked })
          available.delete(previous.key)
        }
      }
      columnSettings.value = [
        ...retained,
        ...available.values(),
      ]
    }
    endDrag()
  }

  watch(entries, () => reconcile(), { immediate: true })

  const visibleColumns = computed<DataTableColumns<T>>(() => {
    const available = new Map(entries.value.map(item => [item.key, item.column]))
    return columnSettings.value.flatMap((setting) => {
      const column = available.get(setting.key)
      return column && (setting.checked || setting.disabled)
        ? [column]
        : []
    })
  })

  function startDrag(event: DragEvent, index: number) {
    dragIndex.value = index
    if (event.dataTransfer) {
      event.dataTransfer.effectAllowed = 'move'
      event.dataTransfer.setData('text/plain', String(index))
    }
  }

  function overDrag(event: DragEvent, index: number) {
    if (dragIndex.value === null)
      return
    event.preventDefault()
    dragOverIndex.value = index
  }

  function drop(event: DragEvent, index: number) {
    event.preventDefault()
    if (dragIndex.value !== null && index >= 0 && index < columnSettings.value.length) {
      const item = columnSettings.value.splice(dragIndex.value, 1)[0]
      if (item)
        columnSettings.value.splice(index, 0, item)
    }
    endDrag()
  }

  function move(index: number, offset: number) {
    const target = index + offset
    if (target < 0 || target >= columnSettings.value.length)
      return
    const item = columnSettings.value.splice(index, 1)[0]
    if (item)
      columnSettings.value.splice(target, 0, item)
  }

  return {
    columnSettings,
    visibleColumns,
    dragIndex,
    dragOverIndex,
    startDrag,
    overDrag,
    drop,
    endDrag,
    move,
    resetColumns: () => reconcile(true),
  }
}
