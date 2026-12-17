<script setup lang="ts">
import { NModal, useMessage } from 'naive-ui'
import { computed, onBeforeUnmount, ref, shallowRef } from 'vue'
import { useI18n } from 'vue-i18n'
import type { Component, CSSProperties } from 'vue'
import type {
  CommonModalConfig,
  CommonModalContentInstance,
  CommonModalInstance,
  ModalComponentLoader,
} from './common-modal/types'

export type { CommonModalConfig, CommonModalInstance, ModalComponent } from './common-modal/types'

defineOptions({
  name: 'CommonModal',
})

interface DialogSession {
  id: number
  component: Component
  params: unknown
  close: (payload?: unknown) => void
}

const { locale } = useI18n()
const message = useMessage()

const visible = ref(false)
const title = ref('')
const modalWidth = ref('680px')
const modalHeight = ref('')
const maskClosable = ref(false)
const closeOnEsc = ref(true)
const session = shallowRef<DialogSession | null>(null)
const contentRef = shallowRef<CommonModalContentInstance | null>(null)
const canClose = computed(() => contentRef.value?.canClose?.() !== false)

let requestSeq = 0
let disposed = false
let closeHandler: ((payload: unknown) => void) | undefined

const modalStyle = computed(() => ({
  width: modalWidth.value,
  maxWidth: 'calc(100vw - 32px)',
  maxHeight: 'calc(100vh - 64px)',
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

function normalizeWidth(width: number | string | undefined): string {
  if (width === undefined)
    return '680px'
  const normalized = typeof width === 'string'
    ? width.trim()
    : width
  if (normalized === '')
    return '680px'
  const numeric = Number(normalized)
  if (typeof normalized === 'number' || !Number.isNaN(numeric)) {
    return Number.isFinite(numeric) && numeric > 0
      ? `${numeric}px`
      : '680px'
  }
  return String(normalized)
}

function normalizeHeight(height: number | string | undefined): string {
  if (height === undefined)
    return ''
  const normalized = typeof height === 'string'
    ? height.trim()
    : height
  if (normalized === '')
    return ''
  const numeric = Number(normalized)
  if (typeof normalized === 'number' || !Number.isNaN(numeric)) {
    return Number.isFinite(numeric) && numeric > 0
      ? `${numeric}px`
      : ''
  }
  return String(normalized)
}

async function doOpen<P = Record<string, unknown>>(config: CommonModalConfig<P>): Promise<void> {
  if (disposed || (visible.value && !canClose.value))
    return

  const seq = ++requestSeq
  const {
    component,
    params,
    onClose,
    title: nextTitle,
    width,
    height,
    maskClosable: nextMaskClosable,
    closeOnEsc: nextCloseOnEsc,
  } = config

  let resolved: Component
  try {
    const loaded = typeof component === 'function'
      ? await (component as ModalComponentLoader)()
      : component
    resolved = loaded && typeof loaded === 'object' && 'default' in loaded
      ? (loaded as { default: Component }).default
      : (loaded as Component)
  }
  catch (error) {
    if (!disposed && seq === requestSeq) {
      message.error(locale.value === 'zh-CN'
        ? '弹窗加载失败，请重试'
        : 'Failed to load dialog content')
      console.error('[CommonModal] Failed to load component', error)
    }
    return
  }

  if (!resolved) {
    if (!disposed && seq === requestSeq) {
      message.error(locale.value === 'zh-CN'
        ? '弹窗内容加载失败'
        : 'Dialog component resolved to empty')
      console.error('[CommonModal] Component resolved to empty', component)
    }
    return
  }

  if (disposed || seq !== requestSeq || (visible.value && !canClose.value))
    return

  title.value = nextTitle ?? ''
  modalWidth.value = normalizeWidth(width)
  modalHeight.value = normalizeHeight(height)
  maskClosable.value = nextMaskClosable ?? false
  closeOnEsc.value = nextCloseOnEsc ?? true
  closeHandler = onClose
  session.value = {
    id: seq,
    component: resolved,
    params,
    close: (payload?: unknown) => {
      if (session.value?.id === seq && visible.value)
        doClose(payload)
    },
  }
  visible.value = true
}

function doClose(payload?: unknown): void {
  if (payload === undefined && visible.value && !canClose.value)
    return
  requestSeq++
  if (!visible.value)
    return
  const handler = closeHandler
  visible.value = false
  closeHandler = undefined
  handler?.(payload)
}

function handleUpdateShow(show: boolean): void {
  if (!show && visible.value)
    doClose()
}

function handleAfterLeave(): void {
  if (!visible.value)
    session.value = null
}

onBeforeUnmount(() => {
  disposed = true
  requestSeq++
  closeHandler = undefined
  session.value = null
})

defineExpose<CommonModalInstance>({
  doOpen,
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
    <div class="min-h-0 min-w-0 flex-1 overflow-x-auto overflow-y-auto pr-1">
      <component
        :is="session.component"
        v-if="session"
        :key="session.id"
        ref="contentRef"
        :params="session.params"
        @close="session.close"
      />
    </div>
  </NModal>
</template>
