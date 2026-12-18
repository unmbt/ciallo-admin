<script setup lang="ts">
import type { DataTableColumns, UploadCustomRequestOptions } from 'naive-ui'
import type { RegionImportDiffRow, RegionImportErrorRow, RegionImportJobView } from '@ciallo-admin/api-client'
import { parseTotalCount } from '@web/common'
import { api, rawApi } from '@/api/client'
import { showSuccessMessage } from '@/api/ui-bridge'
import type { RegionImportDrawerParams } from './region-types'

const props = defineProps<{ params?: RegionImportDrawerParams }>()
const emit = defineEmits<{ close: [payload?: undefined] }>()

const { t } = useI18n()

const importDrawer = reactive<{
  uploading: boolean
  actionLoading: boolean
  downloadingTemplate: boolean
  job: RegionImportJobView | null
  activeTab: 'diff' | 'errors'
  diffLoading: boolean
  diffRows: RegionImportDiffRow[]
  diffPageNum: number
  diffPageSize: number
  diffTotal: string
  errorsLoading: boolean
  errorRows: RegionImportErrorRow[]
  errorsPageNum: number
  errorsPageSize: number
  errorsTotal: string
}>({
  uploading: false,
  actionLoading: false,
  downloadingTemplate: false,
  job: null,
  activeTab: 'diff',
  diffLoading: false,
  diffRows: [],
  diffPageNum: 1,
  diffPageSize: 10,
  diffTotal: '0',
  errorsLoading: false,
  errorRows: [],
  errorsPageNum: 1,
  errorsPageSize: 10,
  errorsTotal: '0',
})

const wizardStep = computed<number>(() => {
  if (!importDrawer.job)
    return 1
  if (importDrawer.job.state === 'SUCCESS')
    return 3
  return 2
})

const wizardStepStatus = computed<'process' | 'finish' | 'error'>(() => {
  if (!importDrawer.job)
    return 'process'
  if (importDrawer.job.state === 'FAILED')
    return 'error'
  if (importDrawer.job.state === 'SUCCESS')
    return 'finish'
  return 'process'
})

const jobStateClass = computed<string>(() => {
  const st = importDrawer.job?.state ?? ''
  if (st === 'SUCCESS')
    return 'text-success'
  if (st === 'PREVIEW_READY')
    return 'text-info'
  if (st === 'FAILED')
    return 'text-error'
  if (st === 'CANCELLED')
    return 'text-warning'
  return 'text-text-3'
})

const canConfirmJob = computed(() => {
  const j = importDrawer.job
  return Boolean(j && j.state === 'PREVIEW_READY' && parseTotalCount(j.errorCount) === 0)
})

function resetImportWizard(): void {
  importDrawer.job = null
  importDrawer.diffRows = []
  importDrawer.diffTotal = '0'
  importDrawer.diffPageNum = 1
  importDrawer.errorRows = []
  importDrawer.errorsTotal = '0'
  importDrawer.errorsPageNum = 1
  importDrawer.activeTab = 'diff'
}

async function handleDownloadTemplate(): Promise<void> {
  importDrawer.downloadingTemplate = true
  try {
    const res = await rawApi.fetchBlob('/api/v1/system/regions/imports/template.csv')
    const url = URL.createObjectURL(res.blob)
    const link = document.createElement('a')
    link.href = url
    link.download = res.filename || 'regions.csv'
    document.body.appendChild(link)
    link.click()
    link.remove()
    URL.revokeObjectURL(url)
  }
  catch {
    // error displayed by rawApi
  }
  finally {
    importDrawer.downloadingTemplate = false
  }
}

async function loadImportDiff(): Promise<void> {
  const job = importDrawer.job
  if (!job)
    return
  importDrawer.diffLoading = true
  try {
    const page = await api.systemRegionImport.diffPage({
      params: { id: job.id },
      query: {
        pageNum: importDrawer.diffPageNum,
        pageSize: importDrawer.diffPageSize,
      },
    })
    importDrawer.diffRows = page.records
    importDrawer.diffTotal = page.totalCount
  }
  catch {
    // handled by client
  }
  finally {
    importDrawer.diffLoading = false
  }
}

async function loadImportErrors(): Promise<void> {
  const job = importDrawer.job
  if (!job)
    return
  importDrawer.errorsLoading = true
  try {
    const page = await api.systemRegionImport.errorsPage({
      params: { id: job.id },
      query: {
        pageNum: importDrawer.errorsPageNum,
        pageSize: importDrawer.errorsPageSize,
      },
    })
    importDrawer.errorRows = page.records
    importDrawer.errorsTotal = page.totalCount
  }
  catch {
    // handled by client
  }
  finally {
    importDrawer.errorsLoading = false
  }
}

function handleDiffPageChange(payload: { pageNum: number, pageSize: number }): void {
  importDrawer.diffPageNum = payload.pageNum
  importDrawer.diffPageSize = payload.pageSize
  void loadImportDiff()
}

function handleErrorsPageChange(payload: { pageNum: number, pageSize: number }): void {
  importDrawer.errorsPageNum = payload.pageNum
  importDrawer.errorsPageSize = payload.pageSize
  void loadImportErrors()
}

async function syncImportDetails(job: RegionImportJobView): Promise<void> {
  importDrawer.job = job
  importDrawer.diffPageNum = 1
  importDrawer.errorsPageNum = 1
  importDrawer.activeTab = parseTotalCount(job.errorCount) > 0
    ? 'errors'
    : 'diff'
  await Promise.all([
    loadImportDiff(),
    loadImportErrors(),
  ])
}

async function handleUploadRequest(options: UploadCustomRequestOptions): Promise<void> {
  const rawFile = options.file.file
  if (!rawFile) {
    options.onError()
    return
  }
  importDrawer.uploading = true
  try {
    const form = new FormData()
    form.append('file', rawFile, rawFile.name)
    const job = await rawApi.uploadFile<RegionImportJobView>(
      '/api/v1/system/regions/imports',
      form,
    )
    options.onFinish()
    showSuccessMessage(t('dataPage.region.parsedJobMsg', { fmt: job.format, id: job.id }))
    await syncImportDetails(job)
  }
  catch {
    options.onError()
  }
  finally {
    importDrawer.uploading = false
  }
}

async function handleRefreshImportJob(): Promise<void> {
  if (!importDrawer.job)
    return
  importDrawer.actionLoading = true
  try {
    const fresh = await api.systemRegionImport.get({
      params: { id: importDrawer.job.id },
    })
    await syncImportDetails(fresh)
  }
  catch {
    // handled by client
  }
  finally {
    importDrawer.actionLoading = false
  }
}

async function handleRevalidateImport(): Promise<void> {
  if (!importDrawer.job)
    return
  importDrawer.actionLoading = true
  try {
    const fresh = await api.systemRegionImport.revalidate({
      params: { id: importDrawer.job.id },
    })
    showSuccessMessage(t('dataPage.region.revalidatedMsg', { v: fresh.previewVersion }))
    await syncImportDetails(fresh)
  }
  catch {
    // handled by client
  }
  finally {
    importDrawer.actionLoading = false
  }
}

async function handleRetryImport(): Promise<void> {
  if (!importDrawer.job)
    return
  importDrawer.actionLoading = true
  try {
    const fresh = await api.systemRegionImport.retry({
      params: { id: importDrawer.job.id },
    })
    showSuccessMessage(t('dataPage.region.retriedMsg', { id: fresh.id }))
    await syncImportDetails(fresh)
  }
  catch {
    // handled by client
  }
  finally {
    importDrawer.actionLoading = false
  }
}

async function handleConfirmImport(): Promise<void> {
  const job = importDrawer.job
  if (!job)
    return
  importDrawer.actionLoading = true
  try {
    const done = await api.systemRegionImport.confirm({
      params: { id: job.id },
      body: { previewVersion: job.previewVersion },
    })
    importDrawer.job = done
    showSuccessMessage(t('dataPage.region.publishedMsg'))
    props.params?.onPublished?.()
  }
  catch {
    // handled by client (e.g. 409 VERSION_CONFLICT suggests revalidate)
  }
  finally {
    importDrawer.actionLoading = false
  }
}

async function handleCancelImport(): Promise<void> {
  const job = importDrawer.job
  if (!job)
    return
  importDrawer.actionLoading = true
  try {
    const cancelled = await api.systemRegionImport.cancel({
      params: { id: job.id },
    })
    importDrawer.job = cancelled
    importDrawer.diffRows = []
    importDrawer.errorRows = []
    showSuccessMessage(t('dataPage.region.cancelledMsg'))
  }
  catch {
    // handled by client
  }
  finally {
    importDrawer.actionLoading = false
  }
}

const diffColumns = computed<DataTableColumns<RegionImportDiffRow>>(() => [
  {
    title: t('dataPage.region.diffAction'),
    key: 'action',
    width: 110,
    render: (row) => {
      const toneClass
        = row.action === 'CREATE'
          ? 'text-success'
          : row.action === 'UPDATE'
            ? 'text-info'
            : 'text-text-3'
      const actionLabel
        = row.action === 'CREATE' || row.action === 'UPDATE' || row.action === 'UNCHANGED'
          ? t(`dataPage.region.diffActionLabels.${row.action}`)
          : row.action
      return h(
        'span',
        { class: `font-medium ${toneClass}` },
        actionLabel,
      )
    },
  },
  {
    title: t('region.code'),
    key: 'code',
    width: 125,
    render: row => h('span', { class: 'font-mono text-sm' }, row.code),
  },
  {
    title: t('region.name'),
    key: 'name',
    minWidth: 160,
    render: row =>
      row.beforeName && row.beforeName !== row.name
        ? h('span', [
            h('span', { class: 'line-through opacity-50 mr-1.5' }, row.beforeName),
            h('span', { class: 'font-medium' }, row.name),
          ])
        : h('span', row.name),
  },
  {
    title: t('region.level'),
    key: 'level',
    width: 70,
    render: row => `L${row.level}`,
  },
  {
    title: t('dataPage.region.diffParentCode'),
    key: 'parentCode',
    width: 115,
    render: row => row.parentCode || '-',
  },
  {
    title: t('dataPage.region.diffChanges'),
    key: 'flags',
    width: 150,
    render: (row) => {
      const tags: Array<ReturnType<typeof h>> = []
      if (row.moved) {
        tags.push(
          h('span', { class: 'font-medium text-warning' }, t('dataPage.region.diffMoved')),
        )
      }
      if (row.statusChanged) {
        tags.push(
          h(
            'span',
            { class: 'font-medium text-info' },
            row.status === 1
              ? t('dataPage.region.diffEnable')
              : t('dataPage.region.diffDisable'),
          ),
        )
      }
      return tags.length > 0
        ? h(NSpace, { size: 4 }, {
            default: () => tags,
          })
        : '-'
    },
  },
])

const errorColumns = computed<DataTableColumns<RegionImportErrorRow>>(() => [
  {
    title: t('dataPage.region.errorRowNo'),
    key: 'rowNo',
    width: 90,
    render: row => h('span', { class: 'font-mono' }, `#${row.rowNo}`),
  },
  {
    title: t('dataPage.region.errorMessage'),
    key: 'message',
  },
])
</script>

<template>
  <div>
    <NSteps :current="wizardStep" :status="wizardStepStatus" size="small" class="mb-6">
      <NStep :title="t('dataPage.region.step1Title')" :description="t('dataPage.region.step1Desc')" />
      <NStep :title="t('dataPage.region.step2Title')" :description="t('dataPage.region.step2Desc')" />
      <NStep :title="t('dataPage.region.step3Title')" :description="t('dataPage.region.step3Desc')" />
    </NSteps>

    <!-- Step 1: Upload -->
    <div v-if="wizardStep === 1" class="flex flex-col gap-4">
      <NAlert type="info" :bordered="false">
        {{ t('dataPage.region.uploadAlert') }}
      </NAlert>

      <div class="flex items-center justify-between">
        <span class="text-sm font-medium">{{ t('dataPage.region.needTemplate') }}</span>
        <NButton
          size="small"
          secondary
          :loading="importDrawer.downloadingTemplate"
          @click="handleDownloadTemplate"
        >
          {{ t("region.downloadTemplate") }}
        </NButton>
      </div>

      <NUpload
        accept=".csv,.xlsx,text/csv,application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
        :max="1"
        :show-file-list="false"
        :disabled="importDrawer.uploading"
        :custom-request="handleUploadRequest"
      >
        <NUploadDragger>
          <div class="py-6 flex flex-col items-center gap-2">
            <DynamicIcon name="i-tabler-upload" :size="32" />
            <div class="text-base font-medium">
              {{ importDrawer.uploading ? t('dataPage.region.uploadingText') : t('dataPage.region.uploadPrompt') }}
            </div>
            <div class="text-sm opacity-60">
              {{ t('dataPage.region.uploadLimitHint') }}
            </div>
          </div>
        </NUploadDragger>
      </NUpload>
    </div>

    <!-- Step 2: Preview Diff & Errors -->
    <div v-else-if="wizardStep === 2 && importDrawer.job" class="flex flex-col gap-4">
      <NCard size="small" :bordered="true">
        <div class="flex flex-wrap items-center justify-between gap-2 mb-3">
          <div class="flex items-center gap-2">
            <span class="font-semibold">{{ t('dataPage.region.jobPrefix', { id: importDrawer.job.id }) }}</span>
            <span class="text-sm font-medium" :class="jobStateClass">{{ importDrawer.job.state }}</span>
            <span class="text-sm text-text-3">{{ importDrawer.job.format }}</span>
            <span class="text-sm text-text-3">{{ t('dataPage.region.previewVer', { v: importDrawer.job.previewVersion }) }}</span>
            <span v-if="importDrawer.job.baseRevision" class="text-sm text-text-3">
              {{ t('dataPage.region.baseRev', { r: importDrawer.job.baseRevision }) }}
            </span>
          </div>
          <NButton
            size="small"
            quaternary
            :loading="importDrawer.actionLoading"
            @click="handleRefreshImportJob"
          >
            {{ t('dataPage.region.refreshStatus') }}
          </NButton>
        </div>

        <div class="grid grid-cols-2 sm:grid-cols-5 gap-3">
          <NStatistic :label="t('dataPage.region.statProcessed')" :value="parseTotalCount(importDrawer.job.processed)" />
          <NStatistic :label="t('dataPage.region.statCreate')" :value="parseTotalCount(importDrawer.job.createdCount)" />
          <NStatistic :label="t('dataPage.region.statUpdate')" :value="parseTotalCount(importDrawer.job.updatedCount)" />
          <NStatistic :label="t('dataPage.region.statUnchanged')" :value="parseTotalCount(importDrawer.job.skippedCount)" />
          <NStatistic :label="t('dataPage.region.statErrors')" :value="parseTotalCount(importDrawer.job.errorCount)" />
        </div>

        <NAlert
          v-if="importDrawer.job.failureCode"
          type="error"
          :bordered="false"
          class="mt-3"
        >
          {{ t('dataPage.region.failureAlert', { code: importDrawer.job.failureCode }) }}
        </NAlert>
      </NCard>

      <NTabs v-model:value="importDrawer.activeTab" type="line">
        <NTabPane
          name="diff"
          :tab="`${t('region.diffPreview')} (${parseTotalCount(importDrawer.diffTotal)})`"
        >
          <DataTable
            :columns="diffColumns"
            :data="importDrawer.diffRows"
            :loading="importDrawer.diffLoading"
            :row-key="(r: RegionImportDiffRow) => r.nodeId"
            :page-num="importDrawer.diffPageNum"
            :page-size="importDrawer.diffPageSize"
            :total-count="importDrawer.diffTotal"
            @page-change="handleDiffPageChange"
            @refresh="loadImportDiff"
          />
        </NTabPane>

        <NTabPane
          name="errors"
          :tab="`${t('region.validationErrors')} (${parseTotalCount(importDrawer.errorsTotal)})`"
        >
          <DataTable
            :columns="errorColumns"
            :data="importDrawer.errorRows"
            :loading="importDrawer.errorsLoading"
            :row-key="(r: RegionImportErrorRow) => r.rowNo"
            :page-num="importDrawer.errorsPageNum"
            :page-size="importDrawer.errorsPageSize"
            :total-count="importDrawer.errorsTotal"
            @page-change="handleErrorsPageChange"
            @refresh="loadImportErrors"
          />
        </NTabPane>
      </NTabs>

      <div class="flex flex-wrap items-center justify-between gap-2 pt-2">
        <NSpace :size="8">
          <NButton size="small" @click="resetImportWizard">
            {{ t('dataPage.region.uploadAnother') }}
          </NButton>
          <NPopconfirm
            v-if="importDrawer.job.state !== 'CANCELLED'"
            @positive-click="handleCancelImport"
          >
            <template #trigger>
              <NButton
                size="small"
                secondary
                type="error"
                :loading="importDrawer.actionLoading"
              >
                {{ t("region.cancelImport") }}
              </NButton>
            </template>
            {{ t('dataPage.region.cancelJobConfirm') }}
          </NPopconfirm>
        </NSpace>

        <NSpace :size="8">
          <NButton
            v-if="importDrawer.job.state === 'FAILED'"
            size="small"
            secondary
            type="warning"
            :loading="importDrawer.actionLoading"
            @click="handleRetryImport"
          >
            {{ t("region.retry") }}
          </NButton>
          <NButton
            v-if="importDrawer.job.state !== 'CANCELLED'"
            size="small"
            secondary
            :loading="importDrawer.actionLoading"
            @click="handleRevalidateImport"
          >
            {{ t("region.revalidate") }}
          </NButton>
          <NButton
            type="primary"
            size="small"
            :disabled="!canConfirmJob"
            :loading="importDrawer.actionLoading"
            @click="handleConfirmImport"
          >
            {{ t("region.confirmPublish") }}
          </NButton>
        </NSpace>
      </div>
    </div>

    <!-- Step 3: Published -->
    <div v-else-if="wizardStep === 3 && importDrawer.job" class="py-6">
      <NResult
        status="success"
        :title="t('dataPage.region.publishedTitle')"
        :description="
          t('dataPage.region.publishedDesc', {
            c: importDrawer.job.createdCount,
            u: importDrawer.job.updatedCount,
            s: importDrawer.job.skippedCount,
          })
        "
      >
        <template #footer>
          <NSpace justify="center">
            <NButton size="small" @click="resetImportWizard">
              {{ t('dataPage.region.importAnother') }}
            </NButton>
            <NButton type="primary" size="small" @click="emit('close')">
              {{ t('dataPage.region.doneBtn') }}
            </NButton>
          </NSpace>
        </template>
      </NResult>
    </div>
  </div>
</template>
