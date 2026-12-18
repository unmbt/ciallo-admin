import { mount } from '@vue/test-utils'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { defineComponent, h, reactive } from 'vue'
import { useTableData } from '@/components/data-table/use-table-data'
import { DEFAULT_LOCALE, i18n, setAppLocale } from '@/locales'
import enUS from '@/locales/en-US'
import { exportTableToExcel, extractExcelColumnsFromDataTable } from '@/utils'
import type { DataTableColumns, DataTableProps } from '@/components/data-table/types'
import type { TableDataEmit } from '@/components/data-table/use-table-data'

vi.mock('@/utils', async (importOriginal) => {
  const actual = await importOriginal<typeof import('@/utils')>()
  return {
    ...actual,
    exportTableToExcel: vi.fn().mockResolvedValue(undefined),
    extractExcelColumnsFromDataTable: vi.fn().mockReturnValue([
      { header: 'Name', key: 'name' },
    ]),
  }
})

interface DemoRow extends Record<string, unknown> {
  id: string
  name: string
}

const demoColumns: DataTableColumns<DemoRow> = [
  { title: 'Name', key: 'name' },
]

function mountTableData(
  overrides: Partial<DataTableProps<DemoRow> & {
    pageNum: number
    pageSize: number
    totalCount: string | number
    showPagination: boolean
  }> = {},
) {
  const props = reactive<DataTableProps<DemoRow> & {
    pageNum: number
    pageSize: number
    totalCount: string | number
    showPagination: boolean
  }>({
    columns: demoColumns,
    data: [
      { id: '1', name: 'Alice' },
    ],
    pageNum: 1,
    pageSize: 10,
    totalCount: 25,
    showPagination: true,
    ...overrides,
  })
  const emit: TableDataEmit = {
    updatePageNum: vi.fn(),
    updatePageSize: vi.fn(),
    pageChange: vi.fn(),
  }

  let state!: ReturnType<typeof useTableData<DemoRow>>
  const Host = defineComponent({
    setup() {
      state = useTableData(props, emit)
      return () => h('div')
    },
  })
  const wrapper = mount(Host, {
    global: {
      plugins: [i18n],
    },
  })
  return { props, emit, state, wrapper }
}

describe('useTableData', () => {
  afterEach(() => {
    setAppLocale(DEFAULT_LOCALE)
    vi.clearAllMocks()
  })

  it('manages density options and ignores invalid density keys', () => {
    setAppLocale('en-US')
    const { state, wrapper } = mountTableData()

    expect(state.tableSize.value).toBe('medium')
    expect(state.densityOptions.value.map(o => o.key)).toEqual(['small', 'medium', 'large'])
    expect(state.densityOptions.value.map(o => o.label)).toEqual([
      enUS.common.densityCompact,
      enUS.common.densityDefault,
      enUS.common.densityLoose,
    ])
    expect(state.densityOptions.value[1]?.icon).toBeTypeOf('function')
    expect(state.densityOptions.value[0]?.icon).toBeUndefined()
    expect(state.densityOptions.value[2]?.icon).toBeUndefined()

    state.selectDensity('small')
    expect(state.tableSize.value).toBe('small')
    expect(state.densityOptions.value[0]?.icon).toBeTypeOf('function')
    expect(state.densityOptions.value[1]?.icon).toBeUndefined()

    state.selectDensity('xl')
    state.selectDensity(99)
    expect(state.tableSize.value).toBe('small')

    wrapper.unmount()
  })

  it('computes totalCountNumber and rangeText for numeric, string, empty, and partial last pages', () => {
    setAppLocale('en-US')
    const { props, state, wrapper } = mountTableData({
      pageNum: 1,
      pageSize: 10,
      totalCount: '25',
    })

    expect(state.totalCountNumber.value).toBe(25)
    expect(state.rangeText.value).toContain('1')
    expect(state.rangeText.value).toContain('10')
    expect(state.rangeText.value).toContain('25')

    props.pageNum = 3
    expect(state.rangeText.value).toContain('21')
    expect(state.rangeText.value).toContain('25')

    props.totalCount = 0
    expect(state.totalCountNumber.value).toBe(0)
    expect(state.rangeText.value).toBe('')

    props.totalCount = '0'
    expect(state.rangeText.value).toBe('')

    wrapper.unmount()
  })

  it('builds paginationConfig and emits page/pageSize updates (resetting pageNum on size change)', () => {
    const { props, emit, state, wrapper } = mountTableData({
      pageNum: 2,
      pageSize: 20,
      totalCount: '120',
      showPagination: true,
    })

    const cfg = state.paginationConfig.value
    expect(cfg).not.toBe(false)
    if (cfg !== false) {
      expect(cfg.page).toBe(2)
      expect(cfg.pageSize).toBe(20)
      expect(cfg.itemCount).toBe(120)
      expect(cfg.showSizePicker).toBe(true)
      expect(cfg.pageSizes).toEqual([10, 20, 50, 100])

      const onUpdatePage = Array.isArray(cfg.onUpdatePage)
        ? cfg.onUpdatePage[0]
        : cfg.onUpdatePage
      onUpdatePage?.(4)
      expect(emit.updatePageNum).toHaveBeenCalledWith(4)
      expect(emit.pageChange).toHaveBeenCalledWith({ pageNum: 4, pageSize: 20 })

      const onUpdatePageSize = Array.isArray(cfg.onUpdatePageSize)
        ? cfg.onUpdatePageSize[0]
        : cfg.onUpdatePageSize
      onUpdatePageSize?.(50)
      expect(emit.updatePageSize).toHaveBeenCalledWith(50)
      expect(emit.updatePageNum).toHaveBeenCalledWith(1)
      expect(emit.pageChange).toHaveBeenCalledWith({ pageNum: 1, pageSize: 50 })
    }

    props.showPagination = false
    expect(state.paginationConfig.value).toBe(false)

    wrapper.unmount()
  })

  it('exports Excel with extracted or custom columns, guards concurrency, and resets exporting on error', async () => {
    const mockedExport = vi.mocked(exportTableToExcel)
    const mockedExtract = vi.mocked(extractExcelColumnsFromDataTable)

    const { state: noFileState, wrapper: w1 } = mountTableData({ exportFilename: undefined })
    await noFileState.exportExcel()
    expect(mockedExport).not.toHaveBeenCalled()
    w1.unmount()

    let resolveExport!: () => void
    mockedExport.mockImplementationOnce(() => new Promise<void>((resolve) => {
      resolveExport = resolve
    }))

    const { props, state, wrapper } = mountTableData({
      exportFilename: 'users.xlsx',
      title: 'Users',
    })
    const first = state.exportExcel()
    expect(state.exporting.value).toBe(true)
    // Concurrent call is ignored while exporting
    await state.exportExcel()
    expect(mockedExport).toHaveBeenCalledTimes(1)
    expect(mockedExtract).toHaveBeenCalledWith(demoColumns)
    expect(mockedExport).toHaveBeenCalledWith({
      filename: 'users.xlsx',
      sheetName: 'Users',
      columns: [
        { header: 'Name', key: 'name' },
      ],
      rows: props.data,
    })

    resolveExport()
    await first
    expect(state.exporting.value).toBe(false)

    // Custom exportColumns skip extractExcelColumnsFromDataTable and reset on rejection
    mockedExtract.mockClear()
    const customColumns = [
      { header: 'ID', key: 'id' as const },
    ]
    props.exportColumns = customColumns
    props.title = undefined
    mockedExport.mockRejectedValueOnce(new Error('disk full'))

    await expect(state.exportExcel()).rejects.toThrow('disk full')
    expect(mockedExtract).not.toHaveBeenCalled()
    expect(mockedExport).toHaveBeenLastCalledWith({
      filename: 'users.xlsx',
      sheetName: 'Data',
      columns: customColumns,
      rows: props.data,
    })
    expect(state.exporting.value).toBe(false)

    wrapper.unmount()
  })
})
