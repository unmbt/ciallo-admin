<script setup lang="ts" generic="S extends object">
/**
 * 检索区（SearchPanel）
 *
 * `DataTable` 搜索区的独立形态，供无表格页面（看板 / 地图）与表格页共用：
 * 容器 + `NForm` 栅格 + 【查询】/【重置】/【高级搜索】按钮，宿主插槽内只写 `NFormItem`。
 *
 * 组件只负责呈现与提交事件，不持有检索状态：
 * - 表格页由 `DataTable` 托管（`useSearchState`）；
 * - 无表格页由页面托管（`useSearchState` + `commit` / `reset`）。
 */
interface SearchPanelSlotContext<T extends object> {
  /** 宿主草稿模型，控件直接双向绑定 */
  searchModel: T
  /** 等同点击【查询】 */
  search: () => void
  /** 等同点击【重置】 */
  reset: () => void
  /** 高级搜索是否展开 */
  isExpanded: boolean
}

const props = withDefaults(defineProps<{
  /** 宿主草稿模型 */
  searchModel: S
  /** 是否显示【查询】/【重置】按钮组 */
  showActions?: boolean
  /** 是否显示【高级搜索】按钮（需提供 `#advanced` 插槽） */
  showAdvancedSearch?: boolean
  /** 受控的高级搜索展开态 */
  expanded?: boolean
  /** 非受控时的默认展开态 */
  defaultExpanded?: boolean
  /** 查询按钮 loading */
  loading?: boolean
  /** 查询按钮文案 */
  searchText?: string
  /** 重置按钮文案 */
  resetText?: string
}>(), {
  showActions: true,
  showAdvancedSearch: true,
  expanded: undefined,
  defaultExpanded: false,
  loading: false,
  searchText: undefined,
  resetText: undefined,
})

const emit = defineEmits<{
  /** 点击【查询】（或区内回车）后触发，由托管方提交草稿条件 */
  'search': []
  /** 点击【重置】后触发，由托管方恢复初始条件 */
  'reset': []
  /** 高级搜索展开态变更（v-model:expanded，受控时由宿主更新） */
  'update:expanded': [expanded: boolean]
}>()
const slots = defineSlots<{
  'default'?: (context: SearchPanelSlotContext<S>) => unknown
  'advanced'?: (context: SearchPanelSlotContext<S>) => unknown
  'advanced-extra'?: (context: SearchPanelSlotContext<S>) => unknown
  'actions'?: () => unknown
}>()
const { t } = useI18n()
const resolvedSearchText = computed(() => props.searchText ?? t('common.search'))
const resolvedResetText = computed(() => props.resetText ?? t('common.reset'))

const innerExpanded = ref(props.defaultExpanded)
const isExpanded = computed(() => props.expanded ?? innerExpanded.value)

function search() {
  emit('search')
}

function reset() {
  emit('reset')
}

function toggleExpand() {
  const next = !isExpanded.value
  innerExpanded.value = next
  emit('update:expanded', next)
}

/**
 * naive-ui 下拉 / 日期 / 时间等面板根节点：展开时可见，收起时被卸载或被 `v-show` 隐藏
 * （NSelect 的菜单常驻 DOM，故不能只用“存在与否”判断）。
 */
const POPUP_PANEL_SELECTOR = [
  '.n-base-select-menu',
  '.n-tree-select-menu',
  '.n-cascader-menu',
  '.n-auto-complete-menu',
  '.n-popselect-menu',
  '.n-date-panel',
  '.n-time-picker-panel',
].join(', ')

/** 是否有展开中的下拉 / 日期 / 时间面板：此时回车属于控件自身（选中项、确认值）。 */
function hasExpandedPopup(): boolean {
  if (typeof document === 'undefined')
    return false
  return Array.from(document.querySelectorAll<HTMLElement>(POPUP_PANEL_SELECTOR))
    .some(panel => panel.style.display !== 'none')
}

/**
 * 检索区回车提交：区内**任意控件**聚焦时回车都等价于点【查询】，页面插槽无需再绑定 `@keydown.enter`。
 * 仅在以下情况把回车放行给控件自身：
 * - 输入法组合态（候选词未上屏）；
 * - 下拉 / 级联 / 树选择 / 日期 / 时间面板展开中（回车用于确认选项）；
 * - 文本域与可编辑元素（回车换行）、按钮与链接（回车即触发自身）。
 */
function handleSearchEnter(event: KeyboardEvent) {
  if (event.isComposing || event.keyCode === 229)
    return
  const target = event.target as HTMLElement | null
  if (!target || target.isContentEditable || target.tagName === 'TEXTAREA' || target.closest('button, a'))
    return
  if (hasExpandedPopup())
    return
  event.preventDefault()
  search()
}

const slotContext = computed<SearchPanelSlotContext<S>>(() => ({
  searchModel: props.searchModel,
  search,
  reset,
  isExpanded: isExpanded.value,
}))
</script>

<template>
  <div v-if="slots.default || slots.advanced" class="border border-line rounded-xl bg-container p-4.5 shadow-sm space-y-3.5">
    <!-- 检索项 NForm 由组件渲染：宿主插槽内只写 NFormItem，表单属性与栅格统一由组件下发 -->
    <NForm
      v-if="slots.default"
      inline :model="searchModel" :show-feedback="false" class="search-form-grid"
      @keydown.enter="handleSearchEnter"
    >
      <slot v-bind="slotContext" />
    </NForm>

    <div
      v-if="slots.advanced && isExpanded"
      class="border-divider pt-3.5 space-y-3"
      @keydown.enter="handleSearchEnter"
    >
      <NForm inline :model="searchModel" :show-feedback="false" class="search-form-grid">
        <slot name="advanced" v-bind="slotContext" />
      </NForm>
      <slot name="advanced-extra" v-bind="slotContext" />
    </div>

    <div
      v-if="showActions || slots.actions || (slots.advanced && showAdvancedSearch)"
      class="flex flex-wrap items-center justify-end gap-2 border-t border-divider pt-3.5"
    >
      <div v-if="slots.actions" class="mr-auto flex flex-wrap items-center gap-2">
        <slot name="actions" />
      </div>
      <template v-if="showActions">
        <NButton type="primary" size="small" :loading="loading" @click="search">
          <template #icon>
            <div class="i-tabler-search text-sm" />
          </template>
          {{ resolvedSearchText }}
        </NButton>
        <NButton secondary size="small" @click="reset">
          <template #icon>
            <div class="i-tabler-reload text-sm" />
          </template>
          {{ resolvedResetText }}
        </NButton>
        <NButton
          v-if="slots.advanced && showAdvancedSearch"
          text size="small" type="primary" :aria-expanded="isExpanded" @click="toggleExpand"
        >
          {{ isExpanded ? t('common.collapse') : t('common.advancedSearch') }}
          <template #icon>
            <div :class="isExpanded ? 'i-tabler-chevron-up' : 'i-tabler-chevron-down'" class="text-sm" />
          </template>
        </NButton>
      </template>
    </div>
  </div>
</template>

<style scoped>
/**
 * 检索区栅格统一（组件层唯一来源，宿主不再声明列数 / 间距）
 * - `.search-form-grid` 落在组件内置的 NForm 根节点上；
 * - 一行最多 5 个，基准分辨率 1920 下即为 5 个；
 * - 单元格最小 240px，窗口变窄时自动降列，避免长标签把控件压到不可用。
 */
.search-form-grid {
  display: grid;
  grid-template-columns: repeat(5, minmax(0, 1fr));
  grid-template-columns: repeat(auto-fill, minmax(max(240px, calc((100% - 4 * 16px) / 5)), 1fr));
  gap: 12px 16px;
  align-items: start;
}

@media (max-width: 767px) {
  .search-form-grid {
    grid-template-columns: minmax(0, 1fr);
  }
}

/* 单元格内间距由栅格 gap 统一控制，取消 NForm inline 的默认外边距 */
.search-form-grid :deep(.n-form-item) {
  width: 100%;
  margin-right: 0;
}

/* 控件随单元格收缩，写死宽度的控件不再溢出到相邻单元格 */
.search-form-grid :deep(.n-form-item-blank) {
  min-width: 0;
}

.search-form-grid :deep(.n-form-item-blank > *) {
  max-width: 100%;
}

/**
 * 日期 / 时间类控件补宽
 * naive-ui 仅 NInput / NSelect 默认 width: 100%，NDatePicker / NTimePicker 根节点无宽度规则，
 * 在 .n-form-item-blank（flex）中按内容宽度收缩，导致与同行输入框、下拉框不等宽。
 */
.search-form-grid :deep(.n-form-item-blank > .n-date-picker),
.search-form-grid :deep(.n-form-item-blank > .n-time-picker) {
  width: 100%;
}
</style>
