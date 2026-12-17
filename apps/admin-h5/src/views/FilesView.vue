<script setup lang="ts">
import { onBeforeUnmount, onMounted, ref } from 'vue'
import {
  showConfirmDialog,
  showFailToast,
  showSuccessToast,
  showToast,

} from 'vant'
import type { UploaderFileListItem } from 'vant'
import type {
  BlobUrlResult,
  FileInfoResp,
  StorageInstanceResp,
} from '@ciallo-admin/api-client'
import {
  classifyFilePreview,
  formatDateTime,
  formatFileSize,
  parseTotalCount,
} from '@web/common'
import { api, rawApi } from '../api/client'
import { useAuthStore } from '../stores/auth'

const authStore = useAuthStore()

const keyword = ref<string>('')
const selectedStorageId = ref<string>('')
const storages = ref<StorageInstanceResp[]>([])
const files = ref<FileInfoResp[]>([])
const pageNum = ref<number>(1)
const loading = ref<boolean>(false)
const finished = ref<boolean>(false)
const refreshing = ref<boolean>(false)
const uploading = ref<boolean>(false)

const previewOpen = ref<boolean>(false)
const previewFile = ref<FileInfoResp | null>(null)
const previewLoading = ref<boolean>(false)
const previewKind = ref<'image' | 'pdf' | 'video' | 'audio' | 'text' | 'none'>('none')
const previewText = ref<string>('')
const previewUrl = ref<string>('')
let activeBlobHandle: BlobUrlResult | null = null

function revokeActivePreview(): void {
  if (activeBlobHandle) {
    activeBlobHandle.revoke()
    activeBlobHandle = null
  }
  previewUrl.value = ''
  previewText.value = ''
}

async function loadStorages(): Promise<void> {
  if (!authStore.hasPerm('system:file:storage:query'))
    return
  const res = await api.safe.systemStorage.systemFileListStorages({
    meta: { silent: true },
  })
  if (res.ok) {
    storages.value = res.data
  }
}

async function loadFiles(reset = false): Promise<void> {
  if (!authStore.hasPerm('system:file:query')) {
    finished.value = true
    return
  }
  if (reset) {
    pageNum.value = 1
    files.value = []
    finished.value = false
  }
  loading.value = true
  try {
    const res = await api.systemFile.page({
      query: {
        pageNum: pageNum.value,
        pageSize: 15,
        keyword: keyword.value.trim() || undefined,
        storageId: selectedStorageId.value || undefined,
      },
    })
    if (reset) {
      files.value = res.records
    }
    else {
      files.value = [
        ...files.value,
        ...res.records,
      ]
    }
    const total = parseTotalCount(res.totalCount)
    if (files.value.length >= total || res.records.length === 0) {
      finished.value = true
    }
    else {
      pageNum.value += 1
    }
  }
  catch {
    finished.value = true
  }
  finally {
    loading.value = false
    refreshing.value = false
  }
}

function selectStorageFilter(storageId: string): void {
  selectedStorageId.value = storageId
  void loadFiles(true)
}

async function handleAfterRead(
  input: UploaderFileListItem | UploaderFileListItem[],
): Promise<void> {
  const items = Array.isArray(input)
    ? input
    : [input]
  uploading.value = true
  try {
    for (const item of items) {
      if (!item.file)
        continue
      const formData = new FormData()
      if (selectedStorageId.value) {
        formData.append('storageId', selectedStorageId.value)
      }
      formData.append('file', item.file, item.file.name)
      await rawApi.uploadFile<FileInfoResp>(
        '/api/v1/system/files/upload',
        formData,
      )
    }
    showSuccessToast('Uploaded')
    await loadFiles(true)
  }
  catch {
    // Toast already triggered by rawApi onErrorMessage.
  }
  finally {
    uploading.value = false
  }
}

async function openPreview(file: FileInfoResp): Promise<void> {
  revokeActivePreview()
  previewFile.value = file
  previewOpen.value = true
  const mimeBase = file.contentType.split(';', 1)[0]?.trim().toLowerCase() ?? ''
  if (mimeBase.startsWith('video/')) {
    previewKind.value = 'video'
  }
  else if (mimeBase.startsWith('audio/')) {
    previewKind.value = 'audio'
  }
  else {
    const kind = classifyFilePreview({
      filename: file.originalFilename,
      contentType: file.contentType,
    })
    previewKind.value
      = kind === 'image' || kind === 'pdf' || kind === 'text'
        ? kind
        : 'none'
  }

  if (previewKind.value === 'none') {
    return
  }

  previewLoading.value = true
  try {
    if (previewKind.value === 'text') {
      const res = await rawApi.fetchBlob(
        `/api/v1/system/files/${encodeURIComponent(file.id)}/preview`,
      )
      const text = await res.blob.text()
      previewText.value
        = text.length > 32768
          ? `${text.slice(0, 32768)}\n... (truncated)`
          : text
    }
    else {
      const handle = await rawApi.fetchFileBlobUrl(
        `/api/v1/system/files/${encodeURIComponent(file.id)}/preview`,
      )
      activeBlobHandle = handle
      previewUrl.value = handle.url
    }
  }
  catch {
    previewKind.value = 'none'
  }
  finally {
    previewLoading.value = false
  }
}

function closePreview(): void {
  previewOpen.value = false
  revokeActivePreview()
}

async function downloadFile(file: FileInfoResp): Promise<void> {
  try {
    const res = await rawApi.fetchBlob(
      `/api/v1/system/files/${encodeURIComponent(file.id)}/download`,
    )
    const url = URL.createObjectURL(res.blob)
    const link = document.createElement('a')
    link.href = url
    link.download = res.filename || file.originalFilename
    document.body.appendChild(link)
    link.click()
    link.remove()
    setTimeout(() => URL.revokeObjectURL(url), 1000)
    showToast('Download started')
  }
  catch {
    // Error handled globally.
  }
}

async function deleteFile(file: FileInfoResp): Promise<void> {
  try {
    await showConfirmDialog({
      title: 'Delete File',
      message: `Delete "${file.originalFilename}" from ${file.storageId}?`,
    })
  }
  catch {
    return
  }
  try {
    await api.systemFile.delete({
      params: { id: file.id },
    })
    showSuccessToast('Deleted')
    if (previewFile.value?.id === file.id) {
      closePreview()
    }
    files.value = files.value.filter(f => f.id !== file.id)
  }
  catch {
    // Error handled globally.
  }
}

async function copySha(sha: string): Promise<void> {
  try {
    await navigator.clipboard.writeText(sha)
    showSuccessToast('SHA-256 copied')
  }
  catch {
    showFailToast('Clipboard unavailable')
  }
}

onMounted(() => {
  void loadStorages()
  void loadFiles(true)
})

onBeforeUnmount(() => {
  revokeActivePreview()
})
</script>

<template>
  <div>
    <div class="bg-white border-b border-slate-100">
      <div class="flex items-center pr-3">
        <div class="flex-1">
          <van-search
            v-model="keyword"
            placeholder="Search filename, MIME, or SHA-256"
            @search="loadFiles(true)"
            @clear="loadFiles(true)"
          />
        </div>
        <van-uploader
          v-if="authStore.hasPerm('system:file:upload')"
          :after-read="handleAfterRead"
          :disabled="uploading"
        >
          <van-button
            type="primary"
            size="small"
            icon="plus"
            round
            :loading="uploading"
          >
            Upload
          </van-button>
        </van-uploader>
      </div>

      <div
        v-if="storages.length > 0"
        class="px-3 pb-2.5 flex gap-1.5 overflow-x-auto"
      >
        <van-tag
          :type="selectedStorageId === '' ? 'primary' : 'default'"
          :plain="selectedStorageId !== ''"
          round
          size="medium"
          class="cursor-pointer shrink-0"
          @click="selectStorageFilter('')"
        >
          All Storages
        </van-tag>
        <van-tag
          v-for="s in storages"
          :key="s.storageId"
          :type="selectedStorageId === s.storageId ? 'primary' : 'default'"
          :plain="selectedStorageId !== s.storageId"
          round
          size="medium"
          class="cursor-pointer shrink-0"
          @click="selectStorageFilter(s.storageId)"
        >
          {{ s.storageName }}{{ s.isDefault ? " ★" : "" }}
        </van-tag>
      </div>
    </div>

    <div v-if="!authStore.hasPerm('system:file:query')" class="h5-page">
      <van-empty description="Requires system:file:query permission" />
    </div>

    <van-pull-refresh v-else v-model="refreshing" @refresh="loadFiles(true)">
      <div class="h5-page">
        <van-list
          v-model:loading="loading"
          :finished="finished"
          finished-text="No more files"
          @load="loadFiles(false)"
        >
          <div v-if="files.length > 0" class="h5-card">
            <van-cell
              v-for="f in files"
              :key="f.id"
              :title="f.originalFilename"
              :label="`${formatFileSize(Number(f.size))} · ${f.contentType} · ${formatDateTime(Number(f.createdAt))}`"
              is-link
              @click="openPreview(f)"
            >
              <template #value>
                <van-tag plain type="primary">
                  {{ f.storageId }}
                </van-tag>
              </template>
            </van-cell>
          </div>
          <van-empty v-else-if="!loading" description="No uploaded files yet" />
        </van-list>
      </div>
    </van-pull-refresh>

    <!-- File Preview & Actions Popup -->
    <van-popup
      v-model:show="previewOpen"
      position="bottom"
      round
      closeable
      :style="{ maxHeight: '85vh' }"
      @closed="revokeActivePreview"
    >
      <div v-if="previewFile" class="p-4">
        <h3 class="text-base font-semibold m-0 pr-6 break-all">
          {{ previewFile.originalFilename }}
        </h3>
        <div class="text-xs text-slate-500 mt-1 mb-3">
          {{ formatFileSize(Number(previewFile.size)) }} · {{ previewFile.contentType }} · {{ previewFile.storageId }}
        </div>

        <div class="rounded-xl bg-slate-50 border border-slate-200/80 p-3 min-h-[140px] flex items-center justify-center overflow-auto max-h-[45vh]">
          <van-loading v-if="previewLoading" />
          <img
            v-else-if="previewKind === 'image' && previewUrl"
            :src="previewUrl"
            :alt="previewFile.originalFilename"
            class="max-w-full max-h-[40vh] object-contain rounded"
          >
          <iframe
            v-else-if="previewKind === 'pdf' && previewUrl"
            :src="previewUrl"
            title="PDF Preview"
            class="w-full h-[40vh] border-0 rounded"
          />
          <video
            v-else-if="previewKind === 'video' && previewUrl"
            :src="previewUrl"
            controls
            class="max-w-full max-h-[40vh] rounded"
          />
          <audio
            v-else-if="previewKind === 'audio' && previewUrl"
            :src="previewUrl"
            controls
            class="w-full"
          />
          <pre
            v-else-if="previewKind === 'text'"
            class="w-full text-xs text-slate-700 h5-mono whitespace-pre-wrap break-all m-0"
          >{{ previewText }}</pre>
          <div v-else class="text-center text-xs text-slate-400 py-4">
            Inline preview unavailable for this file type. Use Download below.
          </div>
        </div>

        <div class="mt-3 text-xs text-slate-500 h5-mono break-all flex items-center justify-between gap-2">
          <span class="truncate">SHA-256: {{ previewFile.sha256 }}</span>
          <van-button size="mini" plain @click="copySha(previewFile.sha256)">
            Copy
          </van-button>
        </div>

        <div class="flex gap-2 mt-4">
          <van-button
            block
            type="primary"
            size="small"
            icon="down"
            @click="downloadFile(previewFile)"
          >
            Download
          </van-button>
          <van-button
            v-if="authStore.hasPerm('system:file:delete')"
            block
            plain
            type="danger"
            size="small"
            icon="delete-o"
            @click="deleteFile(previewFile)"
          >
            Delete
          </van-button>
        </div>
      </div>
    </van-popup>
  </div>
</template>
