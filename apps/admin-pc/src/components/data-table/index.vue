<script setup lang="ts" generic="Row extends Record<string, unknown>, S extends object = Record<string, unknown>">
import { useTableColumns } from './use-table-columns'
import { useTableData } from './use-table-data'
import type { CommonModalInstance } from '../common-modal/types'
import type { DetailDrawerInstance } from '../detail-drawer/types'
import type { DataTableInstance, DataTablePageChange, DataTableProps, DataTableRowKey, DataTableSlotContext } from './types'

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
  bordered: true,
  singleLine: false,
  striped: false,
  title: '',
  exportFilename: '',
})

const emit = defineEmits<{
  (e: 'update:pageNum', value: number): void
  (e: 'update:pageSize', value: number): void
  (e: 'update:checkedRowKeys', value: DataTableRowKey[]): void
  (e: 'update:expandedRowKeys', value: DataTableRowKey[]): void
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
const { searchModel, query } = searchState
const isExpanded = ref(props.defaultExpanded)

function search(): void {
  emit('search', searchState.commit())
}

function reset(): void {
  searchState.reset()
  emit('reset')
}

/** Built-in CommonModal / DetailDrawer (pages must never mount their own NModal / CommonModal) */
const modalRef = ref<CommonModalInstance | null>(null)
const doOpen: CommonModalInstance['doOpen'] = ((config: Parameters<CommonModalInstance['doOpen']>[0]) =>
  modalRef.value?.doOpen(config as never) ?? Promise.resolve()) as CommonModalInstance['doOpen']
const doOpenAsync: CommonModalInstance['openAsync'] = ((config: Parameters<CommonModalInstance['openAsync']>[0]) =>
  modalRef.value?.openAsync(config as never) ?? Promise.resolve(undefined)) as CommonModalInstance['openAsync']
const doClose: CommonModalInstance['doClose'] = () => modalRef.value?.doClose()

const detailDrawerRef = ref<DetailDrawerInstance | null>(null)
const doOpenDetail: DetailDrawerInstance['doOpen'] = ((config: Parameters<DetailDrawerInstance['doOpen']>[0]) =>
  detailDrawerRef.value?.doOpen(config as never) ?? Promise.resolve()) as DetailDrawerInstance['doOpen']
const doOpenDetailAsync: DetailDrawerInstance['openAsync'] = ((config: Parameters<DetailDrawerInstance['openAsync']>[0]) =>
  detailDrawerRef.value?.openAsync(config as never) ?? Promise.resolve(undefined)) as DetailDrawerInstance['openAsync']
const doCloseDetail: DetailDrawerInstance['doClose'] = () => detailDrawerRef.value?.doClose()

const slotContext = computed<DataTableSlotContext<S>>(() => ({
  searchModel: searchModel.value,
  query: query.value,
  search,
  reset,
  isExpanded: isExpanded.value,
  doOpen,
  doOpenAsync,
  doClose,
  doOpenDetail,
  doOpenDetailAsync,
  doCloseDetail,
}))

defineExpose<DataTableInstance<S>>({
  search,
  reset,
  toggleExpand: () => {
    isExpanded.value = !isExpanded.value
  },
  doOpen,
  doOpenAsync,
  doClose,
  doOpenDetail,
  doOpenDetailAsync,
  doCloseDetail,
  get query() { return query.value },
  get searchModel() { return searchModel.value },
  get isExpanded() { return isExpanded.value },
})

const { t } = useI18n()

const { columnSettings, visibleColumns, dragIndex, dragOverIndex, startDrag, overDrag, drop, endDrag, move: moveColumn, resetColumns: resetColumnSettings } = useTableColumns<Row>(props)
const { tableSize, exporting, densityOptions, selectDensity, paginationConfig, exportExcel: handleExportExcel, rangeText, totalCountNumber } = useTableData<Row, S>(props, {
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

    <div class="min-w-0 space-y-4 border border-line rounded-xl bg-container p-5 shadow-sm">
      <div class="flex flex-wrap items-center justify-between gap-3">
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
                <div class="i-tabler-layout-rows text-sm" />
              </template>
            </NButton>
          </NDropdown>
          <NPopover trigger="click" placement="bottom-end">
            <template #trigger>
              <NButton quaternary circle size="small" :aria-label="t('common.columnSettings')">
                <template #icon>
                  <div class="i-tabler-columns-3 text-sm" />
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
                  draggable="true"
                  class="flex items-center gap-2 rounded-lg p-1.5"
                  :class="{ 'opacity-40': dragIndex === index, 'bg-fill': dragOverIndex === index }"
                  @dragstart="startDrag($event, index)"
                  @dragover="overDrag($event, index)"
                  @drop="drop($event, index)"
                  @dragend="endDrag"
                >
                  <div class="i-tabler-grip-vertical shrink-0 cursor-move text-base text-text-3" />
                  <NCheckbox v-model:checked="column.checked" :disabled="column.disabled" class="min-w-0 flex-1">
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
        v-bind="tableProps"
        :expanded-row-keys="expandedRowKeys"
        :columns="visibleColumns"
        :data="[...data]"
        :loading="loading"
        :row-key="rowKey"
        :pagination="false"
        :scroll-x="scrollX"
        :bordered="bordered"
        :single-line="singleLine"
        :striped="striped"
        :size="tableSize"
        :checked-row-keys="checkedRowKeys"
        @update:expanded-row-keys="(keys: DataTableRowKey[]) => emit('update:expandedRowKeys', keys)"
        @update:checked-row-keys="(keys: DataTableRowKey[]) => emit('update:checkedRowKeys', keys)"
      />

      <div
        v-if="rangeText || paginationConfig"
        class="flex flex-wrap items-center justify-between gap-3 border-t border-divider pt-2"
      >
        <div class="text-sm text-text-3">
          {{ rangeText }}
        </div>
        <NPagination
          v-if="paginationConfig && totalCountNumber > 0"
          v-bind="paginationConfig"
          size="small"
          show-quick-jumper
          class="ml-auto"
        />
      </div>
    </div>
    <CommonModal ref="modalRef" />
    <DetailDrawer ref="detailDrawerRef" />
  </div>
</template>

<style scoped>
.data-table-container :deep(.n-data-table) {
  border-radius: 0.5rem;
}
</style>
