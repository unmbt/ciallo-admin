<script setup lang="ts" generic="Row extends Record<string, unknown>">
import { parseTotalCount } from '@web/common'
import { NButton, NCard, NDataTable, NTooltip } from 'naive-ui'
import { computed, ref } from 'vue'
import { useI18n } from 'vue-i18n'
import { exportTableToExcel, extractExcelColumnsFromDataTable } from '@/utils/excel'
import DynamicIcon from './DynamicIcon.vue'
import type { DataTableColumns, DataTableRowKey, PaginationProps } from 'naive-ui'
import type { ExcelColumnDef } from '@/utils/excel'

defineOptions({
  name: 'DataTable',
})

const props = withDefaults(
  defineProps<{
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
  }>(),
  {
    loading: false,
    pageNum: 1,
    pageSize: 20,
    totalCount: 0,
    showPagination: true,
    bordered: false,
    singleLine: false,
    striped: true,
    title: '',
    exportFilename: '',
  },
)

const emit = defineEmits<{
  (e: 'update:pageNum', value: number): void
  (e: 'update:pageSize', value: number): void
  (e: 'update:checkedRowKeys', value: DataTableRowKey[]): void
  (e: 'page-change', payload: { pageNum: number, pageSize: number }): void
  (e: 'refresh'): void
}>()

const { t } = useI18n()
const compact = ref(false)
const exporting = ref(false)

const showToolbar = computed(() =>
  Boolean(props.title || props.exportFilename),
)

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
    prefix: ({ itemCount }) => t('common.totalItems', { total: itemCount ?? 0 }),
    onUpdatePage: (page: number) => {
      emit('update:pageNum', page)
      // eslint-disable-next-line vue/custom-event-name-casing -- keep backward-compatible event name for existing views
      emit('page-change', { pageNum: page, pageSize: props.pageSize })
    },
    onUpdatePageSize: (size: number) => {
      emit('update:pageSize', size)
      emit('update:pageNum', 1)
      // eslint-disable-next-line vue/custom-event-name-casing -- keep backward-compatible event name for existing views
      emit('page-change', { pageNum: 1, pageSize: size })
    },
  }
})

async function handleExportExcel(): Promise<void> {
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
</script>

<template>
  <NCard :bordered="false" class="shadow-sm" content-style="padding: 16px;">
    <div
      v-if="showToolbar || $slots.toolbar || $slots['toolbar-right']"
      class="mb-4 flex flex-wrap items-center justify-between gap-3"
    >
      <div class="flex flex-wrap items-center gap-2">
        <span v-if="title" class="mr-2 text-base font-semibold text-text-1">{{ title }}</span>
        <slot name="toolbar" />
      </div>
      <div class="flex items-center gap-2">
        <slot name="toolbar-right" />
        <NTooltip v-if="exportFilename">
          <template #trigger>
            <NButton
              quaternary
              size="small"
              :loading="exporting"
              :disabled="data.length === 0"
              @click="handleExportExcel"
            >
              <template #icon>
                <DynamicIcon name="i-tabler-file-spreadsheet" :size="16" />
              </template>
              {{ t('common.exportExcel') }}
            </NButton>
          </template>
          {{ t('common.exportExcel') }}
        </NTooltip>
        <NTooltip>
          <template #trigger>
            <NButton
              quaternary
              size="small"
              :type="compact ? 'primary' : 'default'"
              @click="compact = !compact"
            >
              {{ compact ? t('common.densityCompact') : t('common.densityDefault') }}
            </NButton>
          </template>
          {{ t('common.density') }}
        </NTooltip>
        <NTooltip>
          <template #trigger>
            <NButton quaternary circle size="small" @click="emit('refresh')">
              <template #icon>
                <DynamicIcon name="i-tabler-refresh" :size="16" />
              </template>
            </NButton>
          </template>
          {{ t('common.refresh') }}
        </NTooltip>
      </div>
    </div>

    <NDataTable
      remote
      :columns="columns"
      :data="[...data]"
      :loading="loading"
      :row-key="rowKey"
      :pagination="paginationConfig"
      :scroll-x="scrollX"
      :bordered="bordered"
      :single-line="singleLine"
      :striped="striped"
      :size="compact ? 'small' : 'medium'"
      :checked-row-keys="checkedRowKeys"
      @update:checked-row-keys="(keys: DataTableRowKey[]) => emit('update:checkedRowKeys', keys)"
    />
  </NCard>
</template>
