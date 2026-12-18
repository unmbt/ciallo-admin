import { useModalDetail } from './use-modal-detail'
import { useNaiveForm } from './use-naive-form'
import { useSubmit } from './use-submit'
import type { ComputedRef, ShallowRef } from 'vue'

export interface ModalFormSubmitContext<TEntity = unknown> {
  /** 是否处于编辑态（`Boolean(getId?.())`） */
  isEdit: boolean
  /** 当前记录 ID（规范化后的非空串或 undefined） */
  id: string | undefined
  /** 最近一次加载成功的原始详情实体（常用于编辑提交时保留服务端透传字段） */
  detail: TEntity | null
}

export interface ModalFormOptions<TEntity = unknown, TResult = void> {
  /** 读取记录 ID；与 fetchDetail 同时提供时启用编辑态详情加载 */
  getId?: () => string | null | undefined
  /** 编辑态详情拉取函数 */
  fetchDetail?: (id: string) => Promise<TEntity | null | undefined>
  /** 接口返回空实体时的错误提示 */
  notFoundMessage?: string
  /** 是否在挂载/初始化时自动拉取详情（默认 true） */
  immediate?: boolean
  /** 是否监听 ID 变化自动重置并重新拉取（右栏内联编辑面板开启，默认 false） */
  watch?: boolean
  /** 自定义响应式依赖源（如 `[props.target.mode, props.target.id, props.target.pid]`）；提供后自动监听变化 */
  watchSource?: () => unknown
  /** 切换目标前判断是否跳过本次重置与重载（如新增成功后平滑切入编辑态） */
  shouldSkipWatch?: () => boolean
  /** 详情加载成功后的表单回填回调 */
  onLoaded?: (entity: TEntity) => void
  /** 切换目标或手动重置时的表单重置回调（执行前会自动调用 restoreValidation） */
  onReset?: () => void
  /** 提交前附加校验（在详情状态门禁与 NForm 校验之后执行，返回 false 阻止提交） */
  beforeSubmit?: () => boolean | Promise<boolean>
  /** 实际持久化逻辑（校验通过后触发，自动注入 `{ isEdit, id, detail }`） */
  onSubmit: (ctx: ModalFormSubmitContext<TEntity>) => Promise<TResult> | TResult
  /** 提交成功后的同步回调（常用于 emit('close', true)） */
  onSuccess?: (result: TResult) => void
  /** 外部额外禁用提交的条件（如关联字典/依赖树仍在加载） */
  extraDisabled?: () => boolean
}

/**
 * 弹窗/抽屉/内联编辑面板通用表单组合 Hook：
 * 串联 `useNaiveForm` + `useModalDetail` + `useSubmit`，
 * 默认内置详情加载/失败防提交门禁、目标切换重置、表单校验、防重提交与 `canClose` 关闭守卫。
 */
export function useModalForm<TEntity = unknown, TResult = void>(
  options: ModalFormOptions<TEntity, TResult>,
) {
  const { setFormRef, validate, validateField, restoreValidation } = useNaiveForm()

  function handleReset() {
    options.onReset?.()
    void restoreValidation()
  }

  const detailState = options.getId && options.fetchDetail
    ? useModalDetail<TEntity>(options.getId, options.fetchDetail, {
        notFoundMessage: options.notFoundMessage,
        immediate: options.immediate,
        watch: options.watch,
        watchSource: options.watchSource,
        shouldSkipWatch: options.shouldSkipWatch,
        onLoaded: options.onLoaded,
        onReset: handleReset,
      })
    : (() => {
        if (options.watchSource) {
          watch(
            options.watchSource,
            () => {
              if (options.shouldSkipWatch?.())
                return
              handleReset()
            },
            { immediate: options.immediate ?? true },
          )
        }
        return {
          isEdit: computed(() => Boolean(options.getId?.())) as ComputedRef<boolean>,
          detail: shallowRef<TEntity | null>(null) as ShallowRef<TEntity | null>,
          loading: computed(() => false),
          failed: computed(() => false),
          reload: () => {},
          reset: handleReset,
        }
      })()

  const submitDisabled = computed(() =>
    detailState.loading.value
    || detailState.failed.value
    || Boolean(options.extraDisabled?.()),
  )

  const { busy: submitting, submit, canClose } = useSubmit(
    async () => {
      const rawId = options.getId?.()
      const id = rawId && rawId.trim()
        ? rawId.trim()
        : undefined
      return options.onSubmit({
        isEdit: detailState.isEdit.value,
        id,
        detail: detailState.detail.value,
      })
    },
    {
      validate: async () => {
        if (submitDisabled.value)
          return false
        await validate()
        if (options.beforeSubmit && await options.beforeSubmit() === false)
          return false
        return true
      },
      onSuccess: options.onSuccess,
    },
  )

  /** 可直接 `v-bind` 给 `<AsyncState>` 的加载与失败状态 */
  const asyncStateProps = computed(() => ({
    loading: detailState.loading.value,
    failed: detailState.failed.value,
  }))

  /** 可直接 `v-bind` 给 `<ModalFooter>` 的提交态与禁用态 */
  const footerProps = computed(() => ({
    loading: submitting.value,
    disabled: submitDisabled.value,
  }))

  return {
    setFormRef,
    validate,
    validateField,
    restoreValidation,
    isEdit: detailState.isEdit,
    detail: detailState.detail,
    detailLoading: detailState.loading,
    detailFailed: detailState.failed,
    reloadDetail: detailState.reload,
    resetDetail: detailState.reset,
    submitting,
    submitDisabled,
    asyncStateProps,
    footerProps,
    submit,
    canClose,
  }
}
