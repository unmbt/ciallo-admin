import { useLatestRequest } from './use-latest-request'

export interface ModalDetailOptions<TEntity> {
  /** 接口返回空实体时的错误提示 */
  notFoundMessage?: string
  /** 是否在挂载/初始化时自动加载（默认 true） */
  immediate?: boolean
  /** 是否监听 ID 变化自动重置并重新拉取（内联编辑面板场景开启，默认 false） */
  watch?: boolean
  /** 自定义响应式依赖源（如 `[target.mode, target.id, target.pid]`）；提供后自动监听变化 */
  watchSource?: () => unknown
  /** 切换目标前判断是否跳过本次重置与重载（如新增后平滑切入编辑态） */
  shouldSkipWatch?: () => boolean
  /** 详情加载成功后的回填回调 */
  onLoaded?: (entity: TEntity) => void
  /** 重置状态或切换目标时的清理回调 */
  onReset?: () => void
}

/**
 * 弹窗表单编辑态 / 内联编辑面板 / 只读详情抽屉通用详情加载 Hook。
 * 自动处理空实体报错、竞态丢弃、重新加载、挂载触发与可选响应式目标切换。
 */
export function useModalDetail<TEntity>(
  getId: () => string | null | undefined,
  fetcher: (id: string) => Promise<TEntity | null | undefined>,
  options: ModalDetailOptions<TEntity> = {},
) {
  const {
    notFoundMessage = '未找到对应的记录',
    immediate = true,
    watch: watchId = false,
    watchSource,
    shouldSkipWatch,
    onLoaded,
    onReset,
  } = options

  const detail = shallowRef<TEntity | null>(null)
  const isEdit = computed(() => Boolean(getId()))

  const task = useLatestRequest(async (id: string) => {
    const entity = await fetcher(id)
    if (!entity)
      throw new Error(notFoundMessage)
    return entity
  }, {
    onSuccess: (entity) => {
      detail.value = entity
      onLoaded?.(entity)
    },
  })

  function reload() {
    const id = getId()
    if (id)
      void task.run(id)
  }

  function reset() {
    task.reset()
    detail.value = null
    onReset?.()
  }

  if (watchSource || watchId) {
    const source = watchSource ?? getId
    watch(
      source,
      () => {
        if (shouldSkipWatch?.())
          return
        reset()
        reload()
      },
      { immediate },
    )
  }
  else if (immediate) {
    onMounted(() => {
      reload()
    })
  }

  return {
    isEdit,
    detail,
    loading: task.loading,
    failed: task.failed,
    reload,
    reset,
    run: task.run,
  }
}
