<script setup lang="ts">
import {
  createFilePreviewRenderer,
  useDocxPreview,
  useExcelPreview,
} from './useDocumentPreview'
import type { DocumentPreviewKind, FilePreviewRenderer } from './useDocumentPreview'

defineOptions({
  name: 'DocumentFilePreview',
})

const props = defineProps<{
  /** Pre-fetched Blob from authenticated `rawApi.fetchBlob` */
  blob?: Blob | null
  /** Optional fallback URL if `blob` is not provided */
  url?: string
  /** Office document format: DOCX or Excel spreadsheet */
  kind: DocumentPreviewKind
}>()

const { t } = useI18n()

const container = ref<HTMLElement | null>(null)
const viewport = ref<HTMLElement | null>(null)
const loading = ref(false)
const failed = ref(false)

let renderSeq = 0
let release = (): void => {}

async function renderDocument(): Promise<void> {
  const seq = ++renderSeq
  release()

  const host = container.value
  const sourceBlob = props.blob ?? null
  const sourceUrl = props.url ?? ''
  if (!host || (!sourceBlob && !sourceUrl)) {
    loading.value = false
    failed.value = Boolean(!sourceBlob && !sourceUrl)
    return
  }

  loading.value = true
  failed.value = false

  const target = document.createElement('div')
  target.className = 'h-full min-h-0 w-full'
  host.replaceChildren(target)

  const controller = new AbortController()
  let renderer: FilePreviewRenderer | undefined
  let disposed = false

  release = () => {
    disposed = true
    controller.abort()
    target.remove()
    renderer?.destroy()
    renderer = undefined
  }

  try {
    let blob = sourceBlob
    if (!blob) {
      const response = await fetch(sourceUrl, { signal: controller.signal })
      if (!response.ok)
        throw new Error(`HTTP ${response.status}`)
      blob = await response.blob()
    }
    if (disposed || seq !== renderSeq)
      return

    const instance = await createFilePreviewRenderer(props.kind, target)
    if (disposed || seq !== renderSeq) {
      instance.destroy()
      return
    }
    renderer = instance
    await renderer.preview(blob)
    if (!disposed && seq === renderSeq) {
      loading.value = false
    }
  }
  catch {
    if (!disposed && seq === renderSeq) {
      loading.value = false
      failed.value = true
    }
  }
}

watch(
  [
    container,
    () => props.blob,
    () => props.url,
    () => props.kind,
  ],
  () => {
    void renderDocument()
  },
  { flush: 'post', immediate: true },
)

onScopeDispose(() => {
  renderSeq++
  release()
})

const docx = useDocxPreview(
  container,
  viewport,
  () => props.kind === 'docx' && !loading.value && !failed.value,
)
const excel = useExcelPreview(
  container,
  viewport,
  () => props.kind === 'excel' && !loading.value && !failed.value,
)

const { zoom, setZoom, currentPage, pageCount, fitToWidth, fitWidth, goToPage, syncPage } = docx
const enabled = computed(() => (props.kind === 'docx'
  ? docx.enabled.value
  : excel.enabled.value))
</script>

<template>
  <div class="h-full min-h-0 w-full flex flex-col border border-line rounded-lg overflow-hidden">
    <div
      role="toolbar"
      :aria-label="t('components.documentPreview.toolbarLabel')"
      class="flex shrink-0 flex-wrap items-center justify-between gap-2 border-b border-line bg-container px-3 py-2"
    >
      <div v-if="kind === 'docx'" class="flex items-center gap-1">
        <NButton
          quaternary
          size="small"
          :aria-label="t('file.zoomOut')"
          :title="t('file.zoomOut')"
          :disabled="!enabled || zoom <= 25"
          @click="setZoom(zoom - 10)"
        >
          <template #icon>
            <DynamicIcon name="i-tabler-minus" :size="15" />
          </template>
        </NButton>
        <NInputNumber
          :value="zoom"
          :min="25"
          :max="300"
          :show-button="false"
          :disabled="!enabled"
          size="small"
          :input-props="{ 'aria-label': t('components.documentPreview.zoomLabel') }"
          class="w-24"
          @update:value="setZoom"
        >
          <template #suffix>
            %
          </template>
        </NInputNumber>
        <NButton
          quaternary
          size="small"
          :aria-label="t('file.zoomIn')"
          :title="t('file.zoomIn')"
          :disabled="!enabled || zoom >= 300"
          @click="setZoom(zoom + 10)"
        >
          <template #icon>
            <DynamicIcon name="i-tabler-plus" :size="15" />
          </template>
        </NButton>
        <NDivider vertical />
        <NButton
          quaternary
          size="small"
          :type="fitToWidth ? 'primary' : undefined"
          :disabled="!enabled"
          @click="fitWidth"
        >
          <template #icon>
            <DynamicIcon name="i-tabler-arrows-horizontal" :size="15" />
          </template>
          {{ t('file.fitWidth') }}
        </NButton>
        <NButton
          quaternary
          size="small"
          :disabled="!enabled"
          :title="t('components.documentPreview.resetZoom')"
          @click="setZoom(100)"
        >
          100%
        </NButton>
      </div>

      <div v-if="kind === 'docx'" class="flex items-center gap-2">
        <NButton
          quaternary
          size="small"
          :aria-label="t('components.documentPreview.prevPage')"
          :title="t('components.documentPreview.prevPage')"
          :disabled="!enabled || currentPage <= 1"
          @click="goToPage(currentPage - 1)"
        >
          <template #icon>
            <DynamicIcon name="i-tabler-chevron-left" :size="15" />
          </template>
        </NButton>
        <NInputNumber
          :value="currentPage"
          :min="1"
          :max="pageCount || 1"
          :show-button="false"
          :disabled="!enabled"
          size="small"
          :input-props="{ 'aria-label': t('components.documentPreview.pageLabel') }"
          class="w-16"
          @update:value="goToPage"
        />
        <span class="whitespace-nowrap text-sm text-text-3">{{ t('components.documentPreview.pageSuffix', { total: pageCount }) }}</span>
        <NButton
          quaternary
          size="small"
          :aria-label="t('components.documentPreview.nextPage')"
          :title="t('components.documentPreview.nextPage')"
          :disabled="!enabled || currentPage >= pageCount"
          @click="goToPage(currentPage + 1)"
        >
          <template #icon>
            <DynamicIcon name="i-tabler-chevron-right" :size="15" />
          </template>
        </NButton>
      </div>

      <div v-else class="flex items-center gap-2">
        <NButton quaternary size="small" :disabled="!enabled" @click="excel.scrollToStart">
          <template #icon>
            <DynamicIcon name="i-tabler-arrow-up-left" :size="15" />
          </template>
          {{ t('components.documentPreview.scrollTopLeft') }}
        </NButton>
        <NButton quaternary size="small" :disabled="loading" @click="renderDocument">
          <template #icon>
            <DynamicIcon name="i-tabler-refresh" :size="15" />
          </template>
          {{ t('components.documentPreview.reload') }}
        </NButton>
      </div>
    </div>

    <div class="relative min-h-0 flex-1">
      <div
        v-if="loading"
        role="status"
        class="absolute inset-0 z-10 flex items-center justify-center gap-3 bg-container text-sm text-text-2"
      >
        <NSpin size="small" />
        <span>{{ t('components.documentPreview.loadingText') }}</span>
      </div>
      <div
        v-if="failed"
        role="alert"
        class="absolute inset-0 z-10 flex flex-col items-center justify-center gap-3 bg-container text-sm text-text-2"
      >
        <span>{{ t('components.documentPreview.failedText') }}</span>
        <NButton size="small" @click="renderDocument">
          {{ t('components.documentPreview.retry') }}
        </NButton>
      </div>
      <div
        ref="viewport"
        class="absolute inset-0"
        :class="kind === 'docx' ? 'docx-reader overflow-auto bg-fill' : 'overflow-hidden bg-container'"
        :style="kind === 'docx' ? { '--docx-zoom': zoom / 100 } : undefined"
        @scroll.passive="syncPage"
      >
        <div ref="container" class="h-full w-full" />
      </div>
    </div>
  </div>
</template>

<style scoped>
.docx-reader :deep(.vue-office-docx) {
  height: auto;
  overflow: visible;
}

.docx-reader :deep(.docx-wrapper) {
  min-width: max-content;
  padding: 24px;
  background: transparent;
}

.docx-reader :deep(section.docx) {
  flex-shrink: 0;
  margin: 0 auto 24px;
  zoom: var(--docx-zoom);
  box-shadow: 0 1px 6px rgb(0 0 0 / 8%);
}

.docx-reader :deep(section.docx:last-child) {
  margin-bottom: 0;
}
</style>
