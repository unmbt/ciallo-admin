<script setup lang="ts">
import type { ActionLogDetail, ActionLogSummary } from '@ciallo-admin/api-client'
import { formatDateTime } from '@web/common'
import { api } from '@/api/client'

const props = defineProps<{ params?: { row: ActionLogSummary } }>()

defineEmits<{ close: [payload?: undefined] }>()

const { t } = useI18n()

const detailLoading = ref(false)
const detailData = ref<ActionLogDetail | null>(props.params
  ? { action: props.params.row }
  : null)

const formattedDetailJson = computed<string>(() => {
  const raw = detailData.value?.detailJson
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

function resultToneClass(result: string): string {
  const up = result.toUpperCase()
  if (up === 'SUCCESS' || up === 'OK')
    return 'text-success'
  if (up === 'FAILURE' || up === 'FAIL' || up === 'ERROR')
    return 'text-error'
  return 'text-warning'
}

function formatResultLabel(result: string): string {
  const up = result.toUpperCase()
  if (up === 'SUCCESS' || up === 'OK')
    return t('common.success')
  if (up === 'FAILURE' || up === 'FAIL' || up === 'ERROR')
    return t('common.failure')
  return result
}

onMounted(async () => {
  if (!props.params)
    return
  detailLoading.value = true
  try {
    detailData.value = await api.systemLog.actionGet({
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
        v-if="detailData.failureReason"
        type="warning"
        :bordered="false"
        :title="t('log.failureReason')"
      >
        {{ detailData.failureReason }}
      </NAlert>

      <NDescriptions
        bordered
        :column="1"
        label-placement="left"
        :label-style="{ width: '145px' }"
      >
        <NDescriptionsItem :label="t('opsPage.logCenter.logId')">
          <code class="text-xs">{{ detailData.action.id }}</code>
        </NDescriptionsItem>
        <NDescriptionsItem :label="t('opsPage.logCenter.action.eventId')">
          <code class="text-xs break-all">{{ detailData.action.eventId }}</code>
        </NDescriptionsItem>
        <NDescriptionsItem :label="t('opsPage.logCenter.action.occurredAt')">
          {{ formatDateTime(detailData.action.occurredAt) }}
        </NDescriptionsItem>
        <NDescriptionsItem :label="t('opsPage.logCenter.action.receivedAt')">
          {{ formatDateTime(detailData.action.receivedAt) }}
        </NDescriptionsItem>
        <NDescriptionsItem :label="t('log.operator')">
          {{
            detailData.action.operatorName
              ? `${detailData.action.operatorName} (${detailData.action.operatorId})`
              : detailData.action.operatorId
          }}
        </NDescriptionsItem>
        <NDescriptionsItem :label="t('opsPage.logCenter.action.eventAndAction')">
          <div class="flex items-center gap-2 flex-wrap">
            <span class="font-medium text-info">{{ detailData.action.eventType }}</span>
            <span class="font-medium">{{ detailData.action.actionName }}</span>
            <code class="text-xs opacity-75">
              {{ detailData.action.actionCode }}
            </code>
          </div>
        </NDescriptionsItem>
        <NDescriptionsItem :label="t('opsPage.logCenter.action.result')">
          <span
            class="font-medium"
            :class="resultToneClass(detailData.action.result)"
          >
            {{ formatResultLabel(detailData.action.result) }}
          </span>
        </NDescriptionsItem>
        <NDescriptionsItem :label="t('opsPage.logCenter.action.page')">
          <span class="text-xs">
            {{ detailData.pageName ? `${detailData.pageName} — ` : "" }}
            <code>{{ detailData.action.pagePath || "-" }}</code>
          </span>
        </NDescriptionsItem>
        <NDescriptionsItem :label="t('opsPage.logCenter.targetId')">
          <code class="text-xs">{{ detailData.action.targetId || "-" }}</code>
        </NDescriptionsItem>
        <NDescriptionsItem :label="t('opsPage.logCenter.action.clientAppAndIp')">
          <span class="text-xs">
            {{ detailData.action.clientApp || "-" }}
            <template v-if="detailData.clientIp">
              / <code>{{ detailData.clientIp }}</code>
            </template>
          </span>
        </NDescriptionsItem>
        <NDescriptionsItem :label="t('log.traceId')">
          <code class="text-xs break-all">
            {{ detailData.action.traceId || "-" }}
          </code>
        </NDescriptionsItem>
        <NDescriptionsItem :label="t('opsPage.logCenter.operationId')">
          <code class="text-xs break-all">
            {{ detailData.operationId || "-" }}
          </code>
        </NDescriptionsItem>
      </NDescriptions>

      <div class="flex flex-col gap-2">
        <div class="text-sm font-semibold">
          {{ t("log.detailJson") }}
        </div>
        <pre
          v-if="formattedDetailJson"
          class="m-0 p-3 rounded text-xs leading-relaxed overflow-auto max-h-360px bg-fill border border-line whitespace-pre-wrap break-words"
        >{{ formattedDetailJson }}</pre>
        <div v-else class="text-xs text-text-3">
          {{ t('opsPage.logCenter.action.noDetailPayload') }}
        </div>
      </div>
    </div>
  </NSpin>
</template>
