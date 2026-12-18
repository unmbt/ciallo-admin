<script setup lang="ts">
import type { SysJobLogItem } from '@ciallo-admin/api-client'
import { formatDateTime, formatDuration } from '@web/common'

defineProps<{ params?: { log: SysJobLogItem } }>()

const emit = defineEmits<{ close: [payload?: undefined] }>()

const { t } = useI18n()

function formatLogStatusLabel(status: string): string {
  const upper = status.toUpperCase()
  if (upper === 'SUCCESS')
    return t('common.success')
  if (upper === 'FAILED' || upper === 'FAILURE')
    return t('common.failure')
  if (upper === 'RUNNING')
    return t('opsPage.job.running')
  return upper
}

function statusToneClass(status: string): string {
  if (status === 'SUCCESS')
    return 'text-success'
  if (status === 'FAILED')
    return 'text-error'
  return 'text-info'
}
</script>

<template>
  <div v-if="params">
    <NDescriptions bordered :column="2" size="small" label-placement="left">
      <NDescriptionsItem :label="t('opsPage.job.logId')">
        <span class="font-mono text-xs">{{ params.log.id }}</span>
      </NDescriptionsItem>
      <NDescriptionsItem :label="t('job.jobCode')">
        <span class="font-mono text-xs">{{ params.log.jobCode }}</span>
      </NDescriptionsItem>
      <NDescriptionsItem :label="t('job.handlerKey')">
        <span class="font-mono text-xs">{{ params.log.handlerKey }}</span>
      </NDescriptionsItem>
      <NDescriptionsItem :label="t('common.status')">
        <span class="font-medium" :class="statusToneClass(params.log.status)">
          {{ formatLogStatusLabel(params.log.status) }}
        </span>
      </NDescriptionsItem>
      <NDescriptionsItem :label="t('job.triggerType')">
        {{ params.log.triggerType }}
      </NDescriptionsItem>
      <NDescriptionsItem :label="t('job.nodeId')">
        <span class="font-mono text-xs">{{ params.log.nodeId }}</span>
      </NDescriptionsItem>
      <NDescriptionsItem :label="t('job.startedAt')">
        {{ formatDateTime(params.log.startedAt) }}
      </NDescriptionsItem>
      <NDescriptionsItem :label="t('opsPage.job.finishedAt')">
        {{ formatDateTime(params.log.finishedAt) }}
      </NDescriptionsItem>
      <NDescriptionsItem :label="t('log.duration')">
        {{ formatDuration(params.log.durationMs) }}
      </NDescriptionsItem>
      <NDescriptionsItem :label="t('log.traceId')">
        <span class="font-mono text-xs">{{ params.log.traceId || "-" }}</span>
      </NDescriptionsItem>
      <NDescriptionsItem :label="t('opsPage.job.message')" :span="2">
        {{ params.log.message || "-" }}
      </NDescriptionsItem>
    </NDescriptions>

    <div v-if="params.log.errorDetail" class="mt-3">
      <div class="text-xs font-semibold text-error mb-1">
        {{ t("job.errorDetail") }}
      </div>
      <pre
        class="m-0 p-3 rounded bg-neutral-900 text-red-200 text-xs font-mono overflow-auto max-h-300px whitespace-pre-wrap break-all"
      >{{ params.log.errorDetail }}</pre>
    </div>

    <ModalFooter mode="close" @cancel="emit('close')" />
  </div>
</template>
