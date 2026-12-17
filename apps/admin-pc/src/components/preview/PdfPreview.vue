<script setup lang="ts">
import pdfiumUrl from '@embedpdf/snippet/dist/pdfium.wasm?url'
import { PDFViewer } from '@embedpdf/vue-pdf-viewer'
import { NButton } from 'naive-ui'
import { computed, onErrorCaptured, ref, watch } from 'vue'
import { useI18n } from 'vue-i18n'
import type { PDFViewerConfig } from '@embedpdf/snippet'

defineOptions({
  name: 'PdfPreview',
})

const props = defineProps<{
  /** Server preview URL or local Blob ObjectURL. */
  url: string
  /** Original filename used for export inside EmbedPDF. */
  name: string
}>()

const { locale } = useI18n()
const useIframeFallback = ref(false)

watch(() => props.url, () => {
  useIframeFallback.value = false
})

onErrorCaptured(() => {
  useIframeFallback.value = true
  return false
})

const viewerConfig = computed<PDFViewerConfig>(() => ({
  src: props.url
    ? new URL(props.url, window.location.href).href
    : undefined,
  wasmUrl: new URL(pdfiumUrl, window.location.href).href,
  theme: { preference: 'system' },
  i18n: {
    defaultLocale: locale.value === 'zh-CN'
      ? 'zh-CN'
      : 'en',
    fallbackLocale: 'en',
  },
  stamp: { manifests: [] },
  fonts: { ui: null, signature: null },
  fontFallback: null,
  export: { defaultFileName: props.name || 'document.pdf' },
}))
</script>

<template>
  <div class="h-full min-h-0 w-full flex flex-col">
    <div
      v-if="url && !useIframeFallback"
      class="relative h-full min-h-0 w-full flex-1"
    >
      <PDFViewer
        :key="`${url}-${locale}`"
        :config="viewerConfig"
        class="h-full min-h-0 w-full"
      />
    </div>
    <div v-else-if="url" class="h-full min-h-0 w-full flex flex-col gap-2">
      <div class="flex items-center justify-end">
        <NButton size="small" quaternary @click="useIframeFallback = false">
          {{ locale === 'zh-CN' ? '切换增强 PDF 阅读器' : 'Switch to Enhanced PDF Viewer' }}
        </NButton>
      </div>
      <iframe
        :src="url"
        class="h-full min-h-0 w-full flex-1 border-0 rounded"
        :title="name || 'PDF Preview'"
      />
    </div>
    <div v-else role="alert" class="h-full flex items-center justify-center text-sm text-text-3">
      {{ locale === 'zh-CN' ? '文件预览地址不可用，请下载查看' : 'Preview URL unavailable, please download instead.' }}
    </div>
  </div>
</template>
