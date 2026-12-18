<script setup lang="ts" generic="Row extends Record<string, unknown>, S extends object = Record<string, unknown>">
import { useTableColumns } from './use-table-columns'
import { useTableData } from './use-table-data'
import type { DataTablePageChange, DataTableProps, DataTableRowKey, DataTableSlotContext } from './types'

defineOptions({
  name: 'DataTable',
})

const props = withDefaults(defineProps<DataTableProps<Row, S>>(), {
  showAdvancedSearch: true,
  defaultExpanded: false,
  showSearchActions: true,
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
})

const emit = defineEmits<{
  (e: 'update:pageNum', value: number): void
  (e: 'update:pageSize', value: number): void
  (e: 'update:checkedRowKeys', value: DataTableRowKey[]): void
  (e: 'page-change', payload: DataTablePageChange): void
  (e: 'refresh'): void
  /** Fired after [Search]; payload is the committed query */
  (e: 'search', query: S): void
  /** Fired after [Reset] restored the search model */
  (e: 'reset'): void
  (e: 'update:searchModel', model: S): void
}>()

const slots = defineSlots<{
  'search'?: (context: DataTableSlotContext<S>) => unknown
  'advanced-search'?: (context: DataTableSlotContext<S>) => unknown
  'search-extra'?: (context: DataTableSlotContext<S>) => unknown
  'toolbar'?: () => unknown
  'toolbar-right'?: () => unknown
}>()

const searchState = useSearchState<S>(props, model => emit('update:searchModel', model))
const { searchModel } = searchState
const isExpanded = ref(props.defaultExpanded)

function search(): void {
  emit('search', searchState.commit())
}

function reset(): void {
  searchState.reset()
  emit('reset')
}

const slotContext = computed<DataTableSlotContext<S>>(() => ({
  searchModel: searchModel.value,
  search,
  reset,
  isExpanded: isExpanded.value,
}))

const { t } = useI18n()

const { columnSettings, visibleColumns, move: moveColumn, resetColumns: resetColumnSettings } = useTableColumns<Row>(() => props.columns)
const { tableSize, exporting, densityOptions, densityIcon, selectDensity, paginationConfig, exportExcel: handleExportExcel } = useTableData<Row, S>(props, {
  updatePageNum: value => emit('update:pageNum', value),
  updatePageSize: value => emit('update:pageSize', value),
  // eslint-disable-next-line vue/custom-event-name-casing -- keep backward-compatible event name for existing views
  pageChange: payload => emit('page-change', payload),
})
</script>

<template>
  <div class="data-table-container min-w-0 flex flex-col gap-4">
    <SearchPanel
      v-if="slots.search || slots['advanced-search']"
      :search-model="searchModel"
      :loading="loading"
      :show-actions="showSearchActions"
      :show-advanced-search="showAdvancedSearch"
      :expanded="isExpanded"
      @search="search"
      @reset="reset"
      @update:expanded="(value: boolean) => (isExpanded = value)"
    >
      <template v-if="slots.search" #default>
        <slot name="search" v-bind="slotContext" />
      </template>
      <template v-if="slots['advanced-search']" #advanced>
        <slot name="advanced-search" v-bind="slotContext" />
      </template>
      <template v-if="slots['search-extra']" #advanced-extra>
        <slot name="search-extra" v-bind="slotContext" />
      </template>
    </SearchPanel>

    <NCard :bordered="false" class="shadow-sm" content-style="padding: 16px;">
      <div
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
          <NDropdown
            trigger="click"
            :options="densityOptions"
            :value="tableSize"
            @select="selectDensity"
          >
            <NButton quaternary circle size="small" :aria-label="t('common.density')">
              <template #icon>
                <div :class="densityIcon" class="text-base" />
              </template>
            </NButton>
          </NDropdown>
          <NPopover trigger="click" placement="bottom-end">
            <template #trigger>
              <NButton quaternary circle size="small" :aria-label="t('common.columnSettings')">
                <template #icon>
                  <div class="i-tabler-columns-3 text-base" />
                </template>
              </NButton>
            </template>
            <div class="w-72 p-1 text-sm space-y-2.5">
              <div class="flex items-center justify-between border-b border-divider pb-2">
                <span class="font-medium">{{ t('common.columnSettings') }}</span>
                <NButton text size="small" type="primary" @click="resetColumnSettings">
                  {{ t('common.columnReset') }}
                </NButton>
              </div>
              <div class="text-xs text-text-3">
                {{ t('common.columnSettingsHint') }}
              </div>
              <div class="max-h-72 overflow-y-auto space-y-1">
                <div
                  v-for="(column, index) in columnSettings"
                  :key="column.key"
                  class="flex items-center gap-2 rounded-lg p-1.5 hover:bg-fill"
                >
                  <NCheckbox v-model:checked="column.checked" class="min-w-0 flex-1">
                    {{ column.title }}
                  </NCheckbox>
                  <NButton text size="small" :disabled="index === 0" @click="moveColumn(index, -1)">
                    <template #icon>
                      <div class="i-tabler-chevron-up text-sm" />
                    </template>
                  </NButton>
                  <NButton
                    text
                    size="small"
                    :disabled="index === columnSettings.length - 1"
                    @click="moveColumn(index, 1)"
                  >
                    <template #icon>
                      <div class="i-tabler-chevron-down text-sm" />
                    </template>
                  </NButton>
                </div>
              </div>
            </div>
          </NPopover>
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
        :columns="visibleColumns"
        :data="[...data]"
        :loading="loading"
        :row-key="rowKey"
        :pagination="paginationConfig"
        :scroll-x="scrollX"
        :bordered="bordered"
        :single-line="singleLine"
        :striped="striped"
        :size="tableSize"
        :checked-row-keys="checkedRowKeys"
        @update:checked-row-keys="(keys: DataTableRowKey[]) => emit('update:checkedRowKeys', keys)"
      />
    </NCard>
  </div>
</template>
