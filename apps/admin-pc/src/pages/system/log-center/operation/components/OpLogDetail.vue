<script setup lang="ts">
import type { OpLogDetail, OpLogSummary } from '@ciallo-admin/api-client'
import { formatDateTime, formatDuration } from '@web/common'
import { api } from '@/api/client'

const props = defineProps<{ params?: { row: OpLogSummary } }>()

defineEmits<{ close: [payload?: undefined] }>()

const { t } = useI18n()

const detailLoading = ref(false)
const detailData = ref<OpLogDetail | null>(props.params
  ? { operation: props.params.row }
  : null)

const formattedRequestParams = computed<string>(() => {
  const raw = detailData.value?.requestParams
  if (!raw || !raw.trim())
    return ''
  try {
    const parsed: unknown = JSON.parse(raw)
    return JSON.stringify(parsed, null, 2)
  }
  catch {
    return raw
  }
})

function methodToneClass(meth?: string): string {
  switch ((meth || '').toUpperCase()) {
    case 'POST':
      return 'text-success'
    case 'PUT':
    case 'PATCH':
      return 'text-warning'
    case 'DELETE':
      return 'text-error'
    case 'GET':
      return 'text-info'
    default:
      return 'text-text-3'
  }
}

function isSuccess(status: string): boolean {
  return status.toUpperCase() === 'SUCCESS'
}

function formatStatusLabel(status: string): string {
  const up = status.toUpperCase()
  if (up === 'SUCCESS')
    return t('common.success')
  if (up === 'FAILURE' || up === 'FAILED')
    return t('common.failure')
  return status
}

onMounted(async () => {
  if (!props.params)
    return
  detailLoading.value = true
  try {
    detailData.value = await api.systemLog.opGet({
      params: { id: props.params.row.id },
    })
  }
  finally {
    detailLoading.value = false
  }
})
</script>

<template>
  <NSpin :show="detailLoading">
    <div v-if="detailData" class="flex flex-col gap-4">
      <NAlert
        v-if="
          !isSuccess(detailData.operation.status)
            || detailData.operation.errorCode
            || detailData.operation.errorSummary
        "
        type="error"
        :bordered="false"
        :title="detailData.operation.errorCode || t('opsPage.logCenter.operation.operationFailed')"
      >
        {{ detailData.operation.errorSummary || t('opsPage.logCenter.operation.errorFallback') }}
      </NAlert>

      <NDescriptions
        bordered
        :column="1"
        label-placement="left"
        :label-style="{ width: '150px' }"
      >
        <NDescriptionsItem :label="t('opsPage.logCenter.logId')">
          <code class="text-xs">{{ detailData.operation.id }}</code>
        </NDescriptionsItem>
        <NDescriptionsItem :label="t('opsPage.logCenter.operation.time')">
          {{ formatDateTime(detailData.operation.operateAt) }}
        </NDescriptionsItem>
        <NDescriptionsItem :label="t('opsPage.logCenter.operation.moduleAndOp')">
          <div class="flex items-center gap-2">
            <span class="font-medium text-info">{{ detailData.operation.moduleName }}</span>
            <span class="font-medium" :class="methodToneClass(detailData.operation.requestMethod)">
              {{ detailData.operation.requestMethod || detailData.operation.opType }}
            </span>
            <span
              class="font-medium"
              :class="isSuccess(detailData.operation.status) ? 'text-success' : 'text-error'"
            >
              {{ formatStatusLabel(detailData.operation.status) }}
            </span>
          </div>
        </NDescriptionsItem>
        <NDescriptionsItem :label="t('opsPage.logCenter.operation.title')">
          {{ detailData.operation.title }}
        </NDescriptionsItem>
        <NDescriptionsItem :label="t('log.path')">
          <code class="text-xs break-all">
            {{ detailData.operation.requestPath || "-" }}
          </code>
        </NDescriptionsItem>
        <NDescriptionsItem :label="t('log.operator')">
          {{
            detailData.operation.operatorNickname
              || detailData.operation.operatorName
              || detailData.operation.operatorId
              || "-"
          }}
        </NDescriptionsItem>
        <NDescriptionsItem :label="t('opsPage.logCenter.targetId')">
          <code class="text-xs">{{ detailData.operation.targetId || "-" }}</code>
        </NDescriptionsItem>
        <NDescriptionsItem :label="t('log.duration')">
          {{ formatDuration(detailData.operation.durationMs) }}
        </NDescriptionsItem>
        <NDescriptionsItem :label="t('log.clientIp')">
          <code>{{ detailData.operation.clientIp || "-" }}</code>
        </NDescriptionsItem>
        <NDescriptionsItem :label="t('opsPage.logCenter.operation.pageAndAction')">
          <span class="text-xs">
            {{ detailData.pagePath || "-" }}
            <template v-if="detailData.uiActionCode">
              ({{ detailData.uiActionCode }})
            </template>
          </span>
        </NDescriptionsItem>
        <NDescriptionsItem :label="t('log.traceId')">
          <code class="text-xs break-all">
            {{ detailData.operation.traceId || "-" }}
          </code>
        </NDescriptionsItem>
        <NDescriptionsItem :label="t('opsPage.logCenter.operationId')">
          <code class="text-xs break-all">
            {{ detailData.operationId || "-" }}
          </code>
        </NDescriptionsItem>
        <NDescriptionsItem :label="t('log.userAgent')">
          <span class="text-xs break-all">
            {{ detailData.userAgent || "-" }}
          </span>
        </NDescriptionsItem>
      </NDescriptions>

      <div class="flex flex-col gap-2">
        <div class="text-sm font-semibold">
          {{ t("log.requestParams") }}
        </div>
        <pre
          v-if="formattedRequestParams"
          class="m-0 p-3 rounded text-xs leading-relaxed overflow-auto max-h-360px bg-fill border border-line whitespace-pre-wrap break-words"
        >{{ formattedRequestParams }}</pre>
        <div v-else class="text-xs text-text-3">
          {{ t('opsPage.logCenter.operation.noRequestParams') }}
        </div>
      </div>
    </div>
  </NSpin>
</template>
