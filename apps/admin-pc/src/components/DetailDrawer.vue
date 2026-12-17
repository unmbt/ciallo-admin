<script setup lang="ts">
import { NDescriptions, NDescriptionsItem, NDrawer, NDrawerContent, useMessage } from 'naive-ui'
import { onBeforeUnmount, ref, shallowRef } from 'vue'
import { useI18n } from 'vue-i18n'
import type { Component } from 'vue'
import type {
  DetailDrawerConfig,
  DetailDrawerInstance,
  DrawerComponentLoader,
} from './detail-drawer/types'

export type { DetailDrawerConfig, DetailDrawerInstance, DetailField, DrawerComponent } from './detail-drawer/types'

defineOptions({
  name: 'DetailDrawer',
})

interface DrawerSession {
  id: number
  component: Component | null
  params: unknown
  close: (payload?: unknown) => void
}

const { t, locale } = useI18n()
const message = useMessage()

const visible = ref(false)
const title = ref('')
const drawerWidth = ref<number | string>(520)
const fields = ref<DetailDrawerConfig['fields']>([])
const session = shallowRef<DrawerSession | null>(null)

let requestSeq = 0
let disposed = false
let closeHandler: ((payload: unknown) => void) | undefined

function normalizeWidth(width: number | string | undefined): number | string {
  if (width === undefined || width === '')
    return 520
  if (typeof width === 'number') {
    return width > 0
      ? width
      : 520
  }
  const numeric = Number(width.trim())
  if (!Number.isNaN(numeric)) {
    return numeric > 0
      ? numeric
      : 520
  }
  return width
}

async function doOpen<P = Record<string, unknown>>(config: DetailDrawerConfig<P>): Promise<void> {
  if (disposed)
    return

  const seq = ++requestSeq
  const { component, params, onClose, title: nextTitle, width, fields: nextFields } = config
  let resolved: Component | null = null

  if (component !== undefined) {
    try {
      const loaded = typeof component === 'function'
        ? await (component as DrawerComponentLoader)()
        : component
      resolved = loaded && typeof loaded === 'object' && 'default' in loaded
        ? (loaded as { default: Component }).default
        : (loaded as Component)
    }
    catch (error) {
      if (!disposed && seq === requestSeq) {
        message.error(locale.value === 'zh-CN'
          ? '抽屉加载失败，请重试'
          : 'Failed to load drawer content')
        console.error('[DetailDrawer] Failed to load component', error)
      }
      return
    }
    if (disposed || seq !== requestSeq)
      return
  }

  title.value = nextTitle ?? t('common.detail')
  drawerWidth.value = normalizeWidth(width)
  closeHandler = onClose
  fields.value = nextFields ?? []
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
  if (!visible.value) {
    session.value = null
    fields.value = []
  }
}

onBeforeUnmount(() => {
  disposed = true
  requestSeq++
  closeHandler = undefined
  session.value = null
  fields.value = []
})

defineExpose<DetailDrawerInstance>({
  doOpen,
  doClose: () => doClose(),
})
</script>

<template>
  <NDrawer
    :show="visible"
    :width="drawerWidth"
    placement="right"
    @update:show="handleUpdateShow"
    @after-leave="handleAfterLeave"
  >
    <NDrawerContent :title="title || undefined" closable :native-scrollbar="false">
      <component
        :is="session.component"
        v-if="session && session.component"
        :key="session.id"
        :params="session.params"
        @close="session.close"
      />
      <NDescriptions v-else :column="1" bordered label-placement="left" size="small">
        <NDescriptionsItem v-for="field in fields" :key="field.label" :label="field.label">
          {{ field.value ?? '—' }}
        </NDescriptionsItem>
      </NDescriptions>
    </NDrawerContent>
  </NDrawer>
</template>
