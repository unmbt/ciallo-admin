import { mergeExpandedTreeKeys } from '@/utils'
import type { ExpandableTreeLike } from '@/utils'
import { useLatestRequest } from './use-latest-request'

export interface TreeLoadResult<TNode extends ExpandableTreeLike, TItem = unknown> {
  /** 组装后的树节点数据 */
  treeData: TNode[]
  /** 原始平铺项列表（可选，透传给 onLoaded 供刷新后校正选中态） */
  items?: readonly TItem[]
  /** 首次加载时指定的默认展开 key（不传则交由 mergeExpandedTreeKeys 自动推算） */
  defaultExpandedKeys?: string[]
  /** 自动展开首个分支时的候选节点列表（默认取 treeData） */
  firstExpandCandidates?: readonly ExpandableTreeLike[]
}

export interface UseTreeStateOptions<TNode extends ExpandableTreeLike, TItem = unknown> {
  /** 异步加载并构建树结构 */
  load: () => Promise<TreeLoadResult<TNode, TItem>>
  /** 始终保持展开的节点 key（如 ['ROOT']） */
  alwaysExpandedKeys?: readonly string[]
  /** 无历史展开节点时是否自动展开首个可展开节点，默认 true */
  autoExpandFirst?: boolean
  /** 初始展开 key（默认与 alwaysExpandedKeys 一致） */
  initialExpandedKeys?: readonly string[]
  /** 是否在挂载时自动加载，默认 true */
  immediate?: boolean
  /** 树数据加载完成并合并展开态后的回调（常用于校正选中节点或触发联动查询） */
  onLoaded?: (payload: {
    treeData: TNode[]
    items: readonly TItem[]
    firstLoad: boolean
  }) => void
}

/**
 * 管理树状态组合 Hook：
 * 统一托管过滤关键词、树数据、展开态保活、选中态与竞态加载，消除各树形管理页的重复样板。
 */
export function useTreeState<TNode extends ExpandableTreeLike, TItem = unknown>(
  options: UseTreeStateOptions<TNode, TItem>,
) {
  const {
    load,
    alwaysExpandedKeys = [],
    autoExpandFirst = true,
    initialExpandedKeys = alwaysExpandedKeys,
    immediate = true,
    onLoaded,
  } = options

  const filterText = ref('')
  const treeData = ref<TNode[]>([]) as Ref<TNode[]>
  const expandedKeys = ref<string[]>([...initialExpandedKeys])
  const selectedKeys = ref<string[]>([])
  let initialized = false

  const task = useLatestRequest(load, {
    immediate,
    onSuccess: (result) => {
      const firstLoad = !initialized
      initialized = true
      treeData.value = result.treeData

      if (firstLoad && result.defaultExpandedKeys) {
        expandedKeys.value = [...result.defaultExpandedKeys]
      }
      else {
        const merged = mergeExpandedTreeKeys(result.treeData, expandedKeys.value, {
          alwaysInclude: alwaysExpandedKeys,
          autoExpandFirst,
          firstExpandCandidates: result.firstExpandCandidates,
        })
        expandedKeys.value = merged.length > alwaysExpandedKeys.length || !result.defaultExpandedKeys
          ? merged
          : [...result.defaultExpandedKeys]
      }

      onLoaded?.({
        treeData: result.treeData,
        items: result.items ?? [],
        firstLoad,
      })
    },
  })

  function reload() {
    return task.run()
  }

  function ensureExpanded(key?: string | null) {
    if (!key)
      return
    if (!expandedKeys.value.includes(key))
      expandedKeys.value = [...expandedKeys.value, key]
  }

  function setExpandedKeys(keys: readonly (string | number)[]) {
    expandedKeys.value = keys.map(String)
  }

  function clearSelection() {
    selectedKeys.value = []
  }

  const asyncStateProps = computed(() => ({
    loading: task.loading.value,
    failed: task.failed.value,
  }))

  return {
    filterText,
    treeData,
    expandedKeys,
    selectedKeys,
    loading: task.loading,
    failed: task.failed,
    error: task.error,
    asyncStateProps,
    reload,
    reset: task.reset,
    ensureExpanded,
    setExpandedKeys,
    clearSelection,
  }
}
