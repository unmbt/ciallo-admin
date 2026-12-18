import { mount } from '@vue/test-utils'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { defineComponent, h, nextTick, reactive } from 'vue'
import { useTableColumns } from '@/components/data-table/use-table-columns'
import { DEFAULT_LOCALE, i18n, setAppLocale } from '@/locales'
import enUS from '@/locales/en-US'
import type { DataTableColumns } from 'naive-ui'

interface Row {
  id: string
  name: string
  age: number
}

function mountTableColumns(initialColumns?: DataTableColumns<Row>) {
  const props = reactive<{ columns?: DataTableColumns<Row> }>({
    columns: initialColumns,
  })
  let state!: ReturnType<typeof useTableColumns<Row>>
  const Host = defineComponent({
    setup() {
      state = useTableColumns(props)
      return () => h('div')
    },
  })
  const wrapper = mount(Host, {
    global: {
      plugins: [i18n],
    },
  })
  return { props, state, wrapper }
}

function createDragEvent(withDataTransfer = true) {
  const preventDefault = vi.fn()
  const setData = vi.fn()
  const dataTransfer = withDataTransfer
    ? { effectAllowed: '', setData }
    : null
  return {
    event: { preventDefault, dataTransfer } as unknown as DragEvent,
    preventDefault,
    setData,
    dataTransfer,
  }
}

describe('useTableColumns', () => {
  afterEach(() => {
    setAppLocale(DEFAULT_LOCALE)
  })

  it('builds columnSettings with proper identities, titles, and disabled selection flag', () => {
    setAppLocale('en-US')
    const { state, wrapper } = mountTableColumns([
      { type: 'selection' },
      {
        type: 'expand',
        renderExpand: () => '',
      },
      { key: 'name', title: 'Full Name' },
      {
        key: 42,
        title: () => h('span', 'Numeric'),
      },
    ])

    expect(state.columnSettings.value).toEqual([
      {
        key: 'type:selection',
        title: enUS.common.columnSelection,
        checked: true,
        disabled: true,
      },
      {
        key: 'type:expand',
        title: enUS.common.columnExpand,
        checked: true,
        disabled: false,
      },
      {
        key: 'key:string:name',
        title: 'Full Name',
        checked: true,
        disabled: false,
      },
      {
        key: 'key:number:42',
        title: expect.stringContaining('4'),
        checked: true,
        disabled: false,
      },
    ])
    expect(state.visibleColumns.value).toHaveLength(4)

    wrapper.unmount()
  })

  it('filters visibleColumns by checked state while always keeping disabled selection column visible', () => {
    const { state, wrapper } = mountTableColumns([
      { type: 'selection' },
      { key: 'name', title: 'Name' },
      { key: 'age', title: 'Age' },
    ])

    state.columnSettings.value[0]!.checked = false
    state.columnSettings.value[1]!.checked = false

    expect(state.visibleColumns.value).toHaveLength(2)
    expect(state.visibleColumns.value[0]).toMatchObject({ type: 'selection' })
    expect(state.visibleColumns.value[1]).toMatchObject({ key: 'age' })

    wrapper.unmount()
  })

  it('reconciles updated columns preserving user order and checked state, dropping removed, appending new', async () => {
    const { props, state, wrapper } = mountTableColumns([
      { type: 'selection' },
      { key: 'name', title: 'Name' },
      { key: 'age', title: 'Age' },
    ])

    state.columnSettings.value[0]!.checked = false
    state.columnSettings.value[2]!.checked = false
    state.move(2, -1) // age before name
    expect(state.columnSettings.value.map(item => item.key)).toEqual([
      'type:selection',
      'key:string:age',
      'key:string:name',
    ])

    props.columns = [
      { type: 'selection' },
      { key: 'name', title: 'Updated Name' },
      { key: 'id', title: 'ID' },
    ]
    await nextTick()

    expect(state.columnSettings.value).toEqual([
      {
        key: 'type:selection',
        title: expect.any(String),
        checked: true,
        disabled: true,
      },
      {
        key: 'key:string:name',
        title: 'Updated Name',
        checked: true,
        disabled: false,
      },
      {
        key: 'key:string:id',
        title: 'ID',
        checked: true,
        disabled: false,
      },
    ])

    wrapper.unmount()
  })

  it('supports move, drag-and-drop reordering, and resetColumns', () => {
    const { state, wrapper } = mountTableColumns([
      { key: 'id', title: 'ID' },
      { key: 'name', title: 'Name' },
      { key: 'age', title: 'Age' },
    ])

    // Out-of-bounds move is a no-op
    state.move(0, -1)
    state.move(2, 1)
    expect(state.columnSettings.value.map(c => c.key)).toEqual([
      'key:string:id',
      'key:string:name',
      'key:string:age',
    ])

    // overDrag without active drag does nothing
    const idleOver = createDragEvent()
    state.overDrag(idleOver.event, 1)
    expect(idleOver.preventDefault).not.toHaveBeenCalled()
    expect(state.dragOverIndex.value).toBeNull()

    // Full drag from index 0 to index 2
    const start = createDragEvent()
    state.startDrag(start.event, 0)
    expect(state.dragIndex.value).toBe(0)
    expect(start.dataTransfer?.effectAllowed).toBe('move')
    expect(start.setData).toHaveBeenCalledWith('text/plain', '0')

    const over = createDragEvent()
    state.overDrag(over.event, 2)
    expect(over.preventDefault).toHaveBeenCalledOnce()
    expect(state.dragOverIndex.value).toBe(2)

    const dropEv = createDragEvent(false)
    state.drop(dropEv.event, 2)
    expect(dropEv.preventDefault).toHaveBeenCalledOnce()
    expect(state.columnSettings.value.map(c => c.key)).toEqual([
      'key:string:name',
      'key:string:age',
      'key:string:id',
    ])
    expect(state.dragIndex.value).toBeNull()
    expect(state.dragOverIndex.value).toBeNull()

    // Toggle checked and start a drag, then reset
    state.columnSettings.value[0]!.checked = false
    state.startDrag(createDragEvent(false).event, 1)
    state.resetColumns()
    expect(state.columnSettings.value.map(c => c.key)).toEqual([
      'key:string:id',
      'key:string:name',
      'key:string:age',
    ])
    expect(state.columnSettings.value.every(c => c.checked)).toBe(true)
    expect(state.dragIndex.value).toBeNull()

    wrapper.unmount()
  })

  it('handles undefined columns gracefully', () => {
    const { state, wrapper } = mountTableColumns(undefined)
    expect(state.columnSettings.value).toEqual([])
    expect(state.visibleColumns.value).toEqual([])
    wrapper.unmount()
  })
})
