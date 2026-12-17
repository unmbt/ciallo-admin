<script setup lang="ts">
import { computed, h, onMounted, reactive, ref } from 'vue'
import type { VNodeChild } from 'vue'
import { useI18n } from 'vue-i18n'
import {

  NAlert,
  NButton,
  NDivider,
  NForm,
  NFormItem,
  NGi,
  NGrid,
  NInput,
  NInputNumber,
  NModal,
  NPopconfirm,
  NSelect,
  NSpace,
  NSpin,
  NSwitch,
  NTag,

} from 'naive-ui'
import type { DataTableColumns, FormInst, FormRules, SelectOption } from 'naive-ui'
import {

  readProblemDetails,

} from '@ciallo-admin/api-client'
import type { CreateProxyServiceReq, ProxyServiceDetail, ProxyServiceItem, ProxyServiceOption, ProxyStructureOption, SecretMutationReq, SecretSlotUpdate, UpdateProxyServiceReq } from '@ciallo-admin/api-client'
import {
  formatDateTime,
  formatProblemMessage,
  isValidCodeIdentifier,
  isValidHttpUrl,
  useLatestRequest,
  usePagination,
  useSubmit,
} from '@web/common'
import { api, rawApi } from '@/api/client'
import {
  showErrorMessage,
  showSuccessMessage,
  showWarningMessage,
} from '@/api/ui-bridge'
import DataTable from '@/components/DataTable.vue'
import DynamicIcon from '@/components/DynamicIcon.vue'
import QueryBar from '@/components/QueryBar.vue'
import { useAuthStore } from '@/stores/auth'

const { t, locale } = useI18n()
const authStore = useAuthStore()
const pagination = usePagination({ initialPageSize: 20 })

const L = computed(() =>
  locale.value === 'zh-CN'
    ? {
        searchPlaceholder: '搜索服务编码、名称或 Base URL',
        transformMode: '响应转换模式',
        rev: '版本',
        serviceCodeRequired: '请输入服务编码',
        codePatternErr: '仅支持字母、数字、下划线、连字符或冒号',
        serviceNameRequired: '请输入服务名称',
        serviceTypeRequired: '请选择服务类型',
        baseUrlRequired: '请输入上游 Base URL',
        baseUrlInvalid: '请输入合法的 http:// 或 https:// 地址',
        mustBeJsonObject: '必须是合法的 JSON 对象',
        transportJsonPrefix: '传输配置 JSON',
        authConfigJsonPrefix: '鉴权配置 JSON',
        invalidJsonWarn: '当前内容不是合法 JSON',
        secretNameEmpty: '密钥槽名称不能为空',
        secretValueEmpty: (name: string) => `密钥槽「${name}」的值不能为空`,
        invalidSecretEntries: '密钥槽配置无效',
        updatedService: (name: string) => `已更新服务「${name}」`,
        createdService: (code: string) => `已创建服务「${code}」`,
        enabledService: (code: string) => `已启用服务「${code}」`,
        disabledService: (code: string) => `已停用服务「${code}」`,
        deletedService: (code: string) => `已删除服务「${code}」`,
        deleteFailed: (status: number) => `删除失败（HTTP ${status}）`,
        deleteConfirm: (code: string, rev: string) =>
          `确认删除代理服务「${code}」（rev ${rev}）吗？`,
        serviceCodePlaceholder: '例如 erp_orders',
        serviceNamePlaceholder: '上游服务显示名称',
        authServiceLabel: '关联鉴权服务（可选）',
        authServicePlaceholder: '选择 AUTH 类型服务',
        defaultStructureLabel: '默认响应结构（可选）',
        defaultStructurePlaceholder: '选择响应结构模板',
        transformerKeyLabel: '自定义转换器标识（可选）',
        transformerKeyPlaceholder: '服务端已注册的转换器 Key',
        transportTimeoutLabel: '传输超时时间 (ms)',
        transportTimeoutPlaceholder: '自动同步到 transportJson.timeoutMs',
        transportJsonLabel: '传输配置 JSON',
        authConfigJsonLabel: '鉴权配置 JSON',
        formatJson: '格式化 JSON',
        descriptionLabel: '描述说明',
        descriptionPlaceholder: '服务归属与集成说明',
        initialStatus: '初始状态',
        secretNotice:
          '密钥值采用 AEAD 加密落库且接口永不回显。下方可新增或轮换密钥槽，点击已有槽位标签可标记删除。',
        configuredSlotsHint: '已配置密钥槽（点击切换待删除状态）：',
        willRemoveSuffix: '（将移除）',
        slotNamePlaceholder: '槽位名（如 apiKey）',
        slotValuePlaceholder: '密钥值（仅写不回显）',
        removeBtn: '移除',
        saveChanges: '保存修改',
      }
    : {
        searchPlaceholder: 'Search service code, name, or URL',
        transformMode: 'Transform Mode',
        rev: 'Rev',
        serviceCodeRequired: 'Service code is required',
        codePatternErr: 'Use letters, digits, underscores, hyphens, or colons',
        serviceNameRequired: 'Service name is required',
        serviceTypeRequired: 'Service type is required',
        baseUrlRequired: 'Base URL is required',
        baseUrlInvalid: 'Enter a valid http:// or https:// URL',
        mustBeJsonObject: 'Must be a JSON object',
        transportJsonPrefix: 'Transport JSON',
        authConfigJsonPrefix: 'Auth Config JSON',
        invalidJsonWarn: 'Field does not contain valid JSON',
        secretNameEmpty: 'Secret slot name cannot be empty',
        secretValueEmpty: (name: string) =>
          `Secret slot "${name}" requires a non-empty value`,
        invalidSecretEntries: 'Invalid secret slot entries',
        updatedService: (name: string) => `Updated service "${name}"`,
        createdService: (code: string) => `Created service "${code}"`,
        enabledService: (code: string) => `Enabled service "${code}"`,
        disabledService: (code: string) => `Disabled service "${code}"`,
        deletedService: (code: string) => `Deleted service "${code}"`,
        deleteFailed: (status: number) => `Delete failed (HTTP ${status})`,
        deleteConfirm: (code: string, rev: string) =>
          `Delete proxy service "${code}" (rev ${rev})?`,
        serviceCodePlaceholder: 'e.g. erp_orders',
        serviceNamePlaceholder: 'Upstream service display name',
        authServiceLabel: 'Auth Service (Optional)',
        authServicePlaceholder: 'Select AUTH service',
        defaultStructureLabel: 'Default Structure (Optional)',
        defaultStructurePlaceholder: 'Select response structure',
        transformerKeyLabel: 'Custom Transformer Key (Optional)',
        transformerKeyPlaceholder: 'Registered transformer key',
        transportTimeoutLabel: 'Transport Timeout (ms)',
        transportTimeoutPlaceholder: 'Syncs with transportJson.timeoutMs',
        transportJsonLabel: 'Transport JSON',
        authConfigJsonLabel: 'Auth Config JSON',
        formatJson: 'Format JSON',
        descriptionLabel: 'Description',
        descriptionPlaceholder: 'Service ownership and integration notes',
        initialStatus: 'Initial Status',
        secretNotice:
          'Secret values are encrypted at rest with AEAD and are never returned by the server. Add rows below to set or rotate a slot, or click an existing slot tag to mark it for removal.',
        configuredSlotsHint: 'Configured Slots (click to toggle removal):',
        willRemoveSuffix: ' (will remove)',
        slotNamePlaceholder: 'Slot name (e.g. apiKey)',
        slotValuePlaceholder: 'Secret value (write-only)',
        removeBtn: 'Remove',
        saveChanges: 'Save Changes',
      },
)

const canUpdate = computed(() =>
  authStore.hasPerm('service-center:service:update'),
)
const canChangeStatus = computed(() =>
  authStore.hasPerm('service-center:service:changeStatus'),
)
const canDelete = computed(() =>
  authStore.hasPerm('service-center:service:delete'),
)

const filters = reactive<{
  keyword: string
  serviceType: string | null
  status: number | null
}>({
  keyword: '',
  serviceType: null,
  status: null,
})

const serviceTypeOptions: SelectOption[] = [
  { label: 'BUSINESS', value: 'BUSINESS' },
  { label: 'AUTH', value: 'AUTH' },
]

const transformModeOptions: SelectOption[] = [
  { label: 'PASSTHROUGH', value: 'PASSTHROUGH' },
  { label: 'STRUCTURE', value: 'STRUCTURE' },
  { label: 'CUSTOM', value: 'CUSTOM' },
]

const statusFilterOptions = computed<SelectOption[]>(() => [
  {
    label: t('common.enabled'),
    value: 1,
  },
  {
    label: t('common.disabled'),
    value: 0,
  },
])

const rows = ref<ProxyServiceItem[]>([])
const allServiceOptions = ref<ProxyServiceOption[]>([])
const structureOptions = ref<ProxyStructureOption[]>([])
const statusTogglingId = ref<string | null>(null)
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
      return L.value.mustBeJsonObject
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

const listRequest = useLatestRequest(async () => {
  const res = await api.serviceCenter.servicePage({
    query: {
      pageNum: pagination.pageNum.value,
      pageSize: pagination.pageSize.value,
      keyword: filters.keyword.trim() || undefined,
      serviceType: filters.serviceType ?? undefined,
      status: filters.status ?? undefined,
    },
  })
  rows.value = pagination.applyPageResult(res)
})

function handleSearch(): void {
  pagination.setPage(1)
  void listRequest.run()
}

function handleReset(): void {
  filters.keyword = ''
  filters.serviceType = null
  filters.status = null
  pagination.setPage(1)
  void listRequest.run()
}

function handlePageChange(payload: {
  pageNum: number
  pageSize: number
}): void {
  if (payload.pageSize !== pagination.pageSize.value) {
    pagination.setPageSize(payload.pageSize)
  }
  pagination.setPage(payload.pageNum)
  void listRequest.run()
}

// ---------------------------------------------------------------------------
// Create / Edit Modal + Transport Builder + Secret Slots Editor
// ---------------------------------------------------------------------------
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

const modalVisible = ref(false)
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
      message: L.value.serviceCodeRequired,
      trigger: ['input', 'blur'],
    },
    {
      validator: (_rule, value: string) => {
        if (!value || isValidCodeIdentifier(value.trim()))
          return true
        return new Error(L.value.codePatternErr)
      },
      trigger: ['input', 'blur'],
    },
  ],
  serviceName: [
    {
      required: true,
      message: L.value.serviceNameRequired,
      trigger: ['input', 'blur'],
    },
  ],
  serviceType: [
    {
      required: true,
      message: L.value.serviceTypeRequired,
      trigger: ['change', 'blur'],
    },
  ],
  baseUrl: [
    {
      required: true,
      message: L.value.baseUrlRequired,
      trigger: ['input', 'blur'],
    },
    {
      validator: (_rule, value: string) => {
        if (!value || isValidHttpUrl(value.trim()))
          return true
        return new Error(L.value.baseUrlInvalid)
      },
      trigger: ['input', 'blur'],
    },
  ],
  transportJson: [
    {
      validator: (_rule, value: string) => {
        const err = validateJsonObjectOrEmpty(value ?? '')
        return err
          ? new Error(`${L.value.transportJsonPrefix}: ${err}`)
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
          ? new Error(`${L.value.authConfigJsonPrefix}: ${err}`)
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
    showWarningMessage(L.value.invalidJsonWarn)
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
      throw new Error(L.value.secretNameEmpty)
    }
    if (!draft.value) {
      throw new Error(L.value.secretValueEmpty(name))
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

function openCreateModal(): void {
  editingDetail.value = null
  resetForm()
  modalVisible.value = true
  void loadReferenceOptions()
}

async function openEditModal(row: ProxyServiceItem): Promise<void> {
  resetForm()
  modalVisible.value = true
  modalLoading.value = true
  try {
    const [detail] = await Promise.all([
      api.serviceCenter.serviceGet({
        params: { id: row.id },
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
    modalVisible.value = false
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
          : L.value.invalidSecretEntries,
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
      showSuccessMessage(L.value.updatedService(body.serviceName))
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
      showSuccessMessage(L.value.createdService(body.serviceCode))
    }
    modalVisible.value = false
    await Promise.all([
      listRequest.run(),
      loadReferenceOptions(),
    ])
  },
  {
    validate: async () => {
      if (!formRef.value)
        return
      await formRef.value.validate()
    },
  },
)

async function handleToggleStatus(
  row: ProxyServiceItem,
  nextValue: boolean,
): Promise<void> {
  if (!canChangeStatus.value || statusTogglingId.value)
    return
  statusTogglingId.value = row.id
  try {
    const nextStatus = nextValue ? 1 : 0
    const updated = await api.serviceCenter.serviceChangeStatus({
      params: { id: row.id },
      body: {
        revision: row.revision,
        status: nextStatus,
      },
    })
    const idx = rows.value.findIndex(item => item.id === row.id)
    if (idx >= 0) {
      rows.value[idx] = {
        ...rows.value[idx],
        status: updated.status,
        revision: updated.revision,
        updatedAt: updated.updatedAt,
      }
    }
    showSuccessMessage(
      nextStatus === 1
        ? L.value.enabledService(row.serviceCode)
        : L.value.disabledService(row.serviceCode),
    )
  }
  finally {
    statusTogglingId.value = null
  }
}

async function handleDeleteService(row: ProxyServiceItem): Promise<void> {
  if (!canDelete.value)
    return
  const res = await rawApi.invokeProxyRaw(
    `/api/v1/service-center/services/${encodeURIComponent(row.id)}`,
    {
      method: 'DELETE',
      query: { revision: row.revision },
    },
  )
  if (!res.ok) {
    const problem = await readProblemDetails(res.response)
    showErrorMessage(
      problem
        ? formatProblemMessage(problem)
        : L.value.deleteFailed(res.status),
    )
    return
  }
  showSuccessMessage(L.value.deletedService(row.serviceCode))
  await Promise.all([
    listRequest.run(),
    loadReferenceOptions(),
  ])
}

const columns = computed<DataTableColumns<ProxyServiceItem>>(() => [
  {
    title: t('serviceCenter.serviceCode'),
    key: 'serviceCode',
    width: 155,
    ellipsis: { tooltip: true },
    render: row => h('span', { class: 'font-mono font-medium' }, row.serviceCode),
  },
  {
    title: t('serviceCenter.serviceName'),
    key: 'serviceName',
    width: 165,
    ellipsis: { tooltip: true },
  },
  {
    title: t('serviceCenter.serviceType'),
    key: 'serviceType',
    width: 108,
    render: row =>
      h(
        NTag,
        {
          size: 'small',
          bordered: false,
          type: row.serviceType === 'AUTH'
            ? 'warning'
            : 'info',
        },
        () => row.serviceType,
      ),
  },
  {
    title: t('serviceCenter.baseUrl'),
    key: 'baseUrl',
    minWidth: 210,
    ellipsis: { tooltip: true },
    render: row => h('span', { class: 'font-mono text-xs' }, row.baseUrl),
  },
  {
    title: L.value.transformMode,
    key: 'transformMode',
    width: 126,
    render: row =>
      h(NTag, { size: 'small', bordered: false }, () => row.transformMode),
  },
  {
    title: t('serviceCenter.secretSlots'),
    key: 'secretSlots',
    width: 170,
    render: (row) => {
      if (!row.secretSlots || row.secretSlots.length === 0) {
        return h('span', { class: 'text-xs text-text-3' }, t('common.none'))
      }
      return h(NSpace, { size: 4, wrap: true }, () =>
        row.secretSlots.map(slot =>
          h(
            NTag,
            {
              size: 'tiny',
              type: 'success',
              bordered: false,
              class: 'font-mono',
            },
            () => slot,
          ),
        ))
    },
  },
  {
    title: L.value.rev,
    key: 'revision',
    width: 70,
    render: row => h('span', { class: 'font-mono text-xs' }, `r${row.revision}`),
  },
  {
    title: t('common.status'),
    key: 'status',
    width: 90,
    render: row =>
      h(NSwitch, {
        value: row.status === 1,
        size: 'small',
        disabled: !canChangeStatus.value,
        loading: statusTogglingId.value === row.id,
        onUpdateValue: (val: boolean) => void handleToggleStatus(row, val),
      }),
  },
  {
    title: t('common.updatedAt'),
    key: 'updatedAt',
    width: 162,
    render: row => formatDateTime(row.updatedAt),
  },
  {
    title: t('common.actions'),
    key: 'actions',
    width: 145,
    fixed: 'right',
    render: (row) => {
      const buttons: VNodeChild[] = []
      if (canUpdate.value) {
        buttons.push(
          h(
            NButton,
            {
              size: 'tiny',
              secondary: true,
              onClick: () => void openEditModal(row),
            },
            () => t('common.edit'),
          ),
        )
      }
      if (canDelete.value) {
        buttons.push(
          h(
            NPopconfirm,
            {
              onPositiveClick: () => void handleDeleteService(row),
            },
            {
              trigger: () =>
                h(
                  NButton,
                  { size: 'tiny', secondary: true, type: 'error' },
                  () => t('common.delete'),
                ),
              default: () => L.value.deleteConfirm(row.serviceCode, row.revision),
            },
          ),
        )
      }
      return h(NSpace, { size: 6 }, () => buttons)
    },
  },
])

onMounted(() => {
  void Promise.all([
    listRequest.run(),
    loadReferenceOptions(),
  ])
})
</script>

<template>
  <div class="flex flex-col gap-4">
    <QueryBar
      :loading="listRequest.loading.value"
      @search="handleSearch"
      @reset="handleReset"
    >
      <NInput
        v-model:value="filters.keyword"
        :placeholder="L.searchPlaceholder"
        clearable
        class="w-260px"
        @clear="handleSearch"
      />
      <NSelect
        v-model:value="filters.serviceType"
        :options="serviceTypeOptions"
        :placeholder="t('serviceCenter.serviceType')"
        clearable
        class="w-150px"
        @update:value="handleSearch"
      />
      <NSelect
        v-model:value="filters.status"
        :options="statusFilterOptions"
        :placeholder="t('common.status')"
        clearable
        class="w-140px"
        @update:value="handleSearch"
      />
    </QueryBar>

    <DataTable
      :title="t('serviceCenter.servicesTitle')"
      :columns="columns"
      :data="rows"
      :loading="listRequest.loading.value"
      :row-key="(row: ProxyServiceItem) => row.id"
      :page-num="pagination.pageNum.value"
      :page-size="pagination.pageSize.value"
      :total-count="pagination.totalCount.value"
      :scroll-x="1400"
      @page-change="handlePageChange"
      @refresh="listRequest.run()"
    >
      <template #toolbar>
        <NButton
          v-perm="'service-center:service:create'"
          type="primary"
          size="small"
          @click="openCreateModal"
        >
          <template #icon>
            <DynamicIcon name="i-tabler-plus" :size="15" />
          </template>
          {{ t("serviceCenter.createService") }}
        </NButton>
      </template>
    </DataTable>

    <!-- Create / Edit Service Modal -->
    <NModal
      v-model:show="modalVisible"
      preset="card"
      :title="
        isEditMode
          ? `${t('serviceCenter.editService')}: ${editingDetail?.serviceCode} (rev ${editingDetail?.revision})`
          : t('serviceCenter.createService')
      "
      class="w-760px max-w-95vw"
      :mask-closable="!saveServiceSubmit.busy.value"
    >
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
                  :placeholder="L.serviceCodePlaceholder"
                />
              </NFormItem>
            </NGi>
            <NGi>
              <NFormItem :label="t('serviceCenter.serviceName')" path="serviceName">
                <NInput
                  v-model:value="formModel.serviceName"
                  :placeholder="L.serviceNamePlaceholder"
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
              <NFormItem :label="L.transformMode" path="transformMode">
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
              <NFormItem :label="L.authServiceLabel" path="authServiceId">
                <NSelect
                  v-model:value="formModel.authServiceId"
                  :options="authServiceSelectOptions"
                  :placeholder="L.authServicePlaceholder"
                  clearable
                  filterable
                />
              </NFormItem>
            </NGi>
            <NGi>
              <NFormItem :label="L.defaultStructureLabel" path="structureId">
                <NSelect
                  v-model:value="formModel.structureId"
                  :options="structureSelectOptions"
                  :placeholder="L.defaultStructurePlaceholder"
                  clearable
                  filterable
                />
              </NFormItem>
            </NGi>
            <NGi>
              <NFormItem :label="L.transformerKeyLabel" path="transformerKey">
                <NInput
                  v-model:value="formModel.transformerKey"
                  :placeholder="L.transformerKeyPlaceholder"
                />
              </NFormItem>
            </NGi>
            <NGi>
              <NFormItem :label="L.transportTimeoutLabel">
                <NInputNumber
                  :value="transportTimeoutMs"
                  :min="100"
                  :max="300000"
                  :step="500"
                  clearable
                  class="w-full"
                  :placeholder="L.transportTimeoutPlaceholder"
                  @update:value="handleTimeoutQuickChange"
                />
              </NFormItem>
            </NGi>
          </NGrid>

          <NFormItem :label="L.transportJsonLabel" path="transportJson">
            <div class="w-full flex flex-col gap-1">
              <div class="flex justify-end">
                <NButton
                  text
                  size="tiny"
                  type="primary"
                  @click="formatJsonField('transportJson')"
                >
                  {{ L.formatJson }}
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
            :label="L.authConfigJsonLabel"
            path="authConfigJson"
          >
            <div class="w-full flex flex-col gap-1">
              <div class="flex justify-end">
                <NButton
                  text
                  size="tiny"
                  type="primary"
                  @click="formatJsonField('authConfigJson')"
                >
                  {{ L.formatJson }}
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

          <NFormItem :label="L.descriptionLabel" path="description">
            <NInput
              v-model:value="formModel.description"
              type="textarea"
              :rows="2"
              :placeholder="L.descriptionPlaceholder"
            />
          </NFormItem>

          <NFormItem v-if="!isEditMode" :label="L.initialStatus" path="status">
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
            {{ L.secretNotice }}
          </NAlert>

          <div v-if="existingSecretSlots.length > 0" class="mb-3">
            <div class="text-xs text-text-3 mb-1">
              {{ L.configuredSlotsHint }}
            </div>
            <NSpace :size="6" wrap>
              <NTag
                v-for="slot in existingSecretSlots"
                :key="slot"
                size="small"
                :type="removeSecretSlots.includes(slot) ? 'error' : 'success'"
                :bordered="true"
                class="cursor-pointer font-mono"
                @click="toggleRemoveExistingSecret(slot)"
              >
                {{
                  removeSecretSlots.includes(slot)
                    ? `${slot}${L.willRemoveSuffix}`
                    : slot
                }}
              </NTag>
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
                :placeholder="L.slotNamePlaceholder"
              />
              <NInput
                v-model:value="row.value"
                size="small"
                type="password"
                show-password-on="click"
                class="flex-1 font-mono"
                :placeholder="L.slotValuePlaceholder"
              />
              <NButton
                size="small"
                quaternary
                type="error"
                @click="removeSecretDraftRow(row.uid)"
              >
                {{ L.removeBtn }}
              </NButton>
            </div>
            <div>
              <NButton size="tiny" dashed type="primary" @click="addSecretRow">
                <template #icon>
                  <DynamicIcon name="i-tabler-key" :size="14" />
                </template>
                {{ t("serviceCenter.addSecretSlot") }}
              </NButton>
            </div>
          </div>
        </NForm>
      </NSpin>

      <template #footer>
        <div class="flex justify-end gap-2">
          <NButton
            size="small"
            :disabled="saveServiceSubmit.busy.value"
            @click="modalVisible = false"
          >
            {{ t("common.cancel") }}
          </NButton>
          <NButton
            size="small"
            type="primary"
            :loading="saveServiceSubmit.busy.value"
            :disabled="modalLoading"
            @click="saveServiceSubmit.submit()"
          >
            {{ isEditMode ? L.saveChanges : t("serviceCenter.createService") }}
          </NButton>
        </div>
      </template>
    </NModal>
  </div>
</template>
