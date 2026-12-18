<script setup lang="ts">
import type { FormRules, SelectOption } from 'naive-ui'
import type { UpsertStorageReq } from '@ciallo-admin/api-client'
import { api } from '@/api/client'
import { showErrorMessage } from '@/api/ui-bridge'
import { useModalForm } from '@/hooks'
import type { StorageFormParams, StorageFormResult } from './types'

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

const props = defineProps<{ params?: StorageFormParams }>()
const emit = defineEmits<{ close: [payload?: StorageFormResult] }>()

const { t } = useI18n()

const editingRow = props.params?.row ?? null
const storageEditing = editingRow !== null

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

function createStorageForm(): StorageFormModel {
  const base: StorageFormModel = {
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
  }
  if (!editingRow)
    return base
  const cfg = parseJsonObject(editingRow.configJson)
  const prov = editingRow.provider.toUpperCase()
  base.storageId = editingRow.storageId
  base.storageName = editingRow.storageName
  base.provider
    = prov === 'S3'
      ? 'S3'
      : prov === 'MEMORY'
        ? 'MEMORY'
        : 'LOCAL'
  base.isDefault = editingRow.isDefault
  base.status = editingRow.status
  base.rootDir
    = typeof cfg.rootDir === 'string'
      ? cfg.rootDir
      : './data/uploads'
  base.maxBytes
    = typeof cfg.maxBytes === 'number' && Number.isFinite(cfg.maxBytes)
      ? cfg.maxBytes
      : 52428800
  base.endpoint = typeof cfg.endpoint === 'string'
    ? cfg.endpoint
    : ''
  base.region
    = typeof cfg.region === 'string'
      ? cfg.region
      : 'us-east-1'
  base.bucket = typeof cfg.bucket === 'string'
    ? cfg.bucket
    : ''
  base.accessKeyId
    = typeof cfg.accessKeyId === 'string'
      ? cfg.accessKeyId
      : ''
  base.pathStyle
    = typeof cfg.pathStyle === 'boolean'
      ? cfg.pathStyle
      : true
  base.hasExistingSecret = editingRow.hasSecrets
  base.remark = editingRow.remark ?? ''
  return base
}

const storageForm = reactive<StorageFormModel>(createStorageForm())

const providerOptions = computed<SelectOption[]>(() => [
  {
    label: t('dataPage.file.providerLocal'),
    value: 'LOCAL',
  },
  {
    label: t('dataPage.file.providerMemory'),
    value: 'MEMORY',
  },
  {
    label: t('dataPage.file.providerS3'),
    value: 'S3',
  },
])

const storageFormRules = computed<FormRules>(() => ({
  storageId: [
    {
      required: true,
      message: t('dataPage.file.storageIdRequired'),
      trigger: ['blur', 'input'],
    },
  ],
  storageName: [
    {
      required: true,
      message: t('dataPage.file.storageNameRequired'),
      trigger: ['blur', 'input'],
    },
  ],
}))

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

const { setFormRef, submit, footerProps, canClose } = useModalForm<unknown, StorageFormResult>({
  beforeSubmit: () => {
    if (storageForm.provider !== 'S3')
      return true
    if (
      !storageForm.endpoint.trim()
      || !storageForm.bucket.trim()
      || !storageForm.accessKeyId.trim()
    ) {
      showErrorMessage(t('dataPage.file.s3FieldsRequired'))
      return false
    }
    if (!storageForm.hasExistingSecret && !storageForm.secretAccessKey.trim()) {
      showErrorMessage(t('dataPage.file.s3SecretRequired'))
      return false
    }
    return true
  },
  onSubmit: async () => {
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
    return { storageId: body.storageId, editing: storageEditing }
  },
  onSuccess: result => emit('close', result),
})

defineExpose({ canClose })
</script>

<template>
  <div>
    <NForm
      :ref="setFormRef"
      :model="storageForm"
      :rules="storageFormRules"
      label-placement="left"
      label-width="140"
    >
      <NFormItem :label="t('file.storageId')" path="storageId">
        <NInput
          v-model:value="storageForm.storageId"
          :disabled="storageEditing"
          :placeholder="t('dataPage.file.storageIdPlaceholder')"
        />
      </NFormItem>
      <NFormItem :label="t('file.storageName')" path="storageName">
        <NInput
          v-model:value="storageForm.storageName"
          :placeholder="t('dataPage.file.storageNamePlaceholder')"
        />
      </NFormItem>
      <NFormItem :label="t('file.provider')" path="provider">
        <NSelect
          v-model:value="storageForm.provider"
          :options="providerOptions"
        />
      </NFormItem>

      <template v-if="storageForm.provider === 'LOCAL'">
        <NFormItem :label="t('dataPage.file.rootDir')">
          <NInput
            v-model:value="storageForm.rootDir"
            placeholder="./data/uploads"
          />
        </NFormItem>
      </template>

      <template v-if="storageForm.provider === 'S3'">
        <NFormItem :label="t('dataPage.file.endpointUrl')">
          <NInput
            v-model:value="storageForm.endpoint"
            placeholder="https://s3.amazonaws.com or http://127.0.0.1:9000"
          />
        </NFormItem>
        <NFormItem :label="t('dataPage.file.region')">
          <NInput v-model:value="storageForm.region" placeholder="us-east-1" />
        </NFormItem>
        <NFormItem :label="t('dataPage.file.bucket')">
          <NInput v-model:value="storageForm.bucket" placeholder="admin-files" />
        </NFormItem>
        <NFormItem :label="t('dataPage.file.accessKeyId')">
          <NInput
            v-model:value="storageForm.accessKeyId"
            placeholder="AKIA..."
          />
        </NFormItem>
        <NFormItem :label="t('dataPage.file.secretAccessKey')">
          <NInput
            v-model:value="storageForm.secretAccessKey"
            type="password"
            show-password-on="click"
            :placeholder="
              storageForm.hasExistingSecret
                ? t('dataPage.file.secretKeepPlaceholder')
                : t('dataPage.file.secretEnterPlaceholder')
            "
          />
        </NFormItem>
        <NFormItem :label="t('dataPage.file.pathStyle')">
          <NSwitch v-model:value="storageForm.pathStyle" />
        </NFormItem>
      </template>

      <NFormItem :label="t('dataPage.file.maxFileBytes')">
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
          :placeholder="t('dataPage.file.remarkPlaceholder')"
        />
      </NFormItem>
    </NForm>

    <ModalFooter
      v-bind="footerProps"
      :cancel-text="t('common.cancel')"
      :confirm-text="storageEditing ? t('dataPage.file.saveChanges') : t('dataPage.file.createInstance')"
      @cancel="emit('close')"
      @confirm="submit()"
    />
  </div>
</template>
