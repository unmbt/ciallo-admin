<script setup lang="ts">
import { extractProblemMessage } from '@ciallo-admin/api-client'
import { useClipboard } from '@vueuse/core'
import { formatFileSize } from '@web/common'
import { rawApi } from '@/api/client'
import { detectPreviewMode } from './utils'
import type { ExtendedPreviewMode, FilePreviewParams } from './utils'

defineOptions({
  name: 'FilePreviewModal',
})

const props = defineProps<{
  params?: FilePreviewParams
}>()
const emit = defineEmits<{
  close: []
}>()

const fileId = computed(() => props.params?.fileId ?? null)
const filename = computed(() => props.params?.filename ?? '')
const contentType = computed(() => props.params?.contentType ?? '')
const size = computed(() => props.params?.size ?? null)
const PdfPreview = defineAsyncComponent(() => import('./preview/PdfPreview.vue'))
const DocumentFilePreview = defineAsyncComponent(() => import('./preview/DocumentFilePreview.vue'))

const { t } = useI18n()
const { copy, copied } = useClipboard()

const loading = ref(false)
const downloading = ref(false)
const errorText = ref('')
const resolvedType = ref('')
const resolvedName = ref('')
const objectUrl = ref<string | null>(null)
const textContent = ref<string | null>(null)
const previewBlob = shallowRef<Blob | null>(null)

let revokeUrl: (() => void) | null = null
let abortCtrl: AbortController | null = null

function cleanup(): void {
  if (abortCtrl) {
    abortCtrl.abort()
    abortCtrl = null
  }
  if (revokeUrl) {
    revokeUrl()
    revokeUrl = null
  }
  objectUrl.value = null
  textContent.value = null
  previewBlob.value = null
}

const previewMode = computed<ExtendedPreviewMode>(() =>
  detectPreviewMode(resolvedName.value || filename.value, resolvedType.value || contentType.value),
)

const isRichDocMode = computed(() =>
  previewMode.value === 'pdf' || previewMode.value === 'docx' || previewMode.value === 'excel',
)

async function loadPreview(): Promise<void> {
  cleanup()
  errorText.value = ''
  resolvedName.value = filename.value || ''
  resolvedType.value = contentType.value || ''
  if (!fileId.value)
    return

  loading.value = true
  const controller = new AbortController()
  abortCtrl = controller
  try {
    const path = `/api/v1/system/files/${encodeURIComponent(fileId.value)}/preview`
    const result = await rawApi.fetchBlob(path, {
      signal: controller.signal,
      meta: { silent: true },
    })
    if (controller.signal.aborted)
      return

    resolvedType.value = result.contentType
    resolvedName.value = result.filename || filename.value || `file-${fileId.value}`

    const mode = detectPreviewMode(resolvedName.value, resolvedType.value)
    if (mode === 'text' && result.blob.size <= 512 * 1024) {
      textContent.value = await result.blob.text()
    }
    else if (mode === 'docx' || mode === 'excel') {
      previewBlob.value = result.blob
    }
    else if (mode === 'image' || mode === 'pdf' || mode === 'video' || mode === 'audio') {
      const url = URL.createObjectURL(result.blob)
      objectUrl.value = url
      revokeUrl = () => URL.revokeObjectURL(url)
    }
  }
  catch (err) {
    if (!controller.signal.aborted) {
      errorText.value = extractProblemMessage(
        err,
        t('components.filePreview.loadFailed'),
      )
    }
  }
  finally {
    if (!controller.signal.aborted) {
      loading.value = false
    }
  }
}

async function handleDownload(): Promise<void> {
  if (!fileId.value || downloading.value)
    return
  downloading.value = true
  try {
    const path = `/api/v1/system/files/${encodeURIComponent(fileId.value)}/download`
    const result = await rawApi.fetchFileBlobUrl(path)
    try {
      const anchor = document.createElement('a')
      anchor.href = result.url
      anchor.download
        = result.filename || resolvedName.value || filename.value || `file-${fileId.value}`
      document.body.appendChild(anchor)
      anchor.click()
      anchor.remove()
    }
    finally {
      setTimeout(() => result.revoke(), 1000)
    }
  }
  finally {
    downloading.value = false
  }
}

async function handleCopyText(): Promise<void> {
  if (textContent.value !== null) {
    await copy(textContent.value)
  }
}

watch(
  fileId,
  () => {
    void loadPreview()
  },
  { immediate: true },
)

onBeforeUnmount(() => {
  cleanup()
})
</script>

<template>
  <div class="flex flex-col gap-3">
    <div class="flex items-center justify-between gap-2">
      <div class="min-w-0 flex items-center gap-2">
        <DynamicIcon name="i-tabler-eye" :size="18" class="text-primary" />
        <span class="truncate font-medium">{{ resolvedName || filename || t('file.previewTitle') }}</span>
        <span v-if="size !== null && size !== undefined" class="shrink-0 text-sm text-text-3">
          {{ formatFileSize(size) }}
        </span>
      </div>
      <NSpace :size="8">
        <NButton
          v-if="previewMode === 'text' && textContent !== null"
          size="small"
          quaternary
          @click="handleCopyText"
        >
          <template #icon>
            <DynamicIcon :name="copied ? 'i-tabler-check' : 'i-tabler-copy'" :size="15" />
          </template>
          {{ copied ? t('common.copied') : t('common.copy') }}
        </NButton>
        <NButton
          size="small"
          type="primary"
          :loading="downloading"
          :disabled="!fileId"
          @click="handleDownload"
        >
          <template #icon>
            <DynamicIcon name="i-tabler-download" :size="15" />
          </template>
          {{ t('common.download') }}
        </NButton>
      </NSpace>
    </div>
    <NSpin :show="loading">
      <div
        class="w-full flex flex-col items-center justify-center"
        :class="isRichDocMode ? 'h-72vh' : 'min-h-320px'"
      >
        <NAlert v-if="errorText" type="error" class="w-full" :bordered="false">
          {{ errorText }}
        </NAlert>

        <template v-else-if="previewMode === 'image' && objectUrl">
          <NImage
            :src="objectUrl"
            :alt="resolvedName || t('file.previewTitle')"
            object-fit="contain"
            :img-props="{ style: 'max-height: 70vh; max-width: 100%; border-radius: 6px;' }"
          />
        </template>

        <template v-else-if="previewMode === 'pdf' && objectUrl">
          <PdfPreview
            :url="objectUrl"
            :name="resolvedName || filename || 'document.pdf'"
          />
        </template>

        <template v-else-if="(previewMode === 'docx' || previewMode === 'excel') && previewBlob">
          <DocumentFilePreview
            :blob="previewBlob"
            :kind="previewMode"
          />
        </template>

        <template v-else-if="previewMode === 'video' && objectUrl">
          <video
            :src="objectUrl"
            controls
            class="max-h-70vh max-w-full rounded bg-black"
          />
        </template>

        <template v-else-if="previewMode === 'audio' && objectUrl">
          <div class="w-full max-w-520px flex flex-col items-center gap-4 py-8">
            <div class="h-16 w-16 flex items-center justify-center rounded-2xl bg-primary/10 text-primary">
              <DynamicIcon name="i-tabler-music" :size="32" />
            </div>
            <div class="text-sm font-medium text-text-1 truncate max-w-full">
              {{ resolvedName || filename }}
            </div>
            <audio :src="objectUrl" controls class="w-full" />
          </div>
        </template>

        <template v-else-if="previewMode === 'text' && textContent !== null">
          <pre
            class="m-0 max-h-70vh w-full overflow-auto whitespace-pre-wrap break-words border border-line rounded-lg bg-fill p-4 text-xs leading-relaxed text-text-1 font-mono"
          >{{ textContent }}</pre>
        </template>

        <template v-else-if="!loading">
          <div class="flex flex-col items-center justify-center gap-3 py-8 text-center">
            <DynamicIcon name="i-tabler-files" :size="40" class="text-text-3 opacity-70" />
            <div class="text-sm text-text-2">
              {{ t('file.unsupportedPreview') }}
            </div>
            <code
              v-if="resolvedType || contentType"
              class="rounded bg-fill px-2 py-0.5 text-xs text-text-3"
            >
              {{ resolvedType || contentType }}
            </code>
            <NSpace class="mt-1">
              <NButton type="primary" :loading="downloading" @click="handleDownload">
                <template #icon>
                  <DynamicIcon name="i-tabler-download" :size="15" />
                </template>
                {{ t('common.download') }}
              </NButton>
            </NSpace>
          </div>
        </template>
      </div>
    </NSpin>
    <ModalFooter mode="close" @cancel="emit('close')" />
  </div>
</template>
