import { getNaiveUiBridge } from '@/api/ui-bridge'

/**
 * 全局轻量消息提示收口：统一经 Naive UI bridge 派发，兼顾非组件上下文。
 */
export const toast = {
  success(content: string) {
    getNaiveUiBridge()?.message.success(content)
  },
  warning(content: string) {
    getNaiveUiBridge()?.message.warning(content)
  },
  error(content: string) {
    getNaiveUiBridge()?.message.error(content)
  },
  info(content: string) {
    getNaiveUiBridge()?.message.info(content)
  },
}
