<script setup lang="ts">
import { computed, h, onMounted, reactive, ref } from 'vue'
import type { VNodeChild } from 'vue'
import { useI18n } from 'vue-i18n'
import {

  NAlert,
  NButton,
  NCard,
  NForm,
  NFormItem,
  NInput,
  NInputNumber,
  NModal,
  NPopconfirm,
  NSelect,
  NSpace,
  NSwitch,
  NTabPane,
  NTabs,
  NTag,
  NTooltip,
  NUpload,

} from 'naive-ui'
import type { DataTableColumns, FormInst, FormRules, SelectOption, UploadCustomRequestOptions } from 'naive-ui'
import type {
  FileInfoResp,
  StorageInstanceResp,
  UpsertStorageReq,
} from '@ciallo-admin/api-client'
import { formatDateTime, formatFileSize } from '@web/common'
import { api, rawApi } from '@/api/client'
import {
  showErrorMessage,
  showInfoMessage,
  showSuccessMessage,
} from '@/api/ui-bridge'
import { useAuthStore } from '@/stores/auth'
import DataTable from '@/components/DataTable.vue'
import DynamicIcon from '@/components/DynamicIcon.vue'
import FilePreviewModal from '@/components/FilePreviewModal.vue'
import QueryBar from '@/components/QueryBar.vue'

const { t, locale } = useI18n()
const authStore = useAuthStore()

const L = computed(() =>
  locale.value === 'zh-CN'
    ? {
        defaultTag: '默认',
        uploadedBy: '上传人',
        uploadedAt: '上传时间',
        clickToCopy: '点击复制',
        shaCopied: 'SHA-256 已复制到剪贴板',
        uploadedSuccess: (name: string) => `已上传「${name}」`,
        deletedSuccess: (name: string) => `已删除「${name}」`,
        deleteFileConfirm: (name: string) => `确认永久删除文件「${name}」吗？`,
        searchFilePlaceholder: '搜索文件名或 SHA-256',
        filterStoragePlaceholder: '按存储实例筛选',
        filterMimePlaceholder: '筛选 MIME（如 image/、pdf）',
        uploadDefaultPlaceholder: '上传到默认存储实例',
        uploadedFilesTitle: '已上传文件',
        storageNotice:
          '历史文件按记录的 storageId 定位。切换默认存储仅影响新上传文件，不影响已有文件的下载与预览。',
        storageIdRequired: '请输入存储实例 ID',
        storageNameRequired: '请输入存储实例名称',
        s3FieldsRequired: 'S3 存储必须填写 Endpoint、Bucket 和 Access Key ID',
        s3SecretRequired: '首次创建 S3 存储必须填写 Secret Access Key',
        storageUpdated: (id: string) => `已更新存储实例「${id}」`,
        storageCreated: (id: string) => `已创建存储实例「${id}」`,
        storageDefaultSwitched: (name: string) => `默认存储已切换为「${name}」`,
        storageDeleted: (id: string) => `已删除存储实例「${id}」`,
        deleteStorageConfirm: (id: string) =>
          `确认删除存储实例「${id}」吗？该操作需要二级安全验证。`,
        configSummary: '配置摘要',
        providerLocal: 'LOCAL（本地文件系统）',
        providerMemory: 'MEMORY（内存存储）',
        providerS3: 'S3（AWS / MinIO / OSS / R2）',
        storageIdPlaceholder: '例如 local-default、s3-archive',
        storageNamePlaceholder: '例如 MinIO 生产存储桶',
        rootDir: '根目录',
        endpointUrl: 'Endpoint 地址',
        region: '区域 Region',
        bucket: '存储桶 Bucket',
        accessKeyId: 'Access Key ID',
        secretAccessKey: 'Secret Access Key',
        secretKeepPlaceholder: '留空则保留已有加密密钥',
        secretEnterPlaceholder: '输入 S3 Secret Access Key（AEAD 加密存储）',
        pathStyle: 'Path-Style 路径风格',
        maxFileBytes: '单文件最大字节数',
        remarkPlaceholder: '可选备注说明',
        saveChanges: '保存修改',
        createInstance: '创建实例',
      }
    : {
        defaultTag: 'Default',
        uploadedBy: 'Uploaded By',
        uploadedAt: 'Uploaded At',
        clickToCopy: 'Click to copy',
        shaCopied: 'SHA-256 copied to clipboard',
        uploadedSuccess: (name: string) => `Uploaded "${name}"`,
        deletedSuccess: (name: string) => `Deleted "${name}"`,
        deleteFileConfirm: (name: string) =>
          `Delete file "${name}" permanently?`,
        searchFilePlaceholder: 'Search filename or SHA-256',
        filterStoragePlaceholder: 'Filter by storage',
        filterMimePlaceholder: 'Filter MIME (e.g. image/, pdf)',
        uploadDefaultPlaceholder: 'Upload to default storage',
        uploadedFilesTitle: 'Uploaded Files',
        storageNotice:
          'Historical files resolve by their stored storageId. Switching the default instance routes new uploads without breaking existing downloads or previews.',
        storageIdRequired: 'Storage ID is required',
        storageNameRequired: 'Storage name is required',
        s3FieldsRequired:
          'S3 storage requires endpoint, bucket, and accessKeyId',
        s3SecretRequired:
          'S3 storage requires secretAccessKey on initial creation',
        storageUpdated: (id: string) => `Updated storage "${id}"`,
        storageCreated: (id: string) => `Created storage "${id}"`,
        storageDefaultSwitched: (name: string) =>
          `Default storage switched to "${name}"`,
        storageDeleted: (id: string) => `Deleted storage "${id}"`,
        deleteStorageConfirm: (id: string) =>
          `Delete storage instance "${id}"? Requires SafeAuth verification.`,
        configSummary: 'Config Summary',
        providerLocal: 'LOCAL (Filesystem)',
        providerMemory: 'MEMORY (In-Memory)',
        providerS3: 'S3 (AWS / MinIO / OSS / R2)',
        storageIdPlaceholder: 'e.g. local-default, s3-archive',
        storageNamePlaceholder: 'e.g. MinIO Production Bucket',
        rootDir: 'Root Directory',
        endpointUrl: 'Endpoint URL',
        region: 'Region',
        bucket: 'Bucket',
        accessKeyId: 'Access Key ID',
        secretAccessKey: 'Secret Access Key',
        secretKeepPlaceholder: 'Leave blank to keep existing encrypted secret',
        secretEnterPlaceholder:
          'Enter S3 secret access key (encrypted via AEAD)',
        pathStyle: 'Path-Style URLs',
        maxFileBytes: 'Max File Bytes',
        remarkPlaceholder: 'Optional description',
        saveChanges: 'Save Changes',
        createInstance: 'Create Instance',
      },
)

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
const uploadTargetStorageId = ref<string | null>(null)

const fileQuery = reactive<{
  keyword: string
  storageId: string | null
  contentTypeFilter: string
}>({
  keyword: '',
  storageId: null,
  contentTypeFilter: '',
})

const previewState = reactive<{
  show: boolean
  fileId: string | null
  filename: string
  contentType: string
  size: string | null
}>({
  show: false,
  fileId: null,
  filename: '',
  contentType: '',
  size: null,
})

const storagesLoading = ref(false)
const storageRows = ref<StorageInstanceResp[]>([])

const storageOptions = computed<SelectOption[]>(() =>
  storageRows.value.map(s => ({
    label: s.isDefault
      ? `${s.storageName} (${s.storageId}) [${L.value.defaultTag}]`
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

function handleFileSearch(): void {
  filePageNum.value = 1
  void loadFiles()
}

function handleFileReset(): void {
  fileQuery.keyword = ''
  fileQuery.storageId = null
  fileQuery.contentTypeFilter = ''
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
    showSuccessMessage(L.value.uploadedSuccess(uploaded.originalFilename))
    options.onFinish()
    filePageNum.value = 1
    await loadFiles()
  }
  catch {
    options.onError()
  }
}

function openPreview(row: FileInfoResp): void {
  previewState.fileId = row.id
  previewState.filename = row.originalFilename
  previewState.contentType = row.contentType
  previewState.size = row.size
  previewState.show = true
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
    showSuccessMessage(L.value.shaCopied)
  }
  catch {
    showInfoMessage(sha256)
  }
}

async function handleDeleteFile(row: FileInfoResp): Promise<void> {
  await api.systemFile.delete({
    params: { id: row.id },
  })
  showSuccessMessage(L.value.deletedSuccess(row.originalFilename))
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
        default: () => `${L.value.clickToCopy}: ${row.sha256}`,
      }),
  },
  {
    title: L.value.uploadedBy,
    key: 'createdBy',
    width: 120,
    render: row => row.createdBy || '-',
  },
  {
    title: L.value.uploadedAt,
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
              default: () => L.value.deleteFileConfirm(row.originalFilename),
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
const canQueryStorage = computed(() =>
  authStore.hasPerm('system:file:storage:query'),
)
const canManageStorage = computed(() =>
  authStore.hasPerm('system:file:storage:manage'),
)

const storageModalShow = ref(false)
const storageEditing = ref(false)
const storageSubmitting = ref(false)
const storageFormRef = ref<FormInst | null>(null)

interface StorageFormModel {
  storageId: string
  storageName: string
  provider: 'LOCAL' | 'MEMORY' | 'S3'
  isDefault: boolean
  status: number
  rootDir: string
  maxBytes: number
  endpoint: string
  region: string
  bucket: string
  accessKeyId: string
  pathStyle: boolean
  secretAccessKey: string
  hasExistingSecret: boolean
  remark: string
}

const storageForm = reactive<StorageFormModel>({
  storageId: '',
  storageName: '',
  provider: 'LOCAL',
  isDefault: false,
  status: 1,
  rootDir: './data/uploads',
  maxBytes: 52428800,
  endpoint: '',
  region: 'us-east-1',
  bucket: '',
  accessKeyId: '',
  pathStyle: true,
  secretAccessKey: '',
  hasExistingSecret: false,
  remark: '',
})

const providerOptions = computed<SelectOption[]>(() => [
  { label: L.value.providerLocal, value: 'LOCAL' },
  { label: L.value.providerMemory, value: 'MEMORY' },
  { label: L.value.providerS3, value: 'S3' },
])

const storageFormRules = computed<FormRules>(() => ({
  storageId: [
    {
      required: true,
      message: L.value.storageIdRequired,
      trigger: ['blur', 'input'],
    },
  ],
  storageName: [
    {
      required: true,
      message: L.value.storageNameRequired,
      trigger: ['blur', 'input'],
    },
  ],
}))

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

function parseJsonObject(raw: string): Record<string, unknown> {
  try {
    const parsed: unknown = JSON.parse(raw)
    if (
      typeof parsed === 'object'
      && parsed !== null
      && !Array.isArray(parsed)
    ) {
      return parsed as Record<string, unknown>
    }
    return {}
  }
  catch {
    return {}
  }
}

function openCreateStorageModal(): void {
  storageEditing.value = false
  storageForm.storageId = ''
  storageForm.storageName = ''
  storageForm.provider = 'LOCAL'
  storageForm.isDefault = false
  storageForm.status = 1
  storageForm.rootDir = './data/uploads'
  storageForm.maxBytes = 52428800
  storageForm.endpoint = ''
  storageForm.region = 'us-east-1'
  storageForm.bucket = ''
  storageForm.accessKeyId = ''
  storageForm.pathStyle = true
  storageForm.secretAccessKey = ''
  storageForm.hasExistingSecret = false
  storageForm.remark = ''
  storageModalShow.value = true
}

function openEditStorageModal(row: StorageInstanceResp): void {
  storageEditing.value = true
  const cfg = parseJsonObject(row.configJson)
  const prov = row.provider.toUpperCase()
  storageForm.storageId = row.storageId
  storageForm.storageName = row.storageName
  storageForm.provider
    = prov === 'S3'
      ? 'S3'
      : prov === 'MEMORY'
        ? 'MEMORY'
        : 'LOCAL'
  storageForm.isDefault = row.isDefault
  storageForm.status = row.status
  storageForm.rootDir
    = typeof cfg.rootDir === 'string'
      ? cfg.rootDir
      : './data/uploads'
  storageForm.maxBytes
    = typeof cfg.maxBytes === 'number' && Number.isFinite(cfg.maxBytes)
      ? cfg.maxBytes
      : 52428800
  storageForm.endpoint = typeof cfg.endpoint === 'string'
    ? cfg.endpoint
    : ''
  storageForm.region
    = typeof cfg.region === 'string'
      ? cfg.region
      : 'us-east-1'
  storageForm.bucket = typeof cfg.bucket === 'string'
    ? cfg.bucket
    : ''
  storageForm.accessKeyId
    = typeof cfg.accessKeyId === 'string'
      ? cfg.accessKeyId
      : ''
  storageForm.pathStyle
    = typeof cfg.pathStyle === 'boolean'
      ? cfg.pathStyle
      : true
  storageForm.secretAccessKey = ''
  storageForm.hasExistingSecret = row.hasSecrets
  storageForm.remark = row.remark ?? ''
  storageModalShow.value = true
}

function buildConfigJson(): string {
  if (storageForm.provider === 'S3') {
    return JSON.stringify({
      endpoint: storageForm.endpoint.trim(),
      region: storageForm.region.trim() || 'us-east-1',
      bucket: storageForm.bucket.trim(),
      accessKeyId: storageForm.accessKeyId.trim(),
      pathStyle: storageForm.pathStyle,
      maxBytes: storageForm.maxBytes,
    })
  }
  if (storageForm.provider === 'MEMORY') {
    return JSON.stringify({ maxBytes: storageForm.maxBytes })
  }
  return JSON.stringify({
    rootDir: storageForm.rootDir.trim() || './data/uploads',
    maxBytes: storageForm.maxBytes,
  })
}

async function handleSubmitStorage(): Promise<void> {
  if (storageFormRef.value) {
    try {
      await storageFormRef.value.validate()
    }
    catch {
      return
    }
  }
  if (storageForm.provider === 'S3') {
    if (
      !storageForm.endpoint.trim()
      || !storageForm.bucket.trim()
      || !storageForm.accessKeyId.trim()
    ) {
      showErrorMessage(L.value.s3FieldsRequired)
      return
    }
    if (!storageForm.hasExistingSecret && !storageForm.secretAccessKey.trim()) {
      showErrorMessage(L.value.s3SecretRequired)
      return
    }
  }
  storageSubmitting.value = true
  try {
    const body: UpsertStorageReq = {
      storageId: storageForm.storageId.trim(),
      storageName: storageForm.storageName.trim(),
      provider: storageForm.provider,
      isDefault: storageForm.isDefault,
      status: storageForm.status,
      configJson: buildConfigJson(),
      secretAccessKey: storageForm.secretAccessKey.trim() || undefined,
      remark: storageForm.remark.trim() || undefined,
    }
    await api.systemStorage.systemFileUpsertStorage({ body })
    showSuccessMessage(
      storageEditing.value
        ? L.value.storageUpdated(body.storageId)
        : L.value.storageCreated(body.storageId),
    )
    storageModalShow.value = false
    await loadStorages()
  }
  finally {
    storageSubmitting.value = false
  }
}

async function handleSetDefaultStorage(
  row: StorageInstanceResp,
): Promise<void> {
  await api.systemStorage.systemFileSetDefaultStorage({
    params: { storageId: row.storageId },
  })
  showSuccessMessage(L.value.storageDefaultSwitched(row.storageName))
  await loadStorages()
}

async function handleDeleteStorage(row: StorageInstanceResp): Promise<void> {
  await api.systemStorage.systemFileDeleteStorage({
    params: { storageId: row.storageId },
  })
  showSuccessMessage(L.value.storageDeleted(row.storageId))
  await loadStorages()
}

function providerTagType(
  provider: string,
): 'info' | 'success' | 'warning' | 'default' {
  switch (provider.toUpperCase()) {
    case 'S3':
      return 'warning'
    case 'LOCAL':
      return 'info'
    case 'MEMORY':
      return 'success'
    default:
      return 'default'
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
          ? h(
              NTag,
              { size: 'small', type: 'success', bordered: false },
              {
                default: () => L.value.defaultTag,
              },
            )
          : null,
      ]),
  },
  {
    title: t('file.provider'),
    key: 'provider',
    width: 110,
    render: row =>
      h(
        NTag,
        {
          size: 'small',
          type: providerTagType(row.provider),
          bordered: false,
        },
        {
          default: () => row.provider,
        },
      ),
  },
  {
    title: t('common.status'),
    key: 'status',
    width: 100,
    render: row =>
      h(
        NTag,
        {
          size: 'small',
          type: row.status === 1
            ? 'success'
            : 'default',
          bordered: false,
        },
        {
          default: () =>
            row.status === 1
              ? t('common.enabled')
              : t('common.disabled'),
        },
      ),
  },
  {
    title: t('file.hasSecrets'),
    key: 'hasSecrets',
    width: 145,
    render: row =>
      h(
        NTag,
        {
          size: 'small',
          type: row.hasSecrets ? 'info' : 'default',
          bordered: false,
        },
        {
          default: () =>
            row.hasSecrets
              ? t('file.secretsConfigured')
              : t('file.secretsEmpty'),
        },
      ),
  },
  {
    title: L.value.configSummary,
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
              default: () => L.value.deleteStorageConfirm(row.storageId),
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
            <QueryBar
              :loading="fileLoading"
              @search="handleFileSearch"
              @reset="handleFileReset"
            >
              <NInput
                v-model:value="fileQuery.keyword"
                :placeholder="L.searchFilePlaceholder"
                clearable
                style="width: 240px"
              />
              <NSelect
                v-if="canQueryStorage"
                v-model:value="fileQuery.storageId"
                :options="storageOptions"
                :placeholder="L.filterStoragePlaceholder"
                clearable
                style="width: 230px"
              />
              <NInput
                v-model:value="fileQuery.contentTypeFilter"
                :placeholder="L.filterMimePlaceholder"
                clearable
                style="width: 210px"
              />
            </QueryBar>

            <DataTable
              :title="L.uploadedFilesTitle"
              :columns="fileColumns"
              :data="filteredFileRows"
              :loading="fileLoading"
              :row-key="(row: FileInfoResp) => row.id"
              :page-num="filePageNum"
              :page-size="filePageSize"
              :total-count="fileTotalCount"
              :scroll-x="1300"
              @page-change="handleFilePageChange"
              @refresh="loadFiles"
            >
              <template #toolbar>
                <div
                  v-perm="'system:file:upload'"
                  class="flex items-center gap-2 flex-wrap"
                >
                  <NSelect
                    v-if="canQueryStorage"
                    v-model:value="uploadTargetStorageId"
                    :options="storageOptions"
                    :placeholder="L.uploadDefaultPlaceholder"
                    clearable
                    size="small"
                    style="width: 220px"
                  />
                  <NUpload
                    :show-file-list="false"
                    :custom-request="handleCustomUpload"
                  >
                    <NButton type="primary" size="small">
                      <template #icon>
                        <DynamicIcon name="i-tabler-upload" :size="15" />
                      </template>
                      {{ t("file.uploadFile") }}
                    </NButton>
                  </NUpload>
                </div>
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
              {{ L.storageNotice }}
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

    <FilePreviewModal
      v-model:show="previewState.show"
      :file-id="previewState.fileId"
      :filename="previewState.filename"
      :content-type="previewState.contentType"
      :size="previewState.size"
    />

    <NModal
      v-model:show="storageModalShow"
      preset="card"
      :title="
        storageEditing
          ? `${t('file.editStorage')} (${storageForm.storageId})`
          : t('file.createStorage')
      "
      style="width: 600px; max-width: calc(100vw - 32px)"
    >
      <NForm
        ref="storageFormRef"
        :model="storageForm"
        :rules="storageFormRules"
        label-placement="left"
        label-width="140"
      >
        <NFormItem :label="t('file.storageId')" path="storageId">
          <NInput
            v-model:value="storageForm.storageId"
            :disabled="storageEditing"
            :placeholder="L.storageIdPlaceholder"
          />
        </NFormItem>
        <NFormItem :label="t('file.storageName')" path="storageName">
          <NInput
            v-model:value="storageForm.storageName"
            :placeholder="L.storageNamePlaceholder"
          />
        </NFormItem>
        <NFormItem :label="t('file.provider')" path="provider">
          <NSelect
            v-model:value="storageForm.provider"
            :options="providerOptions"
          />
        </NFormItem>

        <template v-if="storageForm.provider === 'LOCAL'">
          <NFormItem :label="L.rootDir">
            <NInput
              v-model:value="storageForm.rootDir"
              placeholder="./data/uploads"
            />
          </NFormItem>
        </template>

        <template v-if="storageForm.provider === 'S3'">
          <NFormItem :label="L.endpointUrl">
            <NInput
              v-model:value="storageForm.endpoint"
              placeholder="https://s3.amazonaws.com or http://127.0.0.1:9000"
            />
          </NFormItem>
          <NFormItem :label="L.region">
            <NInput v-model:value="storageForm.region" placeholder="us-east-1" />
          </NFormItem>
          <NFormItem :label="L.bucket">
            <NInput v-model:value="storageForm.bucket" placeholder="admin-files" />
          </NFormItem>
          <NFormItem :label="L.accessKeyId">
            <NInput
              v-model:value="storageForm.accessKeyId"
              placeholder="AKIA..."
            />
          </NFormItem>
          <NFormItem :label="L.secretAccessKey">
            <NInput
              v-model:value="storageForm.secretAccessKey"
              type="password"
              show-password-on="click"
              :placeholder="
                storageForm.hasExistingSecret
                  ? L.secretKeepPlaceholder
                  : L.secretEnterPlaceholder
              "
            />
          </NFormItem>
          <NFormItem :label="L.pathStyle">
            <NSwitch v-model:value="storageForm.pathStyle" />
          </NFormItem>
        </template>

        <NFormItem :label="L.maxFileBytes">
          <NInputNumber
            v-model:value="storageForm.maxBytes"
            :min="1024"
            :step="1048576"
            class="w-full"
          />
        </NFormItem>

        <NFormItem :label="t('file.isDefault')">
          <NSwitch v-model:value="storageForm.isDefault" />
        </NFormItem>

        <NFormItem :label="t('common.enabled')">
          <NSwitch
            :value="storageForm.status === 1"
            @update:value="(val: boolean) => (storageForm.status = val ? 1 : 0)"
          />
        </NFormItem>

        <NFormItem :label="t('common.remark')">
          <NInput
            v-model:value="storageForm.remark"
            type="textarea"
            :rows="2"
            :placeholder="L.remarkPlaceholder"
          />
        </NFormItem>
      </NForm>

      <template #footer>
        <div class="flex justify-end gap-2">
          <NButton @click="storageModalShow = false">
            {{ t("common.cancel") }}
          </NButton>
          <NButton
            type="primary"
            :loading="storageSubmitting"
            @click="handleSubmitStorage"
          >
            {{ storageEditing ? L.saveChanges : L.createInstance }}
          </NButton>
        </div>
      </template>
    </NModal>
  </div>
</template>
