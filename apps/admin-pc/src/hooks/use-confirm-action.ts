import { toast } from '@/utils'
import { useSubmit } from './use-submit'

export interface ConfirmActionOptions<Args extends unknown[]> {
  /** 校验前置条件，返回 false 或抛错时取消执行、不弹错且保持确认框不关闭 */
  validate?: (...args: Args) => boolean | Promise<boolean>
  /** 操作成功后的提示文案 */
  successMessage?: string | ((...args: Args) => string)
  /** 操作成功后回调（如刷新表格/树）；内部异常不会把已完成的操作误判为失败 */
  onSuccess?: (...args: Args) => void | Promise<void>
}

/**
 * 列表/树节点确认写操作（如删除、启停切换）。
 * 基于 `useSubmit` 提供防重入、卸载保护与错误接管，返回 `boolean` 直接适配 `NPopconfirm` 回调契约。
 */
export function useConfirmAction<Args extends unknown[]>(
  task: (...args: Args) => Promise<void> | void,
  options: ConfirmActionOptions<Args> = {},
) {
  let active = true
  onScopeDispose(() => {
    active = false
  })

  const { busy, submit } = useSubmit(
    async (...args: Args) => {
      await task(...args)
      if (!active)
        return
      if (options.successMessage) {
        const msg = typeof options.successMessage === 'function'
          ? options.successMessage(...args)
          : options.successMessage
        if (msg)
          toast.success(msg)
      }
      if (options.onSuccess) {
        try {
          await options.onSuccess(...args)
        }
        catch (cause) {
          // 刷新类副作用失败不回滚主写操作成功状态，开发环境保留排障告警
          if (import.meta.env.DEV)
            console.error('[useConfirmAction] onSuccess 回调执行失败', cause)
        }
      }
    },
    {
      validate: options.validate,
    },
  )

  async function run(...args: Args): Promise<boolean> {
    const result = await submit(...args)
    return result.status === 'success'
  }

  return {
    busy,
    run,
  }
}
