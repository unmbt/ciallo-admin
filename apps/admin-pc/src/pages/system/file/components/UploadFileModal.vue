<script setup lang="ts">
import { rawApi } from '@/api/client'
import type { UploadCustomRequestOptions } from 'naive-ui'
import type { FileInfoResp } from '@ciallo-admin/api-client'
import type { UploadFileParams, UploadFileResult } from './types'

const props = defineProps<{ params?: UploadFileParams }>()
const emit = defineEmits<{ close: [payload?: UploadFileResult] }>()

const { t } = useI18n()

const uploadTargetStorageId = ref<string | null>(null)

async function handleCustomUpload(
  options: UploadCustomRequestOptions,
): Promise<void> {
  const rawFile = options.file.file
  if (!rawFile) {
    options.onError()
    return
  }
  const formData = new FormData()
  if (uploadTargetStorageId.value) {
    formData.append('storageId', uploadTargetStorageId.value)
  }
  formData.append('file', rawFile, rawFile.name)
  try {
    const uploaded = await rawApi.uploadFile<FileInfoResp>(
      '/api/v1/system/files/upload',
      formData,
    )
    options.onFinish()
    emit('close', { filename: uploaded.originalFilename })
  }
  catch {
    options.onError()
  }
}
</script>

<template>
  <div class="flex flex-col gap-4">
    <NFormItem v-if="props.params?.canQueryStorage" :label="t('dataPage.file.uploadTargetLabel')" :show-feedback="false">
      <NSelect
        v-model:value="uploadTargetStorageId"
        :options="props.params?.storageOptions ?? []"
        :placeholder="t('dataPage.file.uploadDefaultPlaceholder')"
        clearable
      />
    </NFormItem>
    <NUpload
      :show-file-list="false"
      :custom-request="handleCustomUpload"
    >
      <NUploadDragger>
        <div class="flex flex-col items-center gap-2 py-4">
          <div class="i-tabler-cloud-upload text-4xl text-primary" />
          <span class="text-sm text-text-2">{{ t('dataPage.file.uploadDragHint') }}</span>
        </div>
      </NUploadDragger>
    </NUpload>
  </div>
</template>
