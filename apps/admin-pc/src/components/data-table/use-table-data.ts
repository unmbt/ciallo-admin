import { parseTotalCount } from '@web/common'
import { exportTableToExcel, extractExcelColumnsFromDataTable } from '@/utils'
import type { PaginationProps } from 'naive-ui'
import type { DataTablePageChange, DataTableProps, TableSize } from './types'

export interface TableDataEmit {
  updatePageNum: (value: number) => void
  updatePageSize: (value: number) => void
  pageChange: (payload: DataTablePageChange) => void
}

/** Pagination, density and Excel export state for DataTable. */
export function useTableData<Row extends Record<string, unknown>, S extends object = Record<string, unknown>>(
  props: Readonly<DataTableProps<Row, S> & { pageNum: number, pageSize: number, totalCount: string | number, showPagination: boolean }>,
  emit: TableDataEmit,
) {
  const { t } = useI18n()
  const tableSize = ref<TableSize>('medium')
  const exporting = ref(false)

  const densityOptions = computed(() => ([
    {
      label: t('common.densityCompact'),
      key: 'small',
    },
    {
      label: t('common.densityDefault'),
      key: 'medium',
    },
    {
      label: t('common.densityLoose'),
      key: 'large',
    },
  ] as const).map(item => ({
    ...item,
    icon: tableSize.value === item.key
      ? () => h('div', { class: 'i-tabler-check text-primary text-sm' })
      : undefined,
  })))

  function selectDensity(key: string | number): void {
    if (key === 'small' || key === 'medium' || key === 'large')
      tableSize.value = key
  }

  const totalCountNumber = computed(() => parseTotalCount(props.totalCount))

  const rangeText = computed(() => {
    const total = parseTotalCount(props.totalCount)
    if (total <= 0)
      return ''
    const start = (props.pageNum - 1) * props.pageSize + 1
    const end = Math.min(props.pageNum * props.pageSize, total)
    return t('common.totalRange', { start, end, total })
  })

  const paginationConfig = computed<PaginationProps | false>(() => {
    if (!props.showPagination)
      return false
    const total = parseTotalCount(props.totalCount)
    return {
      page: props.pageNum,
      pageSize: props.pageSize,
      itemCount: total,
      showSizePicker: true,
      pageSizes: [10, 20, 50, 100],
      onUpdatePage: (page: number) => {
        emit.updatePageNum(page)
        emit.pageChange({ pageNum: page, pageSize: props.pageSize })
      },
      onUpdatePageSize: (size: number) => {
        emit.updatePageSize(size)
        emit.updatePageNum(1)
        emit.pageChange({ pageNum: 1, pageSize: size })
      },
    }
  })

  async function exportExcel(): Promise<void> {
    if (!props.exportFilename || exporting.value)
      return
    exporting.value = true
    try {
      const excelColumns = props.exportColumns?.length
        ? props.exportColumns
        : extractExcelColumnsFromDataTable(props.columns)
      await exportTableToExcel({
        filename: props.exportFilename,
        sheetName: props.title || 'Data',
        columns: excelColumns,
        rows: props.data,
      })
    }
    finally {
      exporting.value = false
    }
  }

  return {
    tableSize,
    exporting,
    densityOptions,
    selectDensity,
    rangeText,
    totalCountNumber,
    paginationConfig,
    exportExcel,
  }
}
