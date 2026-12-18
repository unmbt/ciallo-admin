<script setup lang="ts">
import { useSubmit } from '@web/common'
import { api } from '@/api/client'
import { showWarningMessage } from '@/api/ui-bridge'
import type { CreateProxyStructureReq, ProxyStructureDetail, UpdateProxyStructureReq } from '@ciallo-admin/api-client'
import type { FormInst, FormRules, SelectOption } from 'naive-ui'

export interface StructureModalParams {
  /** Structure id; omitted for create mode */
  id?: string
}

export interface StructureModalResult {
  mode: 'create' | 'edit'
  title: string
}

const props = defineProps<{ params?: StructureModalParams }>()
const emit = defineEmits<{ close: [payload?: StructureModalResult] }>()

const { t } = useI18n()

interface StructureFormModel {
  title: string
  description: string
  resultKind: string
  dataPointer: string
  totalPointer: string
  statusPointer: string
  messagePointer: string
  successValuesJson: string
  requestMappingJson: string
  status: number
}

const modalLoading = ref(false)
const editingDetail = ref<ProxyStructureDetail | null>(null)
const formRef = ref<FormInst | null>(null)

const formModel = reactive<StructureFormModel>({
  title: '',
  description: '',
  resultKind: 'SINGLE',
  dataPointer: '/data',
  totalPointer: '',
  statusPointer: '/code',
  messagePointer: '/message',
  successValuesJson: '[0, 200, "0", "OK"]',
  requestMappingJson: '{}',
  status: 1,
})

const isEditMode = computed(() => editingDetail.value !== null)

const resultKindOptions = computed<SelectOption[]>(() => [
  {
    label: t('scPage.structures.kindSingle'),
    value: 'SINGLE',
  },
  {
    label: t('scPage.structures.kindList'),
    value: 'LIST',
  },
  {
    label: t('scPage.structures.kindPage'),
    value: 'PAGE',
  },
])

function validateJsonPointer(raw: string): string | null {
  const trimmed = raw.trim()
  if (!trimmed)
    return null
  if (!trimmed.startsWith('/')) {
    return t('scPage.structures.pointerSlashErr')
  }
  return null
}

function validateJsonKind(
  raw: string,
  expectedKind: 'object' | 'array',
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
        return t('scPage.structures.mustBeJsonObject')
      }
    }
    else if (!Array.isArray(parsed)) {
      return t('scPage.structures.mustBeJsonArray')
    }
    return null
  }
  catch (err) {
    return err instanceof Error
      ? err.message
      : 'Invalid JSON syntax'
  }
}

const successValuesJsonError = computed(() =>
  validateJsonKind(formModel.successValuesJson, 'array'),
)
const requestMappingJsonError = computed(() =>
  validateJsonKind(formModel.requestMappingJson, 'object'),
)

function pointerRule(): FormRules[string] {
  return [
    {
      validator: (_rule, value: string) => {
        const err = validateJsonPointer(value ?? '')
        return err
          ? new Error(err)
          : true
      },
      trigger: ['input', 'blur'],
    },
  ]
}

const formRules = computed<FormRules>(() => ({
  title: [
    {
      required: true,
      message: t('scPage.structures.titleRequired'),
      trigger: ['input', 'blur'],
    },
  ],
  resultKind: [
    {
      required: true,
      message: t('scPage.structures.resultKindRequired'),
      trigger: ['change', 'blur'],
    },
  ],
  dataPointer: pointerRule(),
  totalPointer: pointerRule(),
  statusPointer: pointerRule(),
  messagePointer: pointerRule(),
  successValuesJson: [
    {
      validator: (_rule, value: string) => {
        const err = validateJsonKind(value ?? '', 'array')
        return err
          ? new Error(`${t('scPage.structures.successValuesPrefix')}: ${err}`)
          : true
      },
      trigger: ['input', 'blur'],
    },
  ],
  requestMappingJson: [
    {
      validator: (_rule, value: string) => {
        const err = validateJsonKind(value ?? '', 'object')
        return err
          ? new Error(`${t('scPage.structures.requestMappingPrefix')}: ${err}`)
          : true
      },
      trigger: ['input', 'blur'],
    },
  ],
}))

function formatJsonField(
  field: 'successValuesJson' | 'requestMappingJson',
): void {
  const raw = formModel[field].trim()
  if (!raw)
    return
  try {
    const parsed: unknown = JSON.parse(raw)
    formModel[field] = JSON.stringify(parsed, null, 2)
  }
  catch {
    showWarningMessage(t('scPage.structures.invalidJsonWarn'))
  }
}

async function loadDetail(id: string): Promise<void> {
  modalLoading.value = true
  try {
    const detail = await api.serviceCenter.structureGet({
      params: { id },
    })
    editingDetail.value = detail
    formModel.title = detail.title
    formModel.description = detail.description ?? ''
    formModel.resultKind = detail.resultKind || 'SINGLE'
    formModel.dataPointer = detail.dataPointer || ''
    formModel.totalPointer = detail.totalPointer ?? ''
    formModel.statusPointer = detail.statusPointer ?? ''
    formModel.messagePointer = detail.messagePointer ?? ''
    formModel.successValuesJson = detail.successValuesJson ?? ''
    formModel.requestMappingJson = detail.requestMappingJson || '{}'
    formModel.status = detail.status
  }
  catch {
    emit('close')
  }
  finally {
    modalLoading.value = false
  }
}

onMounted(() => {
  if (props.params?.id)
    void loadDetail(props.params.id)
})

const saveStructureSubmit = useSubmit(
  async () => {
    const common = {
      title: formModel.title.trim(),
      description: formModel.description.trim() || undefined,
      resultKind: formModel.resultKind,
      dataPointer: formModel.dataPointer.trim() || undefined,
      totalPointer: formModel.totalPointer.trim() || undefined,
      statusPointer: formModel.statusPointer.trim() || undefined,
      messagePointer: formModel.messagePointer.trim() || undefined,
      successValuesJson: formModel.successValuesJson.trim() || undefined,
      requestMappingJson: formModel.requestMappingJson.trim() || '{}',
    }

    if (editingDetail.value) {
      const body: UpdateProxyStructureReq = {
        revision: editingDetail.value.revision,
        ...common,
      }
      await api.serviceCenter.structureUpdate({
        params: { id: editingDetail.value.id },
        body,
      })
      emit('close', { mode: 'edit', title: body.title })
    }
    else {
      const body: CreateProxyStructureReq = {
        status: formModel.status,
        ...common,
      }
      await api.serviceCenter.structureCreate({ body })
      emit('close', { mode: 'create', title: body.title })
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

defineExpose({
  canClose: () => !saveStructureSubmit.busy.value,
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
            <NFormItem :label="t('serviceCenter.structureName')" path="title">
              <NInput
                v-model:value="formModel.title"
                :placeholder="t('scPage.structures.titlePlaceholder')"
              />
            </NFormItem>
          </NGi>
          <NGi>
            <NFormItem :label="t('scPage.structures.resultKind')" path="resultKind">
              <NSelect
                v-model:value="formModel.resultKind"
                :options="resultKindOptions"
              />
            </NFormItem>
          </NGi>
        </NGrid>

        <NFormItem :label="t('scPage.structures.description')" path="description">
          <NInput
            v-model:value="formModel.description"
            type="textarea"
            :rows="2"
            :placeholder="t('scPage.structures.descPlaceholder')"
          />
        </NFormItem>

        <NAlert type="info" :show-icon="true" class="mb-3">
          {{ t('scPage.structures.pointerNotice') }}
        </NAlert>

        <NGrid :cols="2" :x-gap="14">
          <NGi>
            <NFormItem
              :label="t('serviceCenter.dataPointer')"
              path="dataPointer"
            >
              <NInput
                v-model:value="formModel.dataPointer"
                class="font-mono"
                placeholder="/data"
              />
            </NFormItem>
          </NGi>
          <NGi>
            <NFormItem
              :label="t('serviceCenter.totalPointer')"
              path="totalPointer"
            >
              <NInput
                v-model:value="formModel.totalPointer"
                class="font-mono"
                placeholder="/total"
              />
            </NFormItem>
          </NGi>
          <NGi>
            <NFormItem
              :label="t('serviceCenter.statusPointer')"
              path="statusPointer"
            >
              <NInput
                v-model:value="formModel.statusPointer"
                class="font-mono"
                placeholder="/code"
              />
            </NFormItem>
          </NGi>
          <NGi>
            <NFormItem
              :label="t('serviceCenter.messagePointer')"
              path="messagePointer"
            >
              <NInput
                v-model:value="formModel.messagePointer"
                class="font-mono"
                placeholder="/message"
              />
            </NFormItem>
          </NGi>
        </NGrid>

        <NFormItem :label="t('scPage.structures.successValuesLabel')" path="successValuesJson">
          <div class="w-full flex flex-col gap-1">
            <div class="flex items-center justify-between">
              <span
                v-if="successValuesJsonError"
                class="text-xs text-error"
              >
                {{ successValuesJsonError }}
              </span>
              <span v-else class="text-xs text-success">
                {{ t('scPage.structures.validJsonArray') }}
              </span>
              <NButton
                text
                size="small"
                type="primary"
                @click="formatJsonField('successValuesJson')"
              >
                {{ t('scPage.structures.formatJson') }}
              </NButton>
            </div>
            <NInput
              v-model:value="formModel.successValuesJson"
              type="textarea"
              :rows="2"
              class="font-mono text-xs"
              placeholder="[0, 200, &quot;0&quot;, &quot;OK&quot;]"
            />
          </div>
        </NFormItem>

        <NFormItem :label="t('scPage.structures.requestMappingLabel')" path="requestMappingJson">
          <div class="w-full flex flex-col gap-1">
            <div class="flex items-center justify-between">
              <span
                v-if="requestMappingJsonError"
                class="text-xs text-error"
              >
                {{ requestMappingJsonError }}
              </span>
              <span v-else class="text-xs text-success">
                {{ t('scPage.structures.validJsonObject') }}
              </span>
              <NButton
                text
                size="small"
                type="primary"
                @click="formatJsonField('requestMappingJson')"
              >
                {{ t('scPage.structures.formatJson') }}
              </NButton>
            </div>
            <NInput
              v-model:value="formModel.requestMappingJson"
              type="textarea"
              :rows="3"
              class="font-mono text-xs"
              placeholder="{&quot;pageNum&quot;: &quot;page&quot;, &quot;pageSize&quot;: &quot;limit&quot;}"
            />
          </div>
        </NFormItem>

        <NFormItem v-if="!isEditMode" :label="t('scPage.structures.initialStatus')" path="status">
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
      </NForm>
    </NSpin>

    <ModalFooter
      :confirm-text="isEditMode ? t('scPage.structures.saveChanges') : t('serviceCenter.createStructure')"
      :cancel-text="t('common.cancel')"
      :loading="saveStructureSubmit.busy.value"
      :disabled="modalLoading"
      @cancel="emit('close')"
      @confirm="saveStructureSubmit.submit()"
    />
  </div>
</template>
