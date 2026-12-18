<script setup lang="ts">
/**
 * CommonModal 通用弹窗壳（doOpen / openAsync 命令式模式）
 *
 * 用法约定：
 *  1. 宿主页面放置一个 <CommonModal ref="xxxRef" />（页面可共用同一个实例顺序打开不同弹窗），
 *     或在子组件中直接使用根级栈式弹窗 `useModal()`。
 *  2. 通过 `xxxRef.doOpen({ title, width, height, component, params, onClose })`
 *     或 `await xxxRef.openAsync({ title, width, component, params })` 弹出内容组件。
 *  3. 内容组件为「纯内容」组件：
 *     - 只接收 `params`（props 名固定为 params），内部不再自绘 NModal/标题/遮罩；
 *     - 通过 `emit('close', payload)` 通知关闭：带 payload 表示“业务提交成功/带结果关闭”，
 *       `close()`（不带参）表示取消 / 直接关闭；
 *     - 提交中防误关可 `defineExpose({ canClose })`。
 *  4. 弹窗限高：卡片标题固定、内容区滚动，内容组件的 modal-footer 吸附在滚动区底部。
 */
import { normalizeCssLength } from '@/utils'
import { useOverlaySession } from './use-overlay-session'
import type { CSSProperties } from 'vue'
import type { CommonModalConfig, CommonModalInstance } from './types'

export type { CommonModalConfig, CommonModalInstance, ModalComponent } from './types'

defineOptions({ name: 'CommonModal' })

const emit = defineEmits<{
  afterLeave: []
}>()

const title = ref('')
const modalWidth = ref('680px')
const modalHeight = ref('')
const maskClosable = ref(false)
const closeOnEsc = ref(true)

const {
  visible,
  session,
  setContentRef,
  canClose,
  openSession,
  openSessionAsync,
  doClose,
  handleUpdateShow,
  handleAfterLeave,
} = useOverlaySession({
  label: 'CommonModal',
  loadErrorMessage: '弹窗加载失败，请重试',
  emptyComponentMessage: '弹窗内容加载失败',
  onAfterClear: () => {
    emit('afterLeave')
  },
})

const modalStyle = computed(() => ({
  width: modalWidth.value,
  maxWidth: 'calc(100vw - 32px)',
  // 限高：内容超高时中间内容区滚动，标题与页脚保持固定可见
  maxHeight: 'calc(100vh - 64px)',
  // 指定高度时固定高度（仍受 maxHeight 上限约束），否则随内容自适应
  ...(modalHeight.value
    ? { height: modalHeight.value }
    : {}),
}))

const contentStyle: CSSProperties = {
  display: 'flex',
  flexDirection: 'column',
  minHeight: '0',
  overflow: 'hidden',
}

function applyModalState(config: Pick<CommonModalConfig, 'title' | 'width' | 'height' | 'maskClosable' | 'closeOnEsc'>) {
  title.value = config.title ?? ''
  modalWidth.value = normalizeCssLength(config.width, '680px')
  modalHeight.value = normalizeCssLength(config.height, '')
  maskClosable.value = config.maskClosable ?? false
  closeOnEsc.value = config.closeOnEsc ?? true
}

const doOpen: CommonModalInstance['doOpen'] = (async (config: CommonModalConfig) => {
  await openSession({
    component: config.component,
    componentRequired: true,
    params: config.params,
    onClose: config.onClose,
    applyState: () => applyModalState(config),
  })
  if (!visible.value)
    emit('afterLeave')
}) as CommonModalInstance['doOpen']

const openAsync: CommonModalInstance['openAsync'] = (async (config: Omit<CommonModalConfig, 'onClose'>) => {
  const result = await openSessionAsync({
    component: config.component,
    componentRequired: true,
    params: config.params,
    applyState: () => applyModalState(config),
  })
  if (!visible.value && !session.value)
    emit('afterLeave')
  return result
}) as CommonModalInstance['openAsync']

defineExpose<CommonModalInstance>({
  doOpen,
  openAsync,
  doClose: () => doClose(),
})
</script>

<template>
  <NModal
    :show="visible"
    preset="card"
    :title="title || undefined"
    :style="modalStyle"
    :content-style="contentStyle"
    :closable="canClose"
    :mask-closable="canClose && maskClosable"
    :close-on-esc="canClose && closeOnEsc"
    @update:show="handleUpdateShow"
    @after-leave="handleAfterLeave"
  >
    <div class="min-h-0 min-w-0 flex-1 overflow-x-auto overflow-y-auto pr-3">
      <component
        :is="session.component"
        v-if="session && session.component"
        :key="session.id"
        :ref="setContentRef"
        :params="session.params"
        @close="session.close"
      />
    </div>
  </NModal>
</template>
