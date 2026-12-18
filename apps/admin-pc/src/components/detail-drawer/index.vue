<script setup lang="ts">
/**
 * DetailDrawer 详情抽屉壳（doOpen / openAsync 命令式模式，与 CommonModal 对齐）
 *
 * 支持 `fields`（静态描述列表）、`loadFields`（异步描述列表）与 `component`（自定义内容组件）三种互斥形态，
 * 内容组件通过 `emit('close', payload)` 通知关闭，并可 `defineExpose({ canClose })` 防止提交中途误关。
 */
import { useLatestRequest } from '@/hooks'
import { copyText, normalizeCssLength, toast } from '@/utils'
import { useOverlaySession } from '../common-modal/use-overlay-session'
import DetailFieldsList from './DetailFieldsList.vue'
import type { DetailDrawerConfig, DetailDrawerInstance, DetailField } from './types'

export type { DetailDrawerConfig, DetailDrawerInstance, DetailField, DrawerComponent } from './types'

defineOptions({ name: 'DetailDrawer' })

const title = ref('详情')
const drawerWidth = ref<number | string>('520px')
const bodyPadding = ref<string | undefined>()
const labelWidth = ref('120px')
const errorText = ref('详情加载失败，请重试')
const fields = ref<DetailField[]>([])
const activeFieldsLoader = shallowRef<(() => Promise<DetailField[]>) | null>(null)

const fieldsTask = useLatestRequest(
  async (loader: () => Promise<DetailField[]>) => loader(),
  {
    onSuccess: (nextFields) => {
      fields.value = nextFields
    },
  },
)

const fieldsLoading = fieldsTask.loading
const fieldsFailed = fieldsTask.failed

const visibleFields = computed(() => fields.value.filter(field => field.visible !== false))

function reloadFields() {
  if (activeFieldsLoader.value)
    void fieldsTask.run(activeFieldsLoader.value)
}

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
  label: 'DetailDrawer',
  loadErrorMessage: '抽屉加载失败，请重试',
  emptyComponentMessage: '抽屉内容加载失败',
  onAfterClear: () => {
    fieldsTask.reset()
    activeFieldsLoader.value = null
    fields.value = []
  },
})

/** 未指定时返回 undefined，交回 naive-ui 主题里的默认内边距 */
const bodyContentStyle = computed(() => {
  if (!bodyPadding.value)
    return undefined
  return { padding: bodyPadding.value }
})

const labelStyle = computed(() => ({ width: labelWidth.value }))

async function handleCopyField(field: DetailField) {
  if (field.value === null || field.value === undefined || String(field.value) === '')
    return
  const copied = await copyText(String(field.value))
  if (copied)
    toast.success(`已复制${field.label}`)
  else
    toast.error(`复制${field.label}失败`)
}

function applyDrawerState(config: DetailDrawerConfig) {
  title.value = config.title ?? '详情'
  drawerWidth.value = normalizeCssLength(config.width, '520px')
  bodyPadding.value = config.bodyPadding
  labelWidth.value = normalizeCssLength(config.labelWidth, '120px')
  errorText.value = config.errorText ?? '详情加载失败，请重试'
  fieldsTask.reset()
  activeFieldsLoader.value = config.loadFields ?? null
  fields.value = config.fields ?? []
  if (config.loadFields && !config.component)
    void fieldsTask.run(config.loadFields)
}

const doOpen: DetailDrawerInstance['doOpen'] = ((config: DetailDrawerConfig) => openSession({
  component: config.component,
  params: config.params,
  onClose: config.onClose,
  applyState: () => applyDrawerState(config),
})) as DetailDrawerInstance['doOpen']

const openAsync: DetailDrawerInstance['openAsync'] = ((config: Omit<DetailDrawerConfig, 'onClose'>) => openSessionAsync({
  component: config.component,
  params: config.params,
  applyState: () => applyDrawerState(config),
})) as DetailDrawerInstance['openAsync']

defineExpose<DetailDrawerInstance>({
  doOpen,
  openAsync,
  doClose: () => doClose(),
})
</script>

<template>
  <NDrawer
    :show="visible"
    :width="drawerWidth"
    placement="right"
    :mask-closable="canClose"
    :close-on-esc="canClose"
    @update:show="handleUpdateShow"
    @after-leave="handleAfterLeave"
  >
    <NDrawerContent
      :title="title || undefined"
      :closable="canClose"
      :native-scrollbar="false"
      :body-content-style="bodyContentStyle"
    >
      <component
        :is="session.component"
        v-if="session && session.component"
        :key="session.id"
        :ref="setContentRef"
        :params="session.params"
        @close="session.close"
      />
      <div v-else-if="activeFieldsLoader" class="space-y-4">
        <AsyncState
          :loading="fieldsLoading"
          :failed="fieldsFailed"
          :error-text="errorText"
          @retry="reloadFields"
        >
          <DetailFieldsList
            :fields="visibleFields"
            :label-style="labelStyle"
            @copy="handleCopyField"
          />
        </AsyncState>
        <ModalFooter mode="close" @cancel="doClose()" />
      </div>
      <div v-else-if="visibleFields.length > 0" class="space-y-4">
        <DetailFieldsList
          :fields="visibleFields"
          :label-style="labelStyle"
          @copy="handleCopyField"
        />
        <ModalFooter mode="close" @cancel="doClose()" />
      </div>
    </NDrawerContent>
  </NDrawer>
</template>
