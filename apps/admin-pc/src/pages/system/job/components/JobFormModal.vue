<script setup lang="ts">
import { isValidCodeIdentifier, pad2 } from '@web/common'
import { api } from '@/api/client'
import { showWarningMessage } from '@/api/ui-bridge'
import { useSubmit } from '@/hooks'
import type { CreateJobReq, CronPreviewResp, SysJobItem, UpdateJobReq } from '@ciallo-admin/api-client'
import type { FormInst, FormRules } from 'naive-ui'

/** 任务表单入参 / Job form params */
export interface JobFormParams {
  /** 编辑目标；缺省为新建 / Job being edited; omitted for create */
  job?: SysJobItem
}

/** 任务表单保存结果 / Job form save result */
export interface JobFormResult {
  /** 保存模式 / Save mode */
  mode: 'create' | 'update'
  /** 任务名称（更新）或编码（新建）/ Job name (update) or code (create) */
  label: string
}

const props = defineProps<{ params?: JobFormParams }>()

const emit = defineEmits<{ close: [payload?: JobFormResult] }>()

const DEFAULT_TZ_OFFSET_MINS = 480

const { t } = useI18n()

interface JobFormModel {
  jobCode: string
  jobName: string
  jobGroup: string
  handlerKey: string
  cronExpr: string
  tzOffsetMins: number
  timeoutMs: number
  disallowConcurrent: boolean
  status: number
  payloadJson: string
  remark: string
}

const editingJob = props.params?.job ?? null
const isEditMode = editingJob !== null
const formRef = ref<FormInst | null>(null)

const formModel = reactive<JobFormModel>({
  jobCode: editingJob?.jobCode ?? '',
  jobName: editingJob?.jobName ?? '',
  jobGroup: editingJob
    ? editingJob.jobGroup || 'DEFAULT'
    : 'DEFAULT',
  handlerKey: editingJob?.handlerKey ?? '',
  cronExpr: editingJob?.cronExpr ?? '0 */5 * * * *',
  tzOffsetMins: editingJob?.tzOffsetMins ?? DEFAULT_TZ_OFFSET_MINS,
  timeoutMs: editingJob?.timeoutMs ?? 30000,
  disallowConcurrent: editingJob?.disallowConcurrent ?? true,
  status: editingJob?.status ?? 1,
  payloadJson: editingJob?.payloadJson ?? '',
  remark: editingJob?.remark ?? '',
})

const cronPreviewLoading = ref(false)
const cronPreviewResult = ref<CronPreviewResp | null>(null)
const cronPreviewTzOffset = ref<number>(DEFAULT_TZ_OFFSET_MINS)

function formatTzOffset(offsetMins: number): string {
  const sign = offsetMins >= 0
    ? '+'
    : '-'
  const abs = Math.abs(Math.trunc(offsetMins))
  const hours = Math.floor(abs / 60)
  const mins = abs % 60
  const label = `UTC${sign}${pad2(hours)}:${pad2(mins)}`
  return offsetMins === 480
    ? `${label} (Asia/Shanghai)`
    : label
}

function formatEpochWithOffset(
  msInput: string | number,
  offsetMins: number,
): string {
  const ms = typeof msInput === 'string'
    ? Number(msInput)
    : msInput
  if (!Number.isFinite(ms) || ms <= 0)
    return '-'
  const shifted = new Date(ms + offsetMins * 60_000)
  if (Number.isNaN(shifted.getTime()))
    return '-'
  const yyyy = shifted.getUTCFullYear()
  const mm = pad2(shifted.getUTCMonth() + 1)
  const dd = pad2(shifted.getUTCDate())
  const hh = pad2(shifted.getUTCHours())
  const mi = pad2(shifted.getUTCMinutes())
  const ss = pad2(shifted.getUTCSeconds())
  return `${yyyy}-${mm}-${dd} ${hh}:${mi}:${ss}`
}

function validateOptionalJson(raw: string): string | null {
  const trimmed = raw.trim()
  if (!trimmed)
    return null
  try {
    JSON.parse(trimmed)
    return null
  }
  catch (err) {
    return err instanceof Error
      ? err.message
      : 'Invalid JSON syntax'
  }
}

const formRules = computed<FormRules>(() => ({
  jobCode: [
    {
      required: true,
      message: t('opsPage.job.jobCodeRequired'),
      trigger: ['input', 'blur'],
    },
    {
      validator: (_rule, value: string) => {
        if (!value || isValidCodeIdentifier(value.trim()))
          return true
        return new Error(t('opsPage.job.jobCodePattern'))
      },
      trigger: ['input', 'blur'],
    },
  ],
  jobName: [
    {
      required: true,
      message: t('opsPage.job.jobNameRequired'),
      trigger: ['input', 'blur'],
    },
  ],
  handlerKey: [
    {
      required: true,
      message: t('opsPage.job.handlerKeyRequired'),
      trigger: ['input', 'blur'],
    },
  ],
  cronExpr: [
    {
      required: true,
      message: t('opsPage.job.cronExprRequired'),
      trigger: ['input', 'blur'],
    },
  ],
  payloadJson: [
    {
      validator: (_rule, value: string) => {
        const err = validateOptionalJson(value ?? '')
        return err
          ? new Error(`${t('opsPage.job.invalidJsonPrefix')}: ${err}`)
          : true
      },
      trigger: ['input', 'blur'],
    },
  ],
}))

function formatPayloadJson(): void {
  const trimmed = formModel.payloadJson.trim()
  if (!trimmed)
    return
  try {
    const parsed: unknown = JSON.parse(trimmed)
    formModel.payloadJson = JSON.stringify(parsed, null, 2)
  }
  catch {
    showWarningMessage(t('opsPage.job.payloadInvalidJson'))
  }
}

async function handlePreviewCron(): Promise<void> {
  const expr = formModel.cronExpr.trim()
  if (!expr) {
    showWarningMessage(t('opsPage.job.enterCronFirst'))
    return
  }
  cronPreviewLoading.value = true
  try {
    const tz = Number.isFinite(formModel.tzOffsetMins)
      ? formModel.tzOffsetMins
      : DEFAULT_TZ_OFFSET_MINS
    cronPreviewTzOffset.value = tz
    const res = await api.safe.systemJob.previewCron(
      {
        body: {
          cronExpr: expr,
          tzOffsetMins: tz,
          count: 5,
        },
      },
      {
        meta: { silent: true },
      },
    )
    if (res.ok) {
      cronPreviewResult.value = res.data
    }
    else {
      cronPreviewResult.value = {
        valid: false,
        errorMessage: res.problem.detail || res.problem.title,
        nextRunsMs: [],
      }
    }
  }
  finally {
    cronPreviewLoading.value = false
  }
}

const saveJobSubmit = useSubmit(
  async (): Promise<JobFormResult> => {
    const payload = formModel.payloadJson.trim() || undefined
    const remark = formModel.remark.trim() || undefined
    const jobGroup = formModel.jobGroup.trim() || 'DEFAULT'
    const tzOffsetMins = Number.isFinite(formModel.tzOffsetMins)
      ? Math.trunc(formModel.tzOffsetMins)
      : DEFAULT_TZ_OFFSET_MINS
    const timeoutMs = Number.isFinite(formModel.timeoutMs)
      ? Math.max(1000, Math.trunc(formModel.timeoutMs))
      : 30000

    if (editingJob) {
      const body: UpdateJobReq = {
        version: editingJob.version,
        jobName: formModel.jobName.trim(),
        jobGroup,
        handlerKey: formModel.handlerKey.trim(),
        cronExpr: formModel.cronExpr.trim(),
        tzOffsetMins,
        payloadJson: payload,
        disallowConcurrent: formModel.disallowConcurrent,
        timeoutMs,
        remark,
      }
      await api.systemJob.update({
        params: { id: editingJob.id },
        body,
      })
      return { mode: 'update', label: body.jobName }
    }
    const body: CreateJobReq = {
      jobCode: formModel.jobCode.trim(),
      jobName: formModel.jobName.trim(),
      jobGroup,
      handlerKey: formModel.handlerKey.trim(),
      cronExpr: formModel.cronExpr.trim(),
      tzOffsetMins,
      payloadJson: payload,
      disallowConcurrent: formModel.disallowConcurrent,
      timeoutMs,
      status: formModel.status,
      remark,
    }
    await api.systemJob.create({ body })
    return { mode: 'create', label: body.jobCode }
  },
  {
    validate: async () => {
      if (!formRef.value)
        return
      await formRef.value.validate()
    },
    onSuccess: result => emit('close', result),
  },
)

defineExpose({ canClose: saveJobSubmit.canClose })
</script>

<template>
  <div>
    <NForm
      ref="formRef"
      :model="formModel"
      :rules="formRules"
      label-placement="top"
      size="small"
    >
      <NGrid :cols="2" :x-gap="14">
        <NGi>
          <NFormItem :label="t('job.jobCode')" path="jobCode">
            <NInput
              v-model:value="formModel.jobCode"
              :disabled="isEditMode"
              :placeholder="t('opsPage.job.jobCodePlaceholder')"
            />
          </NFormItem>
        </NGi>
        <NGi>
          <NFormItem :label="t('job.jobName')" path="jobName">
            <NInput
              v-model:value="formModel.jobName"
              :placeholder="t('opsPage.job.jobNamePlaceholder')"
            />
          </NFormItem>
        </NGi>
        <NGi>
          <NFormItem :label="t('job.jobGroup')" path="jobGroup">
            <NInput v-model:value="formModel.jobGroup" placeholder="DEFAULT" />
          </NFormItem>
        </NGi>
        <NGi>
          <NFormItem :label="t('job.handlerKey')" path="handlerKey">
            <NInput
              v-model:value="formModel.handlerKey"
              :placeholder="t('opsPage.job.handlerKeyPlaceholder')"
            />
          </NFormItem>
        </NGi>
      </NGrid>

      <NFormItem :label="t('opsPage.job.cronLabel')" path="cronExpr">
        <div class="w-full flex flex-col gap-2">
          <div class="flex items-center gap-2">
            <NInput
              v-model:value="formModel.cronExpr"
              class="flex-1 font-mono"
              :placeholder="t('opsPage.job.cronPlaceholder')"
              @update:value="cronPreviewResult = null"
            />
            <NButton
              size="small"
              type="info"
              :loading="cronPreviewLoading"
              @click="handlePreviewCron"
            >
              <template #icon>
                <DynamicIcon name="i-tabler-clock-play" :size="15" />
              </template>
              {{ t("job.previewCron") }}
            </NButton>
          </div>
          <NAlert
            v-if="cronPreviewResult && !cronPreviewResult.valid"
            type="error"
            :show-icon="true"
            :title="t('opsPage.job.cronInvalidTitle')"
          >
            {{ cronPreviewResult.errorMessage || t('opsPage.job.cronInvalidFallback') }}
          </NAlert>
          <NAlert
            v-else-if="cronPreviewResult && cronPreviewResult.valid"
            type="success"
            :show-icon="true"
            :title="`${t('job.nextRunsTitle')} — ${formatTzOffset(cronPreviewTzOffset)}`"
          >
            <ol class="m-0 pl-4 space-y-1 font-mono text-xs">
              <li
                v-for="(ts, idx) in cronPreviewResult.nextRunsMs"
                :key="`${ts}-${idx}`"
              >
                {{ formatEpochWithOffset(ts, cronPreviewTzOffset) }}
              </li>
            </ol>
          </NAlert>
        </div>
      </NFormItem>

      <NGrid :cols="3" :x-gap="14">
        <NGi>
          <NFormItem :label="t('job.tzOffsetMins')" path="tzOffsetMins">
            <NInputNumber
              v-model:value="formModel.tzOffsetMins"
              :min="-720"
              :max="840"
              :step="60"
              class="w-full"
            />
          </NFormItem>
        </NGi>
        <NGi>
          <NFormItem :label="t('job.timeoutMs')" path="timeoutMs">
            <NInputNumber
              v-model:value="formModel.timeoutMs"
              :min="1000"
              :max="3600000"
              :step="1000"
              class="w-full"
            />
          </NFormItem>
        </NGi>
        <NGi>
          <NFormItem
            :label="t('job.disallowConcurrent')"
            path="disallowConcurrent"
          >
            <NSwitch v-model:value="formModel.disallowConcurrent">
              <template #checked>
                {{ t('opsPage.job.serial') }}
              </template>
              <template #unchecked>
                {{ t('opsPage.job.parallel') }}
              </template>
            </NSwitch>
          </NFormItem>
        </NGi>
      </NGrid>

      <NFormItem v-if="!isEditMode" :label="t('opsPage.job.initialStatus')" path="status">
        <NSwitch
          :value="formModel.status === 1"
          @update:value="(v: boolean) => (formModel.status = v ? 1 : 0)"
        >
          <template #checked>
            {{ t('opsPage.job.running') }}
          </template>
          <template #unchecked>
            {{ t('opsPage.job.paused') }}
          </template>
        </NSwitch>
      </NFormItem>

      <NFormItem :label="t('opsPage.job.payloadOptional')" path="payloadJson">
        <div class="w-full flex flex-col gap-1">
          <div class="flex justify-end">
            <NButton
              text
              size="small"
              type="primary"
              @click="formatPayloadJson"
            >
              {{ t('opsPage.job.formatJson') }}
            </NButton>
          </div>
          <NInput
            v-model:value="formModel.payloadJson"
            type="textarea"
            :rows="3"
            class="font-mono text-xs"
            placeholder="{&quot;batchSize&quot;: 100}"
          />
        </div>
      </NFormItem>

      <NFormItem :label="t('common.remark')" path="remark">
        <NInput
          v-model:value="formModel.remark"
          type="textarea"
          :rows="2"
          :placeholder="t('opsPage.job.remarkPlaceholder')"
        />
      </NFormItem>
    </NForm>

    <ModalFooter
      :loading="saveJobSubmit.busy.value"
      :confirm-text="isEditMode ? t('opsPage.job.saveChanges') : t('job.createJob')"
      :cancel-text="t('common.cancel')"
      @cancel="emit('close')"
      @confirm="saveJobSubmit.submit()"
    />
  </div>
</template>
