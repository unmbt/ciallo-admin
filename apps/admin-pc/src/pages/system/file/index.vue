<script setup lang="ts">
import { formatDateTime, formatFileSize } from '@web/common'
import { api, rawApi } from '@/api/client'
import {
  showInfoMessage,
  showSuccessMessage,
} from '@/api/ui-bridge'
import { resolveFilePreviewWidth } from '@/components/file-preview-modal'
import { useAuthStore } from '@/stores/auth'
import type { DataTableInstance } from '@/components/data-table/types'
import type {
  FileInfoResp,
  StorageInstanceResp,
} from '@ciallo-admin/api-client'
import type { DataTableColumns, SelectOption } from 'naive-ui'
import type { VNodeChild } from 'vue'

const { t } = useI18n()
const authStore = useAuthStore()
const fileTableRef = ref<DataTableInstance | null>(null)
const storageTableRef = ref<DataTableInstance | null>(null)

const activeTab = ref<'files' | 'storages'>('files')

// ============================================================================
// Files State & Actions
// ============================================================================
const fileLoading = ref(false)
const fileRows = ref<FileInfoResp[]>([])
const filePageNum = ref(1)
const filePageSize = ref(20)
const fileTotalCount = ref<string | number>('0')
const downloadingId = ref<string | null>(null)

interface FileQuery {
  keyword: string
  storageId: string | null
  contentTypeFilter: string
}

function createFilters(): FileQuery {
  return { keyword: '', storageId: null, contentTypeFilter: '' }
}

const fileQuery = reactive<FileQuery>(createFilters())

const storagesLoading = ref(false)
const storageRows = ref<StorageInstanceResp[]>([])

const storageOptions = computed<SelectOption[]>(() =>
  storageRows.value.map(s => ({
    label: s.isDefault
      ? `${s.storageName} (${s.storageId}) [${t('dataPage.file.defaultTag')}]`
      : `${s.storageName} (${s.storageId})`,
    value: s.storageId,
  })),
)

const filteredFileRows = computed<FileInfoResp[]>(() => {
  const ct = fileQuery.contentTypeFilter.trim().toLowerCase()
  if (!ct)
    return fileRows.value
  return fileRows.value.filter(f => f.contentType.toLowerCase().includes(ct))
})

async function loadFiles(): Promise<void> {
  fileLoading.value = true
  try {
    const res = await api.systemFile.page({
      query: {
        pageNum: filePageNum.value,
        pageSize: filePageSize.value,
        keyword: fileQuery.keyword.trim() || undefined,
        storageId: fileQuery.storageId || undefined,
      },
    })
    fileRows.value = res.records
    fileTotalCount.value = res.totalCount
  }
  finally {
    fileLoading.value = false
  }
}

function handleFileSearch(next: FileQuery): void {
  Object.assign(fileQuery, next)
  filePageNum.value = 1
  void loadFiles()
}

function handleFileReset(): void {
  Object.assign(fileQuery, createFilters())
  filePageNum.value = 1
  void loadFiles()
}

function handleFilePageChange(payload: {
  pageNum: number
  pageSize: number
}): void {
  filePageNum.value = payload.pageNum
  filePageSize.value = payload.pageSize
  void loadFiles()
}

const canQueryStorage = computed(() =>
  authStore.hasPerm('system:file:storage:query'),
)
const canManageStorage = computed(() =>
  authStore.hasPerm('system:file:storage:manage'),
)

async function openUploadModal(): Promise<void> {
  await fileTableRef.value?.doOpen({
    title: t('file.uploadFile'),
    width: 520,
    component: () => import('./components/UploadFileModal.vue'),
    params: {
      canQueryStorage: canQueryStorage.value,
      storageOptions: storageOptions.value,
    },
    onClose: (result) => {
      if (!result)
        return
      showSuccessMessage(t('dataPage.file.uploadedSuccess', { name: result.filename }))
      filePageNum.value = 1
      void loadFiles()
    },
  })
}

async function openPreview(row: FileInfoResp): Promise<void> {
  const params = {
    fileId: row.id,
    filename: row.originalFilename,
    contentType: row.contentType,
    size: row.size,
  }
  await fileTableRef.value?.doOpen({
    title: t('file.previewTitle'),
    width: resolveFilePreviewWidth(params),
    component: () => import('@/components/file-preview-modal/index.vue'),
    params,
  })
}

async function handleDownloadFile(row: FileInfoResp): Promise<void> {
  if (downloadingId.value)
    return
  downloadingId.value = row.id
  try {
    const path = `/api/v1/system/files/${encodeURIComponent(row.id)}/download`
    const result = await rawApi.fetchBlob(path)
    const url = URL.createObjectURL(result.blob)
    try {
      const anchor = document.createElement('a')
      anchor.href = url
      anchor.download
        = result.filename || row.originalFilename || `file-${row.id}`
      document.body.appendChild(anchor)
      anchor.click()
      anchor.remove()
    }
    finally {
      setTimeout(() => URL.revokeObjectURL(url), 1000)
    }
  }
  finally {
    downloadingId.value = null
  }
}

async function handleCopySha256(sha256: string): Promise<void> {
  try {
    await navigator.clipboard.writeText(sha256)
    showSuccessMessage(t('dataPage.file.shaCopied'))
  }
  catch {
    showInfoMessage(sha256)
  }
}

async function handleDeleteFile(row: FileInfoResp): Promise<void> {
  await api.systemFile.delete({
    params: { id: row.id },
  })
  showSuccessMessage(t('dataPage.file.deletedSuccess', { name: row.originalFilename }))
  await loadFiles()
}

const fileColumns = computed<DataTableColumns<FileInfoResp>>(() => [
  {
    title: t('file.filename'),
    key: 'originalFilename',
    minWidth: 220,
    ellipsis: { tooltip: true },
    render: row =>
      h('div', { class: 'flex items-center gap-2 min-w-0' }, [
        h(DynamicIcon, {
          name: 'i-tabler-files',
          size: 16,
          class: 'text-blue-500 shrink-0',
        }),
        h('span', { class: 'font-medium truncate' }, row.originalFilename),
      ]),
  },
  {
    title: t('file.storageId'),
    key: 'storageId',
    width: 140,
    render: row =>
      h(
        NTag,
        { size: 'small', type: 'info', bordered: false },
        {
          default: () => row.storageId,
        },
      ),
  },
  {
    title: t('file.contentType'),
    key: 'contentType',
    width: 180,
    ellipsis: { tooltip: true },
    render: row => h('code', { class: 'text-xs' }, row.contentType),
  },
  {
    title: t('file.fileSize'),
    key: 'size',
    width: 110,
    render: row => formatFileSize(row.size),
  },
  {
    title: t('file.sha256'),
    key: 'sha256',
    width: 170,
    render: row =>
      h(NTooltip, null, {
        trigger: () =>
          h(
            NButton,
            {
              text: true,
              size: 'tiny',
              type: 'default',
              onClick: () => void handleCopySha256(row.sha256),
            },
            {
              default: () =>
                h(
                  'code',
                  { class: 'text-xs font-mono' },
                  row.sha256.length > 14
                    ? `${row.sha256.slice(0, 12)}...`
                    : row.sha256,
                ),
            },
          ),
        default: () => `${t('dataPage.file.clickToCopy')}: ${row.sha256}`,
      }),
  },
  {
    title: t('dataPage.file.uploadedBy'),
    key: 'createdBy',
    width: 120,
    render: row => row.createdBy || '-',
  },
  {
    title: t('dataPage.file.uploadedAt'),
    key: 'createdAt',
    width: 175,
    render: row => formatDateTime(row.createdAt),
  },
  {
    title: t('common.actions'),
    key: 'actions',
    width: 210,
    fixed: 'right',
    render: (row) => {
      const actions: VNodeChild[] = [
        h(
          NButton,
          {
            size: 'tiny',
            type: 'primary',
            secondary: true,
            onClick: () => openPreview(row),
          },
          {
            default: () => t('common.preview'),
          },
        ),
        h(
          NButton,
          {
            size: 'tiny',
            secondary: true,
            loading: downloadingId.value === row.id,
            onClick: () => void handleDownloadFile(row),
          },
          {
            default: () => t('common.download'),
          },
        ),
      ]
      if (authStore.hasPerm('system:file:delete')) {
        actions.push(
          h(
            NPopconfirm,
            {
              onPositiveClick: () => void handleDeleteFile(row),
            },
            {
              trigger: () =>
                h(
                  NButton,
                  { size: 'tiny', type: 'error', secondary: true },
                  {
                    default: () => t('common.delete'),
                  },
                ),
              default: () => t('dataPage.file.deleteFileConfirm', { name: row.originalFilename }),
            },
          ),
        )
      }
      return h(NSpace, { size: 6 }, {
        default: () => actions,
      })
    },
  },
])

// ============================================================================
// Storage Instances State & Actions
// ============================================================================

async function loadStorages(): Promise<void> {
  if (!canQueryStorage.value)
    return
  storagesLoading.value = true
  try {
    storageRows.value = await api.systemStorage.systemFileListStorages()
  }
  finally {
    storagesLoading.value = false
  }
}

async function openStorageModal(row?: StorageInstanceResp): Promise<void> {
  await storageTableRef.value?.doOpen({
    title: row
      ? `${t('file.editStorage')} (${row.storageId})`
      : t('file.createStorage'),
    width: 600,
    component: () => import('./components/StorageFormModal.vue'),
    params: { row },
    onClose: (result) => {
      if (!result)
        return
      showSuccessMessage(
        result.editing
          ? t('dataPage.file.storageUpdated', { id: result.storageId })
          : t('dataPage.file.storageCreated', { id: result.storageId }),
      )
      void loadStorages()
    },
  })
}

function openCreateStorageModal(): void {
  void openStorageModal()
}

function openEditStorageModal(row: StorageInstanceResp): void {
  void openStorageModal(row)
}

async function handleSetDefaultStorage(
  row: StorageInstanceResp,
): Promise<void> {
  await api.systemStorage.systemFileSetDefaultStorage({
    params: { storageId: row.storageId },
  })
  showSuccessMessage(t('dataPage.file.storageDefaultSwitched', { name: row.storageName }))
  await loadStorages()
}

async function handleDeleteStorage(row: StorageInstanceResp): Promise<void> {
  await api.systemStorage.systemFileDeleteStorage({
    params: { storageId: row.storageId },
  })
  showSuccessMessage(t('dataPage.file.storageDeleted', { id: row.storageId }))
  await loadStorages()
}

function providerToneClass(provider: string): string {
  switch (provider.toUpperCase()) {
    case 'S3':
      return 'text-warning'
    case 'LOCAL':
      return 'text-info'
    case 'MEMORY':
      return 'text-success'
    default:
      return 'text-text-3'
  }
}

const storageColumns = computed<DataTableColumns<StorageInstanceResp>>(() => [
  {
    title: t('file.storageId'),
    key: 'storageId',
    width: 160,
    render: row => h('code', { class: 'text-xs font-semibold' }, row.storageId),
  },
  {
    title: t('file.storageName'),
    key: 'storageName',
    minWidth: 180,
    render: row =>
      h('div', { class: 'flex items-center gap-2' }, [
        h('span', { class: 'font-medium' }, row.storageName),
        row.isDefault
          ? h('span', { class: 'font-medium text-success' }, `[${t('dataPage.file.defaultTag')}]`)
          : null,
      ]),
  },
  {
    title: t('file.provider'),
    key: 'provider',
    width: 110,
    render: row =>
      h('span', { class: `font-medium ${providerToneClass(row.provider)}` }, row.provider),
  },
  {
    title: t('common.status'),
    key: 'status',
    width: 100,
    render: row =>
      h(
        'span',
        {
          class: row.status === 1
            ? 'font-medium text-success'
            : 'font-medium text-text-3',
        },
        row.status === 1
          ? t('common.enabled')
          : t('common.disabled'),
      ),
  },
  {
    title: t('file.hasSecrets'),
    key: 'hasSecrets',
    width: 145,
    render: row =>
      h(
        'span',
        {
          class: row.hasSecrets ? 'font-medium text-info' : 'font-medium text-text-3',
        },
        row.hasSecrets
          ? t('file.secretsConfigured')
          : t('file.secretsEmpty'),
      ),
  },
  {
    title: t('dataPage.file.configSummary'),
    key: 'configJson',
    minWidth: 220,
    ellipsis: { tooltip: true },
    render: row => h('code', { class: 'text-xs' }, row.configJson),
  },
  {
    title: t('common.updatedAt'),
    key: 'updatedAt',
    width: 175,
    render: row => formatDateTime(row.updatedAt),
  },
  {
    title: t('common.actions'),
    key: 'actions',
    width: 240,
    fixed: 'right',
    render: (row) => {
      if (!canManageStorage.value)
        return '-'
      const buttons: VNodeChild[] = [
        h(
          NButton,
          {
            size: 'tiny',
            type: 'primary',
            secondary: true,
            onClick: () => openEditStorageModal(row),
          },
          {
            default: () => t('common.edit'),
          },
        ),
      ]
      if (!row.isDefault && row.status === 1) {
        buttons.push(
          h(
            NButton,
            {
              size: 'tiny',
              type: 'info',
              secondary: true,
              onClick: () => void handleSetDefaultStorage(row),
            },
            {
              default: () => t('file.setDefault'),
            },
          ),
        )
      }
      if (!row.isDefault) {
        buttons.push(
          h(
            NPopconfirm,
            {
              onPositiveClick: () => void handleDeleteStorage(row),
            },
            {
              trigger: () =>
                h(
                  NButton,
                  { size: 'tiny', type: 'error', secondary: true },
                  {
                    default: () => t('common.delete'),
                  },
                ),
              default: () => t('dataPage.file.deleteStorageConfirm', { id: row.storageId }),
            },
          ),
        )
      }
      return h(NSpace, { size: 6 }, {
        default: () => buttons,
      })
    },
  },
])

onMounted(() => {
  void Promise.all([
    loadFiles(),
    loadStorages(),
  ])
})
</script>

<template>
  <div class="flex flex-col gap-4">
    <NCard :bordered="false" class="shadow-sm" content-style="padding: 12px 16px;">
      <NTabs v-model:value="activeTab" type="line" animated>
        <NTabPane name="files" :tab="t('file.tabFiles')">
          <div class="flex flex-col gap-4 pt-2">
            <DataTable
              :title="t('dataPage.file.uploadedFilesTitle')"
              :columns="fileColumns"
              :data="filteredFileRows"
              :loading="fileLoading"
              :row-key="(row: FileInfoResp) => row.id"
              :page-num="filePageNum"
              :page-size="filePageSize"
              :total-count="fileTotalCount"
              :scroll-x="1300"
              :search-model="fileQuery"
              :create-search-model="createFilters"
              @search="handleFileSearch"
              @reset="handleFileReset"
              @page-change="handleFilePageChange"
              @refresh="loadFiles"
            >
              <template #search="{ searchModel }">
                <NFormItem :label="t('common.keyword')">
                  <NInput v-model:value="searchModel.keyword" :placeholder="t('dataPage.file.searchFilePlaceholder')" clearable />
                </NFormItem>
                <NFormItem v-if="canQueryStorage" :label="t('file.tabStorages')">
                  <NSelect v-model:value="searchModel.storageId" :options="storageOptions" :placeholder="t('dataPage.file.filterStoragePlaceholder')" clearable />
                </NFormItem>
                <NFormItem label="MIME">
                  <NInput v-model:value="searchModel.contentTypeFilter" :placeholder="t('dataPage.file.filterMimePlaceholder')" clearable />
                </NFormItem>
              </template>
              <template #toolbar>
                <NButton
                  v-perm="'system:file:upload'"
                  type="primary"
                  size="small"
                  @click="openUploadModal"
                >
                  <template #icon>
                    <DynamicIcon name="i-tabler-upload" :size="15" />
                  </template>
                  {{ t("file.uploadFile") }}
                </NButton>
              </template>
            </DataTable>
          </div>
        </NTabPane>

        <NTabPane
          v-if="canQueryStorage"
          name="storages"
          :tab="t('file.tabStorages')"
        >
          <div class="flex flex-col gap-4 pt-2">
            <NAlert type="info" :bordered="false">
              {{ t('dataPage.file.storageNotice') }}
            </NAlert>

            <DataTable
              :title="t('file.tabStorages')"
              :columns="storageColumns"
              :data="storageRows"
              :loading="storagesLoading"
              :row-key="(row: StorageInstanceResp) => row.storageId"
              :show-pagination="false"
              :scroll-x="1200"
              @refresh="loadStorages"
            >
              <template #toolbar>
                <NButton
                  v-perm="'system:file:storage:manage'"
                  type="primary"
                  size="small"
                  @click="openCreateStorageModal"
                >
                  <template #icon>
                    <DynamicIcon name="i-tabler-plus" :size="15" />
                  </template>
                  {{ t("file.createStorage") }}
                </NButton>
              </template>
            </DataTable>
          </div>
        </NTabPane>
      </NTabs>
    </NCard>
  </div>
</template>
