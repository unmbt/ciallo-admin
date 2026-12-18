<script setup lang="ts">
import { isValidCodeIdentifier, isValidHttpUrl, useSubmit } from '@web/common'
import { api } from '@/api/client'
import { showWarningMessage } from '@/api/ui-bridge'
import type { CreateProxyServiceReq, ProxyServiceDetail, ProxyServiceOption, ProxyStructureOption, SecretMutationReq, SecretSlotUpdate, UpdateProxyServiceReq } from '@ciallo-admin/api-client'
import type { FormInst, FormRules, SelectOption } from 'naive-ui'

export interface ServiceModalParams {
  /** Service id; omitted for create mode */
  id?: string
}

export interface ServiceModalResult {
  mode: 'create' | 'edit'
  /** serviceName (edit) / serviceCode (create) used for the success message */
  label: string
}

const props = defineProps<{ params?: ServiceModalParams }>()
const emit = defineEmits<{ close: [payload?: ServiceModalResult] }>()

const { t } = useI18n()

const serviceTypeOptions: SelectOption[] = [
  { label: 'BUSINESS', value: 'BUSINESS' },
  { label: 'AUTH', value: 'AUTH' },
]

const transformModeOptions: SelectOption[] = [
  { label: 'PASSTHROUGH', value: 'PASSTHROUGH' },
  { label: 'STRUCTURE', value: 'STRUCTURE' },
  { label: 'CUSTOM', value: 'CUSTOM' },
]

const allServiceOptions = ref<ProxyServiceOption[]>([])
const structureOptions = ref<ProxyStructureOption[]>([])
const editingDetail = ref<ProxyServiceDetail | null>(null)

const authServiceSelectOptions = computed<SelectOption[]>(() =>
  allServiceOptions.value
    .filter(
      item =>
        item.serviceType === 'AUTH' && item.id !== editingDetail.value?.id,
    )
    .map(item => ({
      label: `${item.serviceName} (${item.serviceCode})`,
      value: item.id,
    })),
)

const structureSelectOptions = computed<SelectOption[]>(() =>
  structureOptions.value.map(item => ({
    label: `${item.title} (#${item.id})`,
    value: item.id,
  })),
)

function validateJsonObjectOrEmpty(raw: string): string | null {
  const trimmed = raw.trim()
  if (!trimmed)
    return null
  try {
    const parsed: unknown = JSON.parse(trimmed)
    if (typeof parsed !== 'object' || parsed === null || Array.isArray(parsed)) {
      return t('scPage.services.mustBeJsonObject')
    }
    return null
  }
  catch (err) {
    return err instanceof Error
      ? err.message
      : 'Invalid JSON syntax'
  }
}

async function loadReferenceOptions(): Promise<void> {
  const [servicesRes, structuresRes] = await Promise.all([
    api.safe.serviceCenter.serviceList({
      meta: { silent: true },
    }),
    api.safe.serviceCenter.structureList({
      meta: { silent: true },
    }),
  ])
  if (servicesRes.ok) {
    allServiceOptions.value = servicesRes.data
  }
  if (structuresRes.ok) {
    structureOptions.value = structuresRes.data
  }
}

interface ServiceFormModel {
  serviceCode: string
  serviceName: string
  serviceType: string
  baseUrl: string
  description: string
  authServiceId: string | null
  transformMode: string
  structureId: string | null
  transformerKey: string
  authConfigJson: string
  transportJson: string
  status: number
}

interface SecretRowDraft {
  uid: number
  name: string
  value: string
}

const modalLoading = ref(false)
const formRef = ref<FormInst | null>(null)
let secretRowSeq = 0

const formModel = reactive<ServiceFormModel>({
  serviceCode: '',
  serviceName: '',
  serviceType: 'BUSINESS',
  baseUrl: '',
  description: '',
  authServiceId: null,
  transformMode: 'PASSTHROUGH',
  structureId: null,
  transformerKey: '',
  authConfigJson: '',
  transportJson: '{"timeoutMs":10000}',
  status: 1,
})

const transportTimeoutMs = ref<number | null>(10000)
const existingSecretSlots = ref<string[]>([])
const removeSecretSlots = ref<string[]>([])
const setSecretRows = ref<SecretRowDraft[]>([])

const isEditMode = computed(() => editingDetail.value !== null)

const formRules = computed<FormRules>(() => ({
  serviceCode: [
    {
      required: true,
      message: t('scPage.services.serviceCodeRequired'),
      trigger: ['input', 'blur'],
    },
    {
      validator: (_rule, value: string) => {
        if (!value || isValidCodeIdentifier(value.trim()))
          return true
        return new Error(t('scPage.services.codePatternErr'))
      },
      trigger: ['input', 'blur'],
    },
  ],
  serviceName: [
    {
      required: true,
      message: t('scPage.services.serviceNameRequired'),
      trigger: ['input', 'blur'],
    },
  ],
  serviceType: [
    {
      required: true,
      message: t('scPage.services.serviceTypeRequired'),
      trigger: ['change', 'blur'],
    },
  ],
  baseUrl: [
    {
      required: true,
      message: t('scPage.services.baseUrlRequired'),
      trigger: ['input', 'blur'],
    },
    {
      validator: (_rule, value: string) => {
        if (!value || isValidHttpUrl(value.trim()))
          return true
        return new Error(t('scPage.services.baseUrlInvalid'))
      },
      trigger: ['input', 'blur'],
    },
  ],
  transportJson: [
    {
      validator: (_rule, value: string) => {
        const err = validateJsonObjectOrEmpty(value ?? '')
        return err
          ? new Error(`${t('scPage.services.transportJsonLabel')}: ${err}`)
          : true
      },
      trigger: ['input', 'blur'],
    },
  ],
  authConfigJson: [
    {
      validator: (_rule, value: string) => {
        const err = validateJsonObjectOrEmpty(value ?? '')
        return err
          ? new Error(`${t('scPage.services.authConfigJsonLabel')}: ${err}`)
          : true
      },
      trigger: ['input', 'blur'],
    },
  ],
}))

function syncTimeoutFromTransportJson(raw: string): void {
  try {
    const parsed: unknown = JSON.parse(raw)
    if (
      typeof parsed === 'object'
      && parsed !== null
      && !Array.isArray(parsed)
    ) {
      const obj = parsed as Record<string, unknown>
      const val = obj.timeoutMs
      if (typeof val === 'number' && Number.isFinite(val)) {
        transportTimeoutMs.value = Math.trunc(val)
        return
      }
    }
  }
  catch {
    // Keep existing input if user is mid-typing JSON
  }
  transportTimeoutMs.value = null
}

function handleTimeoutQuickChange(val: number | null): void {
  transportTimeoutMs.value = val
  let obj: Record<string, unknown> = {}
  try {
    const parsed: unknown = JSON.parse(formModel.transportJson.trim() || '{}')
    if (
      typeof parsed === 'object'
      && parsed !== null
      && !Array.isArray(parsed)
    ) {
      obj = { ...(parsed as Record<string, unknown>) }
    }
  }
  catch {
    obj = {}
  }
  if (val !== null && Number.isFinite(val)) {
    obj.timeoutMs = Math.trunc(val)
  }
  else {
    delete obj.timeoutMs
  }
  formModel.transportJson = JSON.stringify(obj, null, 2)
}

function formatJsonField(field: 'transportJson' | 'authConfigJson'): void {
  const raw = formModel[field].trim()
  if (!raw)
    return
  try {
    const parsed: unknown = JSON.parse(raw)
    formModel[field] = JSON.stringify(parsed, null, 2)
  }
  catch {
    showWarningMessage(t('scPage.services.invalidJsonWarn'))
  }
}

function addSecretRow(): void {
  setSecretRows.value.push({
    uid: ++secretRowSeq,
    name: '',
    value: '',
  })
}

function removeSecretDraftRow(uid: number): void {
  setSecretRows.value = setSecretRows.value.filter(row => row.uid !== uid)
}

function toggleRemoveExistingSecret(slotName: string): void {
  if (removeSecretSlots.value.includes(slotName)) {
    removeSecretSlots.value = removeSecretSlots.value.filter(
      name => name !== slotName,
    )
  }
  else {
    removeSecretSlots.value = [...removeSecretSlots.value, slotName]
  }
}

function buildSecretMutation(): SecretMutationReq | undefined {
  const setSlots: SecretSlotUpdate[] = []
  for (const draft of setSecretRows.value) {
    const name = draft.name.trim()
    if (!name && !draft.value)
      continue
    if (!name) {
      throw new Error(t('scPage.services.secretNameEmpty'))
    }
    if (!draft.value) {
      throw new Error(t('scPage.services.secretValueEmpty', { name }))
    }
    setSlots.push({ name, value: draft.value })
  }
  const removeSlots = [...removeSecretSlots.value]
  if (setSlots.length === 0 && removeSlots.length === 0) {
    return undefined
  }
  return { setSlots, removeSlots }
}

function resetForm(): void {
  formModel.serviceCode = ''
  formModel.serviceName = ''
  formModel.serviceType = 'BUSINESS'
  formModel.baseUrl = ''
  formModel.description = ''
  formModel.authServiceId = null
  formModel.transformMode = 'PASSTHROUGH'
  formModel.structureId = null
  formModel.transformerKey = ''
  formModel.authConfigJson = ''
  formModel.transportJson = JSON.stringify({ timeoutMs: 10000 }, null, 2)
  formModel.status = 1
  transportTimeoutMs.value = 10000
  existingSecretSlots.value = []
  removeSecretSlots.value = []
  setSecretRows.value = []
}

async function loadEditing(id: string): Promise<void> {
  resetForm()
  modalLoading.value = true
  try {
    const [detail] = await Promise.all([
      api.serviceCenter.serviceGet({
        params: { id },
      }),
      loadReferenceOptions(),
    ])
    editingDetail.value = detail
    formModel.serviceCode = detail.serviceCode
    formModel.serviceName = detail.serviceName
    formModel.serviceType = detail.serviceType
    formModel.baseUrl = detail.baseUrl
    formModel.description = detail.description ?? ''
    formModel.authServiceId = detail.authServiceId ?? null
    formModel.transformMode = detail.transformMode || 'PASSTHROUGH'
    formModel.structureId = detail.structureId ?? null
    formModel.transformerKey = detail.transformerKey ?? ''
    formModel.authConfigJson = detail.authConfigJson ?? ''
    formModel.transportJson = detail.transportJson || '{}'
    formModel.status = detail.status
    syncTimeoutFromTransportJson(formModel.transportJson)
    existingSecretSlots.value = [...detail.secretSlots]
    removeSecretSlots.value = []
    setSecretRows.value = []
  }
  catch {
    emit('close')
  }
  finally {
    modalLoading.value = false
  }
}

const saveServiceSubmit = useSubmit(
  async () => {
    let secrets: SecretMutationReq | undefined
    try {
      secrets = buildSecretMutation()
    }
    catch (err) {
      showWarningMessage(
        err instanceof Error
          ? err.message
          : t('scPage.services.invalidSecretEntries'),
      )
      return
    }

    const transportJson = formModel.transportJson.trim() || '{}'
    const authConfigJson = formModel.authConfigJson.trim() || undefined
    const description = formModel.description.trim() || undefined
    const transformerKey = formModel.transformerKey.trim() || undefined

    if (editingDetail.value) {
      const body: UpdateProxyServiceReq = {
        revision: editingDetail.value.revision,
        serviceName: formModel.serviceName.trim(),
        baseUrl: formModel.baseUrl.trim(),
        description,
        authServiceId: formModel.authServiceId ?? undefined,
        transformMode: formModel.transformMode,
        structureId: formModel.structureId ?? undefined,
        transformerKey,
        authConfigJson,
        transportJson,
        secrets,
      }
      await api.serviceCenter.serviceUpdate({
        params: { id: editingDetail.value.id },
        body,
      })
      emit('close', { mode: 'edit', label: body.serviceName })
    }
    else {
      const body: CreateProxyServiceReq = {
        serviceCode: formModel.serviceCode.trim(),
        serviceName: formModel.serviceName.trim(),
        serviceType: formModel.serviceType,
        baseUrl: formModel.baseUrl.trim(),
        description,
        authServiceId: formModel.authServiceId ?? undefined,
        transformMode: formModel.transformMode,
        structureId: formModel.structureId ?? undefined,
        transformerKey,
        authConfigJson,
        transportJson,
        status: formModel.status,
        secrets,
      }
      await api.serviceCenter.serviceCreate({ body })
      emit('close', { mode: 'create', label: body.serviceCode })
    }
  },
  {
    validate: async () => {
      if (!formRef.value)
        return
      await formRef.value.validate()
    },
  },
)

onMounted(() => {
  if (props.params?.id) {
    void loadEditing(props.params.id)
    return
  }
  void loadReferenceOptions()
})

defineExpose({
  canClose: () => !saveServiceSubmit.busy.value,
})
</script>

<template>
  <div>
    <NSpin :show="modalLoading">
      <NForm
        ref="formRef"
        :model="formModel"
        :rules="formRules"
        label-placement="top"
        size="small"
      >
        <NGrid :cols="2" :x-gap="14">
          <NGi>
            <NFormItem :label="t('serviceCenter.serviceCode')" path="serviceCode">
              <NInput
                v-model:value="formModel.serviceCode"
                :disabled="isEditMode"
                :placeholder="t('scPage.services.serviceCodePlaceholder')"
              />
            </NFormItem>
          </NGi>
          <NGi>
            <NFormItem :label="t('serviceCenter.serviceName')" path="serviceName">
              <NInput
                v-model:value="formModel.serviceName"
                :placeholder="t('scPage.services.serviceNamePlaceholder')"
              />
            </NFormItem>
          </NGi>
          <NGi>
            <NFormItem :label="t('serviceCenter.serviceType')" path="serviceType">
              <NSelect
                v-model:value="formModel.serviceType"
                :options="serviceTypeOptions"
                :disabled="isEditMode"
              />
            </NFormItem>
          </NGi>
          <NGi>
            <NFormItem :label="t('scPage.services.transformMode')" path="transformMode">
              <NSelect
                v-model:value="formModel.transformMode"
                :options="transformModeOptions"
              />
            </NFormItem>
          </NGi>
        </NGrid>

        <NFormItem :label="t('serviceCenter.baseUrl')" path="baseUrl">
          <NInput
            v-model:value="formModel.baseUrl"
            class="font-mono"
            placeholder="https://api.partner.example.com"
          />
        </NFormItem>

        <NGrid :cols="2" :x-gap="14">
          <NGi>
            <NFormItem :label="t('scPage.services.authServiceLabel')" path="authServiceId">
              <NSelect
                v-model:value="formModel.authServiceId"
                :options="authServiceSelectOptions"
                :placeholder="t('scPage.services.authServicePlaceholder')"
                clearable
                filterable
              />
            </NFormItem>
          </NGi>
          <NGi>
            <NFormItem :label="t('scPage.services.defaultStructureLabel')" path="structureId">
              <NSelect
                v-model:value="formModel.structureId"
                :options="structureSelectOptions"
                :placeholder="t('scPage.services.defaultStructurePlaceholder')"
                clearable
                filterable
              />
            </NFormItem>
          </NGi>
          <NGi>
            <NFormItem :label="t('scPage.services.transformerKeyLabel')" path="transformerKey">
              <NInput
                v-model:value="formModel.transformerKey"
                :placeholder="t('scPage.services.transformerKeyPlaceholder')"
              />
            </NFormItem>
          </NGi>
          <NGi>
            <NFormItem :label="t('scPage.services.transportTimeoutLabel')">
              <NInputNumber
                :value="transportTimeoutMs"
                :min="100"
                :max="300000"
                :step="500"
                clearable
                class="w-full"
                :placeholder="t('scPage.services.transportTimeoutPlaceholder')"
                @update:value="handleTimeoutQuickChange"
              />
            </NFormItem>
          </NGi>
        </NGrid>

        <NFormItem :label="t('scPage.services.transportJsonLabel')" path="transportJson">
          <div class="w-full flex flex-col gap-1">
            <div class="flex justify-end">
              <NButton
                text
                size="small"
                type="primary"
                @click="formatJsonField('transportJson')"
              >
                {{ t('scPage.services.formatJson') }}
              </NButton>
            </div>
            <NInput
              v-model:value="formModel.transportJson"
              type="textarea"
              :rows="3"
              class="font-mono text-xs"
              placeholder="{&quot;timeoutMs&quot;: 10000}"
              @update:value="syncTimeoutFromTransportJson"
            />
          </div>
        </NFormItem>

        <NFormItem
          v-if="
            formModel.serviceType === 'AUTH'
              || formModel.authConfigJson.trim().length > 0
          "
          :label="t('scPage.services.authConfigJsonLabel')"
          path="authConfigJson"
        >
          <div class="w-full flex flex-col gap-1">
            <div class="flex justify-end">
              <NButton
                text
                size="small"
                type="primary"
                @click="formatJsonField('authConfigJson')"
              >
                {{ t('scPage.services.formatJson') }}
              </NButton>
            </div>
            <NInput
              v-model:value="formModel.authConfigJson"
              type="textarea"
              :rows="3"
              class="font-mono text-xs"
              placeholder="{&quot;tokenEndpoint&quot;:&quot;/oauth/token&quot;,&quot;headerName&quot;:&quot;Authorization&quot;}"
            />
          </div>
        </NFormItem>

        <NFormItem :label="t('scPage.services.descriptionLabel')" path="description">
          <NInput
            v-model:value="formModel.description"
            type="textarea"
            :rows="2"
            :placeholder="t('scPage.services.descriptionPlaceholder')"
          />
        </NFormItem>

        <NFormItem v-if="!isEditMode" :label="t('scPage.services.initialStatus')" path="status">
          <NSwitch
            :value="formModel.status === 1"
            @update:value="(v: boolean) => (formModel.status = v ? 1 : 0)"
          >
            <template #checked>
              {{ t("common.enabled") }}
            </template>
            <template #unchecked>
              {{ t("common.disabled") }}
            </template>
          </NSwitch>
        </NFormItem>

        <NDivider title-placement="left" class="!my-2">
          {{ t("serviceCenter.secretSlots") }}
        </NDivider>

        <NAlert type="info" :show-icon="true" class="mb-3">
          {{ t('scPage.services.secretNotice') }}
        </NAlert>

        <div v-if="existingSecretSlots.length > 0" class="mb-3">
          <div class="text-xs text-text-3 mb-1">
            {{ t('scPage.services.configuredSlotsHint') }}
          </div>
          <NSpace :size="6" wrap>
            <span
              v-for="slot in existingSecretSlots"
              :key="slot"
              class="cursor-pointer border border-current rounded px-2 py-0.5 text-xs font-medium font-mono"
              :class="removeSecretSlots.includes(slot) ? 'text-error' : 'text-success'"
              @click="toggleRemoveExistingSecret(slot)"
            >
              {{
                removeSecretSlots.includes(slot)
                  ? `${slot}${t('scPage.services.willRemoveSuffix')}`
                  : slot
              }}
            </span>
          </NSpace>
        </div>

        <div class="flex flex-col gap-2">
          <div
            v-for="row in setSecretRows"
            :key="row.uid"
            class="flex items-center gap-2"
          >
            <NInput
              v-model:value="row.name"
              size="small"
              class="w-200px font-mono"
              :placeholder="t('scPage.services.slotNamePlaceholder')"
            />
            <NInput
              v-model:value="row.value"
              size="small"
              type="password"
              show-password-on="click"
              class="flex-1 font-mono"
              :placeholder="t('scPage.services.slotValuePlaceholder')"
            />
            <NButton
              size="small"
              quaternary
              type="error"
              @click="removeSecretDraftRow(row.uid)"
            >
              {{ t('scPage.services.removeBtn') }}
            </NButton>
          </div>
          <div>
            <NButton size="small" dashed type="primary" @click="addSecretRow">
              <template #icon>
                <DynamicIcon name="i-tabler-key" :size="14" />
              </template>
              {{ t("serviceCenter.addSecretSlot") }}
            </NButton>
          </div>
        </div>
      </NForm>
    </NSpin>

    <ModalFooter
      :confirm-text="isEditMode ? t('scPage.services.saveChanges') : t('serviceCenter.createService')"
      :cancel-text="t('common.cancel')"
      :loading="saveServiceSubmit.busy.value"
      :disabled="modalLoading"
      @cancel="emit('close')"
      @confirm="saveServiceSubmit.submit()"
    />
  </div>
</template>
