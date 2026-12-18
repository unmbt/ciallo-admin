import { cloneSearchValue, equalSearchValue } from './search-value'
import type { Ref } from 'vue'

/**
 * 检索状态：草稿模型 + 已提交条件 + 提交 / 重置
 *
 * 表格页由 `DataTable` 托管，无表格页（看板 / 地图）由页面配合 `SearchPanel` 托管，
 * 两侧共用这一份实现，页面严禁再自建条件快照：
 * - `searchModel`（草稿）：控件直接双向绑定，变更不触发过滤与请求；
 * - `query`（已提交条件）：过滤、统计、地图与导出只读它；
 * - `commit()` / `reset()` 由检索区的【查询】/【重置】触发，`reset()` 同时还原草稿与已提交条件。
 *
 * 入参 `props` 提供受控草稿 `searchModel`（`v-model:search-model` 场景）与默认值工厂 `createSearchModel`；
 * `update` 为草稿变化回调，用于 `update:searchModel` 回写。
 */
export function useSearchState<S extends object>(
  props: { searchModel?: S, createSearchModel?: () => S },
  update: (model: S) => void = () => undefined,
) {
  const initial = cloneSearchValue(props.searchModel ?? props.createSearchModel?.() ?? {} as S)
  const draft = ref(cloneSearchValue(initial)) as Ref<S>
  const submitted = ref(cloneSearchValue(initial)) as Ref<S>
  let syncing = false

  watch(() => props.searchModel, (model) => {
    if (model !== undefined && !equalSearchValue(model, draft.value)) {
      syncing = true
      draft.value = cloneSearchValue(model)
      syncing = false
    }
  }, { deep: true, flush: 'sync' })

  watch(draft, (model) => {
    if (!syncing)
      update(cloneSearchValue(model))
  }, { deep: true, flush: 'sync' })

  onMounted(() => {
    if (props.searchModel === undefined)
      update(cloneSearchValue(draft.value))
  })

  const searchModel = computed(() => draft.value)
  const query = computed(() => submitted.value)

  function commit() {
    submitted.value = cloneSearchValue(searchModel.value)
    return cloneSearchValue(submitted.value)
  }

  function reset() {
    syncing = true
    draft.value = cloneSearchValue(props.createSearchModel?.() ?? {} as S)
    submitted.value = cloneSearchValue(draft.value)
    syncing = false
    update(cloneSearchValue(draft.value))
  }

  return { searchModel, query, commit, reset }
}
