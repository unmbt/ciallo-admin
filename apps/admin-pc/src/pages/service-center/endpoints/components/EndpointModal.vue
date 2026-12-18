<script setup lang="ts">
import type { FormInst, FormRules, SelectOption } from 'naive-ui'
import type { CreateProxyEndpointReq, ProxyEndpointDetail, ProxyServiceOption, ProxyStructureOption, SecretMutationReq, SecretSlotUpdate, UpdateProxyEndpointReq } from '@ciallo-admin/api-client'
import { isValidCodeIdentifier, useSubmit } from '@web/common'
import { api } from '@/api/client'
import { showWarningMessage } from '@/api/ui-bridge'

export interface EndpointModalParams {
  /** Endpoint id; omitted for create mode */
  id?: string
  /** Preselected service when creating (from the list filter) */
  serviceId?: string | null
}

export interface EndpointModalResult {
  mode: 'create' | 'edit'
  /** interfaceName (edit) / interfaceCode (create) used for the success message */
  label: string
}

const props = defineProps<{ params?: EndpointModalParams }>()
const emit = defineEmits<{ close: [payload?: EndpointModalResult] }>()

const { t } = useI18n()

const httpMethodOptions: SelectOption[] = [
  { label: 'GET', value: 'GET' },
  { label: 'POST', value: 'POST' },
  { label: 'PUT', value: 'PUT' },
  { label: 'PATCH', value: 'PATCH' },
  { label: 'DELETE', value: 'DELETE' },
  { label: 'HEAD', value: 'HEAD' },
]

const requestBodyTypeOptions: SelectOption[] = [
  { label: 'NONE', value: 'NONE' },
  { label: 'JSON', value: 'JSON' },
  { label: 'FORM', value: 'FORM' },
  { label: 'RAW', value: 'RAW' },
  { label: 'MULTIPART', value: 'MULTIPART' },
]

const responseModeOptions: SelectOption[] = [
  { label: 'STANDARD', value: 'STANDARD' },
  { label: 'RAW', value: 'RAW' },
]

const serviceOptions = ref<ProxyServiceOption[]>([])
const structureOptions = ref<ProxyStructureOption[]>([])

const serviceSelectOptions = computed<SelectOption[]>(() =>
  serviceOptions.value.map(svc => ({
    label: `${svc.serviceName} (${svc.serviceCode})`,
    value: svc.id,
  })),
)

const structureSelectOptions = computed<SelectOption[]>(() =>
  structureOptions.value.map(item => ({
    label: `${item.title} (#${item.id})`,
    value: item.id,
  })),
)

function validateJsonString(
  raw: string,
  expectedKind?: 'object' | 'array',
): string | null {
  const trimmed = raw.trim()
  if (!trimmed)
    return null
  try {
    const parsed: unknown = JSON.parse(trimmed)
    if (expectedKind === 'object') {
      if (
        typeof parsed !== 'object'
        || parsed === null
        || Array.isArray(parsed)
      ) {
        return t('scPage.endpoints.mustBeJsonObject')
      }
    }
    else if (expectedKind === 'array') {
      if (!Array.isArray(parsed)) {
        return t('scPage.endpoints.mustBeJsonArray')
      }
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
    serviceOptions.value = servicesRes.data
  }
  if (structuresRes.ok) {
    structureOptions.value = structuresRes.data
  }
}

interface EndpointFormModel {
  serviceId: string | null
  interfaceCode: string
  interfaceName: string
  httpMethod: string
  routePath: string
  upstreamPath: string
  description: string
  requestBodyType: string
  responseMode: string
  targetServiceId: string | null
  structureId: string | null
  presetParamsJson: string
  presetHeadersJson: string
  allowedHeadersJson: string
  cachePolicyJson: string
  transportOverrideJson: string
  allowedApplicationsJson: string
  accessPoliciesJson: string
  contextBindingsJson: string
  invokePermission: string
  status: number
}

interface SecretRowDraft {
  uid: number
  name: string
  value: string
}

const modalLoading = ref(false)
const activeModalTab = ref<string>('basic')
const editingDetail = ref<ProxyEndpointDetail | null>(null)
const formRef = ref<FormInst | null>(null)
let secretRowSeq = 0

const formModel = reactive<EndpointFormModel>({
  serviceId: null,
  interfaceCode: '',
  interfaceName: '',
  httpMethod: 'GET',
  routePath: '/',
  upstreamPath: '/',
  description: '',
  requestBodyType: 'NONE',
  responseMode: 'STANDARD',
  targetServiceId: null,
  structureId: null,
  presetParamsJson: '{}',
  presetHeadersJson: '{}',
  allowedHeadersJson: '[]',
  cachePolicyJson: '{"enabled":false,"ttlMs":0}',
  transportOverrideJson: '{}',
  allowedApplicationsJson: '[]',
  accessPoliciesJson: '[]',
  contextBindingsJson: '{}',
  invokePermission: 'service-center:proxy:invoke',
  status: 1,
})

const cacheEnabled = ref(false)
const cacheTtlMs = ref<number>(0)
const existingSecretSlots = ref<string[]>([])
const removeSecretSlots = ref<string[]>([])
const setSecretRows = ref<SecretRowDraft[]>([])

const isEditMode = computed(() => editingDetail.value !== null)

const formRules = computed<FormRules>(() => ({
  serviceId: [
    {
      required: true,
      message: t('scPage.endpoints.serviceRequired'),
      trigger: ['change', 'blur'],
    },
  ],
  interfaceCode: [
    {
      required: true,
      message: t('scPage.endpoints.interfaceCodeRequired'),
      trigger: ['input', 'blur'],
    },
    {
      validator: (_rule, value: string) => {
        if (!value || isValidCodeIdentifier(value.trim()))
          return true
        return new Error(t('scPage.endpoints.codePatternErr'))
      },
      trigger: ['input', 'blur'],
    },
  ],
  interfaceName: [
    {
      required: true,
      message: t('scPage.endpoints.interfaceNameRequired'),
      trigger: ['input', 'blur'],
    },
  ],
  httpMethod: [
    {
      required: true,
      message: t('scPage.endpoints.httpMethodRequired'),
      trigger: ['change', 'blur'],
    },
  ],
  routePath: [
    {
      required: true,
      message: t('scPage.endpoints.routePathRequired'),
      trigger: ['input', 'blur'],
    },
  ],
  upstreamPath: [
    {
      required: true,
      message: t('scPage.endpoints.upstreamPathRequired'),
      trigger: ['input', 'blur'],
    },
  ],
  invokePermission: [
    {
      required: true,
      message: t('scPage.endpoints.invokePermRequired'),
      trigger: ['input', 'blur'],
    },
  ],
  presetParamsJson: [
    {
      validator: (_rule, value: string) => {
        const err = validateJsonString(value ?? '', 'object')
        return err
          ? new Error(`${t('scPage.endpoints.presetParamsJson')}: ${err}`)
          : true
      },
      trigger: ['input', 'blur'],
    },
  ],
  presetHeadersJson: [
    {
      validator: (_rule, value: string) => {
        const err = validateJsonString(value ?? '', 'object')
        return err
          ? new Error(`${t('scPage.endpoints.presetHeadersJson')}: ${err}`)
          : true
      },
      trigger: ['input', 'blur'],
    },
  ],
  allowedHeadersJson: [
    {
      validator: (_rule, value: string) => {
        const err = validateJsonString(value ?? '', 'array')
        return err
          ? new Error(`${t('scPage.endpoints.allowedHeadersJson')}: ${err}`)
          : true
      },
      trigger: ['input', 'blur'],
    },
  ],
  cachePolicyJson: [
    {
      validator: (_rule, value: string) => {
        const err = validateJsonString(value ?? '', 'object')
        return err
          ? new Error(`${t('scPage.endpoints.cachePolicyJson')}: ${err}`)
          : true
      },
      trigger: ['input', 'blur'],
    },
  ],
  transportOverrideJson: [
    {
      validator: (_rule, value: string) => {
        const err = validateJsonString(value ?? '', 'object')
        return err
          ? new Error(`${t('scPage.endpoints.transportOverrideJson')}: ${err}`)
          : true
      },
      trigger: ['input', 'blur'],
    },
  ],
  allowedApplicationsJson: [
    {
      validator: (_rule, value: string) => {
        const err = validateJsonString(value ?? '', 'array')
        return err
          ? new Error(err)
          : true
      },
      trigger: ['input', 'blur'],
    },
  ],
  accessPoliciesJson: [
    {
      validator: (_rule, value: string) => {
        const err = validateJsonString(value ?? '')
        return err
          ? new Error(err)
          : true
      },
      trigger: ['input', 'blur'],
    },
  ],
  contextBindingsJson: [
    {
      validator: (_rule, value: string) => {
        const err = validateJsonString(value ?? '', 'object')
        return err
          ? new Error(`${t('scPage.endpoints.contextBindingsJson')}: ${err}`)
          : true
      },
      trigger: ['input', 'blur'],
    },
  ],
}))

function syncCacheControlsFromJson(raw: string): void {
  try {
    const parsed: unknown = JSON.parse(raw)
    if (
      typeof parsed === 'object'
      && parsed !== null
      && !Array.isArray(parsed)
    ) {
      const obj = parsed as Record<string, unknown>
      cacheEnabled.value = Boolean(obj.enabled)
      const ttl = obj.ttlMs
      cacheTtlMs.value
        = typeof ttl === 'number' && Number.isFinite(ttl)
          ? Math.max(0, Math.trunc(ttl))
          : 0
    }
  }
  catch {
    // Ignore while user is mid-edit
  }
}

function syncCacheJsonFromControls(): void {
  let obj: Record<string, unknown> = {}
  try {
    const parsed: unknown = JSON.parse(formModel.cachePolicyJson.trim() || '{}')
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
  obj.enabled = cacheEnabled.value
  obj.ttlMs = Math.max(0, Math.trunc(cacheTtlMs.value || 0))
  formModel.cachePolicyJson = JSON.stringify(obj, null, 2)
}

type JsonFieldKey
  = | 'presetParamsJson'
    | 'presetHeadersJson'
    | 'allowedHeadersJson'
    | 'cachePolicyJson'
    | 'transportOverrideJson'
    | 'allowedApplicationsJson'
    | 'accessPoliciesJson'
    | 'contextBindingsJson'

function formatEndpointJsonField(field: JsonFieldKey): void {
  const raw = formModel[field].trim()
  if (!raw)
    return
  try {
    const parsed: unknown = JSON.parse(raw)
    formModel[field] = JSON.stringify(parsed, null, 2)
  }
  catch {
    showWarningMessage(t('scPage.endpoints.invalidJsonWarn'))
  }
}

function addSecretRow(): void {
  setSecretRows.value.push({ uid: ++secretRowSeq, name: '', value: '' })
}

function removeSecretDraftRow(uid: number): void {
  setSecretRows.value = setSecretRows.value.filter(row => row.uid !== uid)
}

function toggleRemoveExistingSecret(slotName: string): void {
  if (removeSecretSlots.value.includes(slotName)) {
    removeSecretSlots.value = removeSecretSlots.value.filter(
      n => n !== slotName,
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
      throw new Error(t('scPage.endpoints.secretNameEmpty'))
    }
    if (!draft.value) {
      throw new Error(t('scPage.endpoints.secretValueEmpty', { name }))
    }
    setSlots.push({ name, value: draft.value })
  }
  const removeSlots = [...removeSecretSlots.value]
  if (setSlots.length === 0 && removeSlots.length === 0)
    return undefined
  return { setSlots, removeSlots }
}

function resetForm(): void {
  formModel.serviceId = props.params?.serviceId ?? null
  formModel.interfaceCode = ''
  formModel.interfaceName = ''
  formModel.httpMethod = 'GET'
  formModel.routePath = '/'
  formModel.upstreamPath = '/'
  formModel.description = ''
  formModel.requestBodyType = 'NONE'
  formModel.responseMode = 'STANDARD'
  formModel.targetServiceId = null
  formModel.structureId = null
  formModel.presetParamsJson = '{}'
  formModel.presetHeadersJson = '{}'
  formModel.allowedHeadersJson = '[]'
  formModel.cachePolicyJson = JSON.stringify(
    { enabled: false, ttlMs: 0 },
    null,
    2,
  )
  formModel.transportOverrideJson = '{}'
  formModel.allowedApplicationsJson = '[]'
  formModel.accessPoliciesJson = '[]'
  formModel.contextBindingsJson = '{}'
  formModel.invokePermission = 'service-center:proxy:invoke'
  formModel.status = 1
  cacheEnabled.value = false
  cacheTtlMs.value = 0
  existingSecretSlots.value = []
  removeSecretSlots.value = []
  setSecretRows.value = []
  activeModalTab.value = 'basic'
}

async function loadEditing(id: string): Promise<void> {
  resetForm()
  modalLoading.value = true
  try {
    const [detail] = await Promise.all([
      api.serviceCenter.endpointGet({
        params: { id },
      }),
      loadReferenceOptions(),
    ])
    editingDetail.value = detail
    formModel.serviceId = detail.serviceId
    formModel.interfaceCode = detail.interfaceCode
    formModel.interfaceName = detail.interfaceName
    formModel.httpMethod = detail.httpMethod
    formModel.routePath = detail.routePath
    formModel.upstreamPath = detail.upstreamPath
    formModel.description = detail.description ?? ''
    formModel.requestBodyType = detail.requestBodyType || 'NONE'
    formModel.responseMode = detail.responseMode || 'STANDARD'
    formModel.targetServiceId = detail.targetServiceId ?? null
    formModel.structureId = detail.structureId ?? null
    formModel.presetParamsJson = detail.presetParamsJson || '{}'
    formModel.presetHeadersJson = detail.presetHeadersJson || '{}'
    formModel.allowedHeadersJson = detail.allowedHeadersJson || '[]'
    formModel.cachePolicyJson
      = detail.cachePolicyJson || '{"enabled":false,"ttlMs":0}'
    formModel.transportOverrideJson = detail.transportOverrideJson || '{}'
    formModel.allowedApplicationsJson = detail.allowedApplicationsJson || '[]'
    formModel.accessPoliciesJson = detail.accessPoliciesJson || '[]'
    formModel.contextBindingsJson = detail.contextBindingsJson || '{}'
    formModel.invokePermission = detail.invokePermission
    formModel.status = detail.status
    syncCacheControlsFromJson(formModel.cachePolicyJson)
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

const saveEndpointSubmit = useSubmit(
  async () => {
    let secrets: SecretMutationReq | undefined
    try {
      secrets = buildSecretMutation()
    }
    catch (err) {
      showWarningMessage(
        err instanceof Error
          ? err.message
          : t('scPage.endpoints.invalidSecretEntries'),
      )
      return
    }

    const commonFields = {
      interfaceName: formModel.interfaceName.trim(),
      httpMethod: formModel.httpMethod,
      routePath: formModel.routePath.trim(),
      upstreamPath: formModel.upstreamPath.trim(),
      description: formModel.description.trim() || undefined,
      requestBodyType: formModel.requestBodyType,
      responseMode: formModel.responseMode,
      targetServiceId: formModel.targetServiceId ?? undefined,
      structureId: formModel.structureId ?? undefined,
      presetParamsJson: formModel.presetParamsJson.trim() || '{}',
      presetHeadersJson: formModel.presetHeadersJson.trim() || '{}',
      allowedHeadersJson: formModel.allowedHeadersJson.trim() || '[]',
      cachePolicyJson: formModel.cachePolicyJson.trim() || '{}',
      transportOverrideJson: formModel.transportOverrideJson.trim() || '{}',
      allowedApplicationsJson: formModel.allowedApplicationsJson.trim() || '[]',
      accessPoliciesJson: formModel.accessPoliciesJson.trim() || '[]',
      contextBindingsJson: formModel.contextBindingsJson.trim() || '{}',
      invokePermission: formModel.invokePermission.trim(),
      secrets,
    }

    if (editingDetail.value) {
      const body: UpdateProxyEndpointReq = {
        revision: editingDetail.value.revision,
        ...commonFields,
      }
      await api.serviceCenter.endpointUpdate({
        params: { id: editingDetail.value.id },
        body,
      })
      emit('close', { mode: 'edit', label: body.interfaceName })
    }
    else {
      if (!formModel.serviceId) {
        showWarningMessage(t('scPage.endpoints.selectServiceWarn'))
        return
      }
      const body: CreateProxyEndpointReq = {
        serviceId: formModel.serviceId,
        interfaceCode: formModel.interfaceCode.trim(),
        status: formModel.status,
        ...commonFields,
      }
      await api.serviceCenter.endpointCreate({ body })
      emit('close', { mode: 'create', label: body.interfaceCode })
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
  canClose: () => !saveEndpointSubmit.busy.value,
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
        <NTabs v-model:value="activeModalTab" type="line" animated>
          <NTabPane name="basic" :tab="t('scPage.endpoints.tabBasic')">
            <NGrid :cols="2" :x-gap="14">
              <NGi>
                <NFormItem :label="t('scPage.endpoints.service')" path="serviceId">
                  <NSelect
                    v-model:value="formModel.serviceId"
                    :options="serviceSelectOptions"
                    :disabled="isEditMode"
                    :placeholder="t('scPage.endpoints.selectServicePlaceholder')"
                    filterable
                  />
                </NFormItem>
              </NGi>
              <NGi>
                <NFormItem
                  :label="t('serviceCenter.interfaceCode')"
                  path="interfaceCode"
                >
                  <NInput
                    v-model:value="formModel.interfaceCode"
                    :disabled="isEditMode"
                    :placeholder="t('scPage.endpoints.interfaceCodePlaceholder')"
                  />
                </NFormItem>
              </NGi>
              <NGi>
                <NFormItem :label="t('scPage.endpoints.interfaceName')" path="interfaceName">
                  <NInput
                    v-model:value="formModel.interfaceName"
                    :placeholder="t('scPage.endpoints.interfaceNamePlaceholder')"
                  />
                </NFormItem>
              </NGi>
              <NGi>
                <NFormItem :label="t('log.method')" path="httpMethod">
                  <NSelect
                    v-model:value="formModel.httpMethod"
                    :options="httpMethodOptions"
                  />
                </NFormItem>
              </NGi>
              <NGi>
                <NFormItem
                  :label="t('serviceCenter.routePath')"
                  path="routePath"
                >
                  <NInput
                    v-model:value="formModel.routePath"
                    class="font-mono"
                    placeholder="/orders/detail"
                  />
                </NFormItem>
              </NGi>
              <NGi>
                <NFormItem :label="t('scPage.endpoints.upstreamPath')" path="upstreamPath">
                  <NInput
                    v-model:value="formModel.upstreamPath"
                    class="font-mono"
                    placeholder="/v2/orders/detail"
                  />
                </NFormItem>
              </NGi>
              <NGi>
                <NFormItem :label="t('scPage.endpoints.requestBodyType')" path="requestBodyType">
                  <NSelect
                    v-model:value="formModel.requestBodyType"
                    :options="requestBodyTypeOptions"
                  />
                </NFormItem>
              </NGi>
              <NGi>
                <NFormItem
                  :label="t('serviceCenter.responseMode')"
                  path="responseMode"
                >
                  <NSelect
                    v-model:value="formModel.responseMode"
                    :options="responseModeOptions"
                  />
                </NFormItem>
              </NGi>
              <NGi>
                <NFormItem :label="t('scPage.endpoints.responseStructureOpt')" path="structureId">
                  <NSelect
                    v-model:value="formModel.structureId"
                    :options="structureSelectOptions"
                    :placeholder="t('scPage.endpoints.responseStructurePlaceholder')"
                    clearable
                    filterable
                  />
                </NFormItem>
              </NGi>
              <NGi>
                <NFormItem
                  :label="t('scPage.endpoints.invokePermission')"
                  path="invokePermission"
                >
                  <NInput
                    v-model:value="formModel.invokePermission"
                    class="font-mono"
                    placeholder="service-center:proxy:invoke"
                  />
                </NFormItem>
              </NGi>
            </NGrid>

            <NFormItem :label="t('scPage.endpoints.descriptionLabel')" path="description">
              <NInput
                v-model:value="formModel.description"
                type="textarea"
                :rows="2"
                :placeholder="t('scPage.endpoints.descriptionPlaceholder')"
              />
            </NFormItem>

            <NFormItem v-if="!isEditMode" :label="t('scPage.endpoints.initialStatus')" path="status">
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
          </NTabPane>

          <NTabPane name="cache" :tab="t('scPage.endpoints.tabCache')">
            <NGrid :cols="2" :x-gap="14">
              <NGi>
                <NFormItem :label="t('scPage.endpoints.cacheEnabledLabel')">
                  <NSwitch
                    v-model:value="cacheEnabled"
                    @update:value="syncCacheJsonFromControls"
                  >
                    <template #checked>
                      {{ t("common.enabled") }}
                    </template>
                    <template #unchecked>
                      {{ t('scPage.endpoints.cacheBypass') }}
                    </template>
                  </NSwitch>
                </NFormItem>
              </NGi>
              <NGi>
                <NFormItem :label="t('serviceCenter.cacheTtlMs')">
                  <NInputNumber
                    v-model:value="cacheTtlMs"
                    :min="0"
                    :max="86400000"
                    :step="1000"
                    class="w-full"
                    @update:value="syncCacheJsonFromControls"
                  />
                </NFormItem>
              </NGi>
            </NGrid>

            <NFormItem :label="t('scPage.endpoints.cachePolicyJson')" path="cachePolicyJson">
              <div class="w-full flex flex-col gap-1">
                <div class="flex justify-end">
                  <NButton
                    text
                    size="small"
                    type="primary"
                    @click="formatEndpointJsonField('cachePolicyJson')"
                  >
                    {{ t('scPage.endpoints.formatJson') }}
                  </NButton>
                </div>
                <NInput
                  v-model:value="formModel.cachePolicyJson"
                  type="textarea"
                  :rows="3"
                  class="font-mono text-xs"
                  @update:value="syncCacheControlsFromJson"
                />
              </div>
            </NFormItem>

            <NFormItem
              :label="t('scPage.endpoints.transportOverrideJson')"
              path="transportOverrideJson"
            >
              <div class="w-full flex flex-col gap-1">
                <div class="flex justify-end">
                  <NButton
                    text
                    size="small"
                    type="primary"
                    @click="formatEndpointJsonField('transportOverrideJson')"
                  >
                    {{ t('scPage.endpoints.formatJson') }}
                  </NButton>
                </div>
                <NInput
                  v-model:value="formModel.transportOverrideJson"
                  type="textarea"
                  :rows="3"
                  class="font-mono text-xs"
                  placeholder="{&quot;timeoutMs&quot;: 15000}"
                />
              </div>
            </NFormItem>
          </NTabPane>

          <NTabPane name="presets" :tab="t('scPage.endpoints.tabPresets')">
            <NGrid :cols="2" :x-gap="14">
              <NGi>
                <NFormItem
                  :label="t('scPage.endpoints.presetParamsJson')"
                  path="presetParamsJson"
                >
                  <div class="w-full flex flex-col gap-1">
                    <div class="flex justify-end">
                      <NButton
                        text
                        size="small"
                        type="primary"
                        @click="formatEndpointJsonField('presetParamsJson')"
                      >
                        {{ t('scPage.endpoints.formatJson') }}
                      </NButton>
                    </div>
                    <NInput
                      v-model:value="formModel.presetParamsJson"
                      type="textarea"
                      :rows="3"
                      class="font-mono text-xs"
                    />
                  </div>
                </NFormItem>
              </NGi>
              <NGi>
                <NFormItem
                  :label="t('scPage.endpoints.presetHeadersJson')"
                  path="presetHeadersJson"
                >
                  <div class="w-full flex flex-col gap-1">
                    <div class="flex justify-end">
                      <NButton
                        text
                        size="small"
                        type="primary"
                        @click="formatEndpointJsonField('presetHeadersJson')"
                      >
                        {{ t('scPage.endpoints.formatJson') }}
                      </NButton>
                    </div>
                    <NInput
                      v-model:value="formModel.presetHeadersJson"
                      type="textarea"
                      :rows="3"
                      class="font-mono text-xs"
                    />
                  </div>
                </NFormItem>
              </NGi>
              <NGi>
                <NFormItem
                  :label="t('scPage.endpoints.allowedHeadersJson')"
                  path="allowedHeadersJson"
                >
                  <div class="w-full flex flex-col gap-1">
                    <div class="flex justify-end">
                      <NButton
                        text
                        size="small"
                        type="primary"
                        @click="formatEndpointJsonField('allowedHeadersJson')"
                      >
                        {{ t('scPage.endpoints.formatJson') }}
                      </NButton>
                    </div>
                    <NInput
                      v-model:value="formModel.allowedHeadersJson"
                      type="textarea"
                      :rows="3"
                      class="font-mono text-xs"
                      placeholder="[&quot;X-Tenant-Id&quot;, &quot;Accept-Language&quot;]"
                    />
                  </div>
                </NFormItem>
              </NGi>
              <NGi>
                <NFormItem
                  :label="t('scPage.endpoints.contextBindingsJson')"
                  path="contextBindingsJson"
                >
                  <div class="w-full flex flex-col gap-1">
                    <div class="flex justify-end">
                      <NButton
                        text
                        size="small"
                        type="primary"
                        @click="formatEndpointJsonField('contextBindingsJson')"
                      >
                        {{ t('scPage.endpoints.formatJson') }}
                      </NButton>
                    </div>
                    <NInput
                      v-model:value="formModel.contextBindingsJson"
                      type="textarea"
                      :rows="3"
                      class="font-mono text-xs"
                    />
                  </div>
                </NFormItem>
              </NGi>
            </NGrid>
          </NTabPane>

          <NTabPane name="secrets" :tab="t('scPage.endpoints.tabSecrets')">
            <NAlert type="info" :show-icon="true" class="mb-3">
              {{ t('scPage.endpoints.secretNotice') }}
            </NAlert>

            <div v-if="existingSecretSlots.length > 0" class="mb-3">
              <div class="text-xs text-text-3 mb-1">
                {{ t('scPage.endpoints.configuredSlotsHint') }}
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
                      ? `${slot}${t('scPage.endpoints.willRemoveSuffix')}`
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
                  :placeholder="t('scPage.endpoints.slotNamePlaceholder')"
                />
                <NInput
                  v-model:value="row.value"
                  size="small"
                  type="password"
                  show-password-on="click"
                  class="flex-1 font-mono"
                  :placeholder="t('scPage.endpoints.slotValuePlaceholder')"
                />
                <NButton
                  size="small"
                  quaternary
                  type="error"
                  @click="removeSecretDraftRow(row.uid)"
                >
                  {{ t('scPage.endpoints.removeBtn') }}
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
          </NTabPane>
        </NTabs>
      </NForm>
    </NSpin>

    <ModalFooter
      :confirm-text="isEditMode ? t('scPage.endpoints.saveChanges') : t('serviceCenter.createEndpoint')"
      :cancel-text="t('common.cancel')"
      :loading="saveEndpointSubmit.busy.value"
      :disabled="modalLoading"
      @cancel="emit('close')"
      @confirm="saveEndpointSubmit.submit()"
    />
  </div>
</template>
