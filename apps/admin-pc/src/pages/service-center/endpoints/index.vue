<script setup lang="ts">
import { computed, h, onMounted, reactive, ref } from 'vue'
import type { VNodeChild } from 'vue'
import { useI18n } from 'vue-i18n'
import {

  NAlert,
  NButton,
  NCard,
  NDataTable,
  NDescriptions,
  NDescriptionsItem,
  NDivider,
  NDrawer,
  NDrawerContent,
  NForm,
  NFormItem,
  NGi,
  NGrid,
  NInput,
  NInputNumber,
  NModal,
  NPopconfirm,
  NRadioButton,
  NRadioGroup,
  NSelect,
  NSpace,
  NSpin,
  NSwitch,
  NTabPane,
  NTabs,
  NTag,

} from 'naive-ui'
import type { DataTableColumns, FormInst, FormRules, SelectOption } from 'naive-ui'
import {

  readProblemDetails,

} from '@ciallo-admin/api-client'
import type { CreateProxyEndpointReq, ProxyDebugContextResp, ProxyEndpointDetail, ProxyEndpointItem, ProxyServiceOption, ProxyStructureOption, SecretMutationReq, SecretSlotUpdate, UpdateProxyEndpointReq } from '@ciallo-admin/api-client'
import {
  formatDateTime,
  formatProblemMessage,
  isValidCodeIdentifier,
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
        filterServicePlaceholder: '按所属服务筛选',
        searchPlaceholder: '搜索接口编码、名称或路径',
        methodPlaceholder: '请求方法',
        interfaceName: '接口名称',
        service: '所属服务',
        upstreamPath: '上游路径',
        invokePermission: '调用权限码',
        debugBtn: '调试',
        mustBeJsonObject: '必须是合法的 JSON 对象',
        mustBeJsonArray: '必须是合法的 JSON 数组',
        serviceRequired: '请选择所属服务',
        interfaceCodeRequired: '请输入接口编码',
        codePatternErr: '仅支持字母、数字、下划线、连字符或冒号',
        interfaceNameRequired: '请输入接口名称',
        httpMethodRequired: '请选择 HTTP 方法',
        routePathRequired: '请输入代理路径',
        upstreamPathRequired: '请输入上游路径',
        invokePermRequired: '请输入调用权限码',
        invalidJsonWarn: '当前内容不是合法 JSON',
        secretNameEmpty: '密钥槽名称不能为空',
        secretValueEmpty: (name: string) => `密钥槽「${name}」的值不能为空`,
        invalidSecretEntries: '密钥槽配置无效',
        selectServiceWarn: '请先选择所属服务',
        updatedEndpoint: (name: string) => `已更新接口「${name}」`,
        createdEndpoint: (code: string) => `已创建接口「${code}」`,
        enabledEndpoint: (code: string) => `已启用接口「${code}」`,
        disabledEndpoint: (code: string) => `已停用接口「${code}」`,
        deletedEndpoint: (code: string) => `已删除接口「${code}」`,
        deleteFailed: (status: number) => `删除失败（HTTP ${status}）`,
        deleteConfirm: (code: string, rev: string) =>
          `确认删除代理接口「${code}」（rev ${rev}）吗？`,
        tabBasic: '基础与路由',
        tabCache: '缓存与传输',
        tabPresets: '预设参数与请求头',
        tabSecrets: '密钥槽',
        selectServicePlaceholder: '选择所属服务',
        interfaceCodePlaceholder: '例如 get_order_detail',
        interfaceNamePlaceholder: '便于识别的接口名称',
        requestBodyType: '请求体类型',
        responseStructureOpt: '响应结构模板（可选）',
        responseStructurePlaceholder: '继承服务默认结构或单独覆盖',
        descriptionLabel: '描述说明',
        descriptionPlaceholder: '接口用途与调用说明',
        initialStatus: '初始状态',
        cacheEnabledLabel: '启用响应缓存',
        cacheBypass: '直通',
        cachePolicyJson: '缓存策略 JSON',
        transportOverrideJson: '传输覆盖配置 JSON',
        presetParamsJson: '预设 Query 参数 JSON',
        presetHeadersJson: '预设请求头 JSON',
        allowedHeadersJson: '允许透传的请求头 JSON（数组）',
        contextBindingsJson: '上下文变量绑定 JSON',
        formatJson: '格式化 JSON',
        secretNotice:
          '接口级密钥槽会覆盖同名的服务级密钥槽。密钥值为仅写不回显。',
        configuredSlotsHint: '已配置密钥槽（点击切换待删除状态）：',
        willRemoveSuffix: '（将移除）',
        slotNamePlaceholder: '槽位名',
        slotValuePlaceholder: '密钥值（仅写不回显）',
        removeBtn: '移除',
        saveChanges: '保存修改',
        debugWarningsTitle: '调试上下文提示',
        methodAndBody: '方法 / 请求体',
        requestConfigTitle: '请求配置',
        invokeVia: '调用方式：',
        byKey: '按接口编码 (by-key)',
        byPath: '按代理路径 (by-path)',
        queryParams: 'Query 参数',
        addParam: '+ 添加参数',
        requestHeaders: '请求头',
        allowedPrefix: '允许透传',
        addHeader: '+ 添加请求头',
        requestBody: '请求体',
        bodyJsonErr: 'JSON 请求体模式下必须填写合法 JSON',
        debugFailedFallback: '代理调试调用失败',
        responseInspectorTitle: '响应观测面板',
        debugEmptyHint: '在上方配置参数并点击发起调用，即可查看代理响应与观测头。',
        tabPayload: '响应体',
        tabHeaders: (count: number) => `响应头 (${count})`,
        tabContext: '预设上下文',
        emptyBody: '（空响应体）',
        clipboardUnavailable: '当前环境不支持写入剪贴板',
        headerNameCol: '响应头',
        headerValCol: '值',
        presetParamsTitle: '预设 Query 参数',
        presetHeadersTitle: '预设请求头',
        contextBindingsTitle: '上下文绑定',
      }
    : {
        filterServicePlaceholder: 'Filter by service',
        searchPlaceholder: 'Search code, name, or path',
        methodPlaceholder: 'Method',
        interfaceName: 'Interface Name',
        service: 'Service',
        upstreamPath: 'Upstream Path',
        invokePermission: 'Invoke Permission',
        debugBtn: 'Debug',
        mustBeJsonObject: 'Must be a JSON object',
        mustBeJsonArray: 'Must be a JSON array',
        serviceRequired: 'Service is required',
        interfaceCodeRequired: 'Interface code is required',
        codePatternErr: 'Use letters, digits, underscores, hyphens, or colons',
        interfaceNameRequired: 'Interface name is required',
        httpMethodRequired: 'HTTP method is required',
        routePathRequired: 'Route path is required',
        upstreamPathRequired: 'Upstream path is required',
        invokePermRequired: 'Invoke permission code is required',
        invalidJsonWarn: 'Field does not contain valid JSON',
        secretNameEmpty: 'Secret slot name cannot be empty',
        secretValueEmpty: (name: string) =>
          `Secret slot "${name}" requires a non-empty value`,
        invalidSecretEntries: 'Invalid secret slot entries',
        selectServiceWarn: 'Please select a service',
        updatedEndpoint: (name: string) => `Updated endpoint "${name}"`,
        createdEndpoint: (code: string) => `Created endpoint "${code}"`,
        enabledEndpoint: (code: string) => `Enabled endpoint "${code}"`,
        disabledEndpoint: (code: string) => `Disabled endpoint "${code}"`,
        deletedEndpoint: (code: string) => `Deleted endpoint "${code}"`,
        deleteFailed: (status: number) => `Delete failed (HTTP ${status})`,
        deleteConfirm: (code: string, rev: string) =>
          `Delete endpoint "${code}" (rev ${rev})?`,
        tabBasic: 'Basic & Routing',
        tabCache: 'Cache & Transport',
        tabPresets: 'Presets & Headers',
        tabSecrets: 'Secret Slots',
        selectServicePlaceholder: 'Select service',
        interfaceCodePlaceholder: 'e.g. get_order_detail',
        interfaceNamePlaceholder: 'Human-readable endpoint name',
        requestBodyType: 'Request Body Type',
        responseStructureOpt: 'Response Structure (Optional)',
        responseStructurePlaceholder: 'Inherit service structure or override',
        descriptionLabel: 'Description',
        descriptionPlaceholder: 'Endpoint notes',
        initialStatus: 'Initial Status',
        cacheEnabledLabel: 'Response Cache Enabled',
        cacheBypass: 'Bypass',
        cachePolicyJson: 'Cache Policy JSON',
        transportOverrideJson: 'Transport Override JSON',
        presetParamsJson: 'Preset Query Params JSON',
        presetHeadersJson: 'Preset Headers JSON',
        allowedHeadersJson: 'Allowed Passthrough Headers JSON (Array)',
        contextBindingsJson: 'Context Bindings JSON',
        formatJson: 'Format JSON',
        secretNotice:
          'Endpoint-scoped secret slots override service-level secrets with the same name. Values are write-only and never echoed back.',
        configuredSlotsHint: 'Configured Slots (click to toggle removal):',
        willRemoveSuffix: ' (will remove)',
        slotNamePlaceholder: 'Slot name',
        slotValuePlaceholder: 'Secret value (write-only)',
        removeBtn: 'Remove',
        saveChanges: 'Save Changes',
        debugWarningsTitle: 'Debug Context Warnings',
        methodAndBody: 'Method / Body',
        requestConfigTitle: 'Request Configuration',
        invokeVia: 'Invoke Via:',
        byKey: 'By Key',
        byPath: 'By Path',
        queryParams: 'Query Parameters',
        addParam: '+ Add Param',
        requestHeaders: 'Request Headers',
        allowedPrefix: 'Allowed',
        addHeader: '+ Add Header',
        requestBody: 'Request Body',
        bodyJsonErr: 'Request body must be valid JSON for JSON body type',
        debugFailedFallback: 'Proxy debug request failed',
        responseInspectorTitle: 'Response Inspector',
        debugEmptyHint:
          'Configure request parameters above and invoke to inspect the proxy response.',
        tabPayload: 'Payload',
        tabHeaders: (count: number) => `Headers (${count})`,
        tabContext: 'Preset Context',
        emptyBody: '(empty body)',
        clipboardUnavailable: 'Clipboard write unavailable',
        headerNameCol: 'Header',
        headerValCol: 'Value',
        presetParamsTitle: 'Preset Params',
        presetHeadersTitle: 'Preset Headers',
        contextBindingsTitle: 'Context Bindings',
      },
)

const canUpdate = computed(() =>
  authStore.hasPerm('service-center:interface:update'),
)
const canChangeStatus = computed(() =>
  authStore.hasPerm('service-center:interface:changeStatus'),
)
const canDelete = computed(() =>
  authStore.hasPerm('service-center:interface:delete'),
)
const canDebug = computed(() =>
  authStore.hasPerm('service-center:proxy:debug'),
)

const filters = reactive<{
  serviceId: string | null
  keyword: string
  httpMethod: string | null
  status: number | null
}>({
  serviceId: null,
  keyword: '',
  httpMethod: null,
  status: null,
})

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

const rows = ref<ProxyEndpointItem[]>([])
const serviceOptions = ref<ProxyServiceOption[]>([])
const structureOptions = ref<ProxyStructureOption[]>([])
const statusTogglingId = ref<string | null>(null)

const serviceMap = computed(() => {
  const map = new Map<string, ProxyServiceOption>()
  for (const svc of serviceOptions.value) {
    map.set(svc.id, svc)
  }
  return map
})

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

const displayedRows = computed<ProxyEndpointItem[]>(() => {
  if (!filters.httpMethod)
    return rows.value
  return rows.value.filter(
    item => item.httpMethod.toUpperCase() === filters.httpMethod,
  )
})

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
        return L.value.mustBeJsonObject
      }
    }
    else if (expectedKind === 'array') {
      if (!Array.isArray(parsed)) {
        return L.value.mustBeJsonArray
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

const listRequest = useLatestRequest(async () => {
  const res = await api.serviceCenter.endpointPage({
    query: {
      pageNum: pagination.pageNum.value,
      pageSize: pagination.pageSize.value,
      serviceId: filters.serviceId ?? undefined,
      keyword: filters.keyword.trim() || undefined,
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
  filters.serviceId = null
  filters.keyword = ''
  filters.httpMethod = null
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
// Create / Edit Endpoint Modal
// ---------------------------------------------------------------------------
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

const modalVisible = ref(false)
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
      message: L.value.serviceRequired,
      trigger: ['change', 'blur'],
    },
  ],
  interfaceCode: [
    {
      required: true,
      message: L.value.interfaceCodeRequired,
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
  interfaceName: [
    {
      required: true,
      message: L.value.interfaceNameRequired,
      trigger: ['input', 'blur'],
    },
  ],
  httpMethod: [
    {
      required: true,
      message: L.value.httpMethodRequired,
      trigger: ['change', 'blur'],
    },
  ],
  routePath: [
    {
      required: true,
      message: L.value.routePathRequired,
      trigger: ['input', 'blur'],
    },
  ],
  upstreamPath: [
    {
      required: true,
      message: L.value.upstreamPathRequired,
      trigger: ['input', 'blur'],
    },
  ],
  invokePermission: [
    {
      required: true,
      message: L.value.invokePermRequired,
      trigger: ['input', 'blur'],
    },
  ],
  presetParamsJson: [
    {
      validator: (_rule, value: string) => {
        const err = validateJsonString(value ?? '', 'object')
        return err
          ? new Error(`${L.value.presetParamsJson}: ${err}`)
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
          ? new Error(`${L.value.presetHeadersJson}: ${err}`)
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
          ? new Error(`${L.value.allowedHeadersJson}: ${err}`)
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
          ? new Error(`${L.value.cachePolicyJson}: ${err}`)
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
          ? new Error(`${L.value.transportOverrideJson}: ${err}`)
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
          ? new Error(`${L.value.contextBindingsJson}: ${err}`)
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
    showWarningMessage(L.value.invalidJsonWarn)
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
      throw new Error(L.value.secretNameEmpty)
    }
    if (!draft.value) {
      throw new Error(L.value.secretValueEmpty(name))
    }
    setSlots.push({ name, value: draft.value })
  }
  const removeSlots = [...removeSecretSlots.value]
  if (setSlots.length === 0 && removeSlots.length === 0)
    return undefined
  return { setSlots, removeSlots }
}

function resetForm(): void {
  formModel.serviceId = filters.serviceId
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

function openCreateModal(): void {
  editingDetail.value = null
  resetForm()
  modalVisible.value = true
  void loadReferenceOptions()
}

async function openEditModal(row: ProxyEndpointItem): Promise<void> {
  resetForm()
  modalVisible.value = true
  modalLoading.value = true
  try {
    const [detail] = await Promise.all([
      api.serviceCenter.endpointGet({
        params: { id: row.id },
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
    modalVisible.value = false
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
          : L.value.invalidSecretEntries,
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
      showSuccessMessage(L.value.updatedEndpoint(body.interfaceName))
    }
    else {
      if (!formModel.serviceId) {
        showWarningMessage(L.value.selectServiceWarn)
        return
      }
      const body: CreateProxyEndpointReq = {
        serviceId: formModel.serviceId,
        interfaceCode: formModel.interfaceCode.trim(),
        status: formModel.status,
        ...commonFields,
      }
      await api.serviceCenter.endpointCreate({ body })
      showSuccessMessage(L.value.createdEndpoint(body.interfaceCode))
    }
    modalVisible.value = false
    await listRequest.run()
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
  row: ProxyEndpointItem,
  nextValue: boolean,
): Promise<void> {
  if (!canChangeStatus.value || statusTogglingId.value)
    return
  statusTogglingId.value = row.id
  try {
    const nextStatus = nextValue ? 1 : 0
    const updated = await api.serviceCenter.endpointChangeStatus({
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
        ? L.value.enabledEndpoint(row.interfaceCode)
        : L.value.disabledEndpoint(row.interfaceCode),
    )
  }
  finally {
    statusTogglingId.value = null
  }
}

async function handleDeleteEndpoint(row: ProxyEndpointItem): Promise<void> {
  if (!canDelete.value)
    return
  const res = await rawApi.invokeProxyRaw(
    `/api/v1/service-center/endpoints/${encodeURIComponent(row.id)}`,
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
  showSuccessMessage(L.value.deletedEndpoint(row.interfaceCode))
  await listRequest.run()
}

// ---------------------------------------------------------------------------
// Interactive Proxy Debug Drawer
// ---------------------------------------------------------------------------
interface KeyValueDraft {
  uid: number
  key: string
  value: string
}

interface DebugResponseSnapshot {
  ok: boolean
  status: number
  elapsedMs: number
  requestUrl: string
  responseMode: string | null
  proxyCache: string | null
  upstreamStatus: number | null
  traceId: string | null
  contentType: string
  bodyFormatted: string
  headers: Array<{ name: string, value: string }>
}

const debugDrawerVisible = ref(false)
const debugContextLoading = ref(false)
const debugInvoking = ref(false)
const debugContext = ref<ProxyDebugContextResp | null>(null)
const debugInvokeMode = ref<'by-key' | 'by-path'>('by-key')
const debugPathInput = ref('')
const debugResponseMode = ref<'STANDARD' | 'RAW'>('STANDARD')
const debugQueryRows = ref<KeyValueDraft[]>([])
const debugHeaderRows = ref<KeyValueDraft[]>([])
const debugBodyText = ref('')
const debugResponse = ref<DebugResponseSnapshot | null>(null)
const debugActiveResultTab = ref<string>('body')
let kvSeq = 0

function addKvRow(list: KeyValueDraft[], key = '', value = ''): void {
  list.push({ uid: ++kvSeq, key, value })
}

function removeKvRow(target: 'query' | 'header', uid: number): void {
  if (target === 'query') {
    debugQueryRows.value = debugQueryRows.value.filter(r => r.uid !== uid)
  }
  else {
    debugHeaderRows.value = debugHeaderRows.value.filter(r => r.uid !== uid)
  }
}

const debugComputedPath = computed(() => {
  const ctx = debugContext.value
  if (!ctx)
    return ''
  const svc = encodeURIComponent(ctx.serviceCode)
  if (debugInvokeMode.value === 'by-key') {
    return `/api/v1/service-center/debug/${svc}/by-key/${encodeURIComponent(ctx.interfaceCode)}`
  }
  const cleanSuffix = debugPathInput.value.replace(/^\/+/, '')
  return `/api/v1/service-center/debug/${svc}/by-path/${cleanSuffix}`
})

const debugMethodSupportsBody = computed(() => {
  const m = (debugContext.value?.httpMethod || 'GET').toUpperCase()
  return m !== 'GET' && m !== 'HEAD'
})

async function openDebugDrawer(row: ProxyEndpointItem): Promise<void> {
  debugDrawerVisible.value = true
  debugContextLoading.value = true
  debugContext.value = null
  debugResponse.value = null
  debugQueryRows.value = []
  debugHeaderRows.value = []
  debugBodyText.value = ''
  debugInvokeMode.value = 'by-key'
  debugActiveResultTab.value = 'body'

  try {
    const ctx = await api.serviceCenter.endpointDebugContext({
      params: { id: row.id },
    })
    debugContext.value = ctx
    debugPathInput.value = ctx.routePath || '/'
    debugResponseMode.value
      = ctx.responseMode.toUpperCase() === 'RAW'
        ? 'RAW'
        : 'STANDARD'
    if (
      ctx.httpMethod.toUpperCase() !== 'GET'
      && ctx.httpMethod.toUpperCase() !== 'HEAD'
      && ctx.requestBodyType.toUpperCase() === 'JSON'
    ) {
      debugBodyText.value = '{}'
    }
  }
  catch {
    debugDrawerVisible.value = false
  }
  finally {
    debugContextLoading.value = false
  }
}

function formatDebugBodyJson(): void {
  const raw = debugBodyText.value.trim()
  if (!raw)
    return
  try {
    const parsed: unknown = JSON.parse(raw)
    debugBodyText.value = JSON.stringify(parsed, null, 2)
  }
  catch {
    showWarningMessage(L.value.invalidJsonWarn)
  }
}

async function handleSendDebugRequest(): Promise<void> {
  const ctx = debugContext.value
  if (!ctx || debugInvoking.value)
    return

  const queryObj: Record<string, string> = {}
  for (const row of debugQueryRows.value) {
    const k = row.key.trim()
    if (k)
      queryObj[k] = row.value
  }

  const headerObj: Record<string, string> = {}
  for (const row of debugHeaderRows.value) {
    const k = row.key.trim()
    if (k)
      headerObj[k] = row.value
  }

  let bodyPayload: BodyInit | Record<string, unknown> | undefined
  if (debugMethodSupportsBody.value && debugBodyText.value.trim().length > 0) {
    const trimmed = debugBodyText.value.trim()
    if (ctx.requestBodyType.toUpperCase() === 'JSON') {
      try {
        const parsed: unknown = JSON.parse(trimmed)
        if (
          typeof parsed === 'object'
          && parsed !== null
          && !Array.isArray(parsed)
        ) {
          bodyPayload = parsed as Record<string, unknown>
        }
        else {
          bodyPayload = trimmed
          if (!headerObj['Content-Type'] && !headerObj['content-type']) {
            headerObj['Content-Type'] = 'application/json'
          }
        }
      }
      catch {
        showWarningMessage(L.value.bodyJsonErr)
        return
      }
    }
    else {
      bodyPayload = debugBodyText.value
    }
  }

  debugInvoking.value = true
  const startedAt = performance.now()
  const targetPath = debugComputedPath.value

  try {
    const res = await rawApi.invokeProxyRaw(targetPath, {
      method: ctx.httpMethod,
      responseMode: debugResponseMode.value,
      query: Object.keys(queryObj).length > 0
        ? queryObj
        : undefined,
      headers: Object.keys(headerObj).length > 0
        ? headerObj
        : undefined,
      body: bodyPayload,
    })
    const elapsedMs = Math.round(performance.now() - startedAt)
    const rawText = await res.response.text()
    let formatted = rawText
    if (rawText.trim().length > 0) {
      try {
        const parsed: unknown = JSON.parse(rawText)
        formatted = JSON.stringify(parsed, null, 2)
      }
      catch {
        formatted = rawText
      }
    }

    const headerList: Array<{ name: string, value: string }> = []
    res.headers.forEach((value, name) => {
      headerList.push({ name, value })
    })

    debugResponse.value = {
      ok: res.ok,
      status: res.status,
      elapsedMs,
      requestUrl: targetPath,
      responseMode: res.headers.get('x-proxy-response-mode'),
      proxyCache: res.proxyCache,
      upstreamStatus: res.upstreamStatus,
      traceId: res.traceId,
      contentType: res.contentType,
      bodyFormatted: formatted,
      headers: headerList,
    }
    debugActiveResultTab.value = 'body'
  }
  catch (err) {
    showErrorMessage(
      err instanceof Error
        ? err.message
        : L.value.debugFailedFallback,
    )
  }
  finally {
    debugInvoking.value = false
  }
}

async function copyDebugBody(): Promise<void> {
  const text = debugResponse.value?.bodyFormatted
  if (!text)
    return
  try {
    await navigator.clipboard.writeText(text)
    showSuccessMessage(t('common.copied'))
  }
  catch {
    showWarningMessage(L.value.clipboardUnavailable)
  }
}

function renderMethodTag(method: string) {
  const upper = method.toUpperCase()
  const type
    = upper === 'GET'
      ? 'info'
      : upper === 'POST'
        ? 'success'
        : upper === 'PUT' || upper === 'PATCH'
          ? 'warning'
          : upper === 'DELETE'
            ? 'error'
            : 'default'
  return h(
    NTag,
    {
      size: 'small',
      bordered: false,
      type,
      class: 'font-mono font-semibold',
    },
    () => upper,
  )
}

const debugHeaderColumns = computed<
  DataTableColumns<{ name: string, value: string }>
>(() => [
  {
    title: L.value.headerNameCol,
    key: 'name',
    width: 220,
    render: row => h('span', { class: 'font-mono text-xs font-medium' }, row.name),
  },
  {
    title: L.value.headerValCol,
    key: 'value',
    render: row =>
      h('span', { class: 'font-mono text-xs break-all' }, row.value),
  },
])

const columns = computed<DataTableColumns<ProxyEndpointItem>>(() => [
  {
    title: t('serviceCenter.interfaceCode'),
    key: 'interfaceCode',
    width: 155,
    ellipsis: { tooltip: true },
    render: row =>
      h('span', { class: 'font-mono font-medium' }, row.interfaceCode),
  },
  {
    title: L.value.interfaceName,
    key: 'interfaceName',
    width: 165,
    ellipsis: { tooltip: true },
  },
  {
    title: L.value.service,
    key: 'serviceId',
    width: 155,
    ellipsis: { tooltip: true },
    render: (row) => {
      const svc = serviceMap.value.get(row.serviceId)
      return svc
        ? `${svc.serviceName} (${svc.serviceCode})`
        : `#${row.serviceId}`
    },
  },
  {
    title: t('log.method'),
    key: 'httpMethod',
    width: 88,
    render: row => renderMethodTag(row.httpMethod),
  },
  {
    title: t('serviceCenter.routePath'),
    key: 'routePath',
    width: 165,
    ellipsis: { tooltip: true },
    render: row => h('span', { class: 'font-mono text-xs' }, row.routePath),
  },
  {
    title: L.value.upstreamPath,
    key: 'upstreamPath',
    width: 165,
    ellipsis: { tooltip: true },
    render: row => h('span', { class: 'font-mono text-xs' }, row.upstreamPath),
  },
  {
    title: t('serviceCenter.responseMode'),
    key: 'responseMode',
    width: 105,
    render: row =>
      h(
        NTag,
        {
          size: 'small',
          bordered: false,
          type: row.responseMode === 'RAW'
            ? 'warning'
            : 'success',
        },
        () => row.responseMode,
      ),
  },
  {
    title: L.value.invokePermission,
    key: 'invokePermission',
    width: 180,
    ellipsis: { tooltip: true },
    render: row =>
      h('span', { class: 'font-mono text-xs' }, row.invokePermission),
  },
  {
    title: t('common.status'),
    key: 'status',
    width: 86,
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
    width: 160,
    render: row => formatDateTime(row.updatedAt),
  },
  {
    title: t('common.actions'),
    key: 'actions',
    width: 205,
    fixed: 'right',
    render: (row) => {
      const buttons: VNodeChild[] = []
      if (canDebug.value) {
        buttons.push(
          h(
            NButton,
            {
              size: 'tiny',
              secondary: true,
              type: 'primary',
              onClick: () => void openDebugDrawer(row),
            },
            () => L.value.debugBtn,
          ),
        )
      }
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
              onPositiveClick: () => void handleDeleteEndpoint(row),
            },
            {
              trigger: () =>
                h(
                  NButton,
                  { size: 'tiny', secondary: true, type: 'error' },
                  () => t('common.delete'),
                ),
              default: () => L.value.deleteConfirm(row.interfaceCode, row.revision),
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
    loadReferenceOptions(),
    listRequest.run(),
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
      <NSelect
        v-model:value="filters.serviceId"
        :options="serviceSelectOptions"
        :placeholder="L.filterServicePlaceholder"
        clearable
        filterable
        class="w-230px"
        @update:value="handleSearch"
      />
      <NInput
        v-model:value="filters.keyword"
        :placeholder="L.searchPlaceholder"
        clearable
        class="w-240px"
        @clear="handleSearch"
      />
      <NSelect
        v-model:value="filters.httpMethod"
        :options="httpMethodOptions"
        :placeholder="L.methodPlaceholder"
        clearable
        class="w-125px"
      />
      <NSelect
        v-model:value="filters.status"
        :options="statusFilterOptions"
        :placeholder="t('common.status')"
        clearable
        class="w-130px"
        @update:value="handleSearch"
      />
    </QueryBar>

    <DataTable
      :title="t('serviceCenter.endpointsTitle')"
      :columns="columns"
      :data="displayedRows"
      :loading="listRequest.loading.value"
      :row-key="(row: ProxyEndpointItem) => row.id"
      :page-num="pagination.pageNum.value"
      :page-size="pagination.pageSize.value"
      :total-count="pagination.totalCount.value"
      :scroll-x="1640"
      @page-change="handlePageChange"
      @refresh="listRequest.run()"
    >
      <template #toolbar>
        <NButton
          v-perm="'service-center:interface:create'"
          type="primary"
          size="small"
          @click="openCreateModal"
        >
          <template #icon>
            <DynamicIcon name="i-tabler-plus" :size="15" />
          </template>
          {{ t("serviceCenter.createEndpoint") }}
        </NButton>
      </template>
    </DataTable>

    <!-- Create / Edit Endpoint Modal -->
    <NModal
      v-model:show="modalVisible"
      preset="card"
      :title="
        isEditMode
          ? `${t('serviceCenter.editEndpoint')}: ${editingDetail?.interfaceCode} (rev ${editingDetail?.revision})`
          : t('serviceCenter.createEndpoint')
      "
      class="w-820px max-w-95vw"
      :mask-closable="!saveEndpointSubmit.busy.value"
    >
      <NSpin :show="modalLoading">
        <NForm
          ref="formRef"
          :model="formModel"
          :rules="formRules"
          label-placement="top"
          size="small"
        >
          <NTabs v-model:value="activeModalTab" type="line" animated>
            <NTabPane name="basic" :tab="L.tabBasic">
              <NGrid :cols="2" :x-gap="14">
                <NGi>
                  <NFormItem :label="L.service" path="serviceId">
                    <NSelect
                      v-model:value="formModel.serviceId"
                      :options="serviceSelectOptions"
                      :disabled="isEditMode"
                      :placeholder="L.selectServicePlaceholder"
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
                      :placeholder="L.interfaceCodePlaceholder"
                    />
                  </NFormItem>
                </NGi>
                <NGi>
                  <NFormItem :label="L.interfaceName" path="interfaceName">
                    <NInput
                      v-model:value="formModel.interfaceName"
                      :placeholder="L.interfaceNamePlaceholder"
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
                  <NFormItem :label="L.upstreamPath" path="upstreamPath">
                    <NInput
                      v-model:value="formModel.upstreamPath"
                      class="font-mono"
                      placeholder="/v2/orders/detail"
                    />
                  </NFormItem>
                </NGi>
                <NGi>
                  <NFormItem :label="L.requestBodyType" path="requestBodyType">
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
                  <NFormItem :label="L.responseStructureOpt" path="structureId">
                    <NSelect
                      v-model:value="formModel.structureId"
                      :options="structureSelectOptions"
                      :placeholder="L.responseStructurePlaceholder"
                      clearable
                      filterable
                    />
                  </NFormItem>
                </NGi>
                <NGi>
                  <NFormItem
                    :label="L.invokePermission"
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
            </NTabPane>

            <NTabPane name="cache" :tab="L.tabCache">
              <NGrid :cols="2" :x-gap="14">
                <NGi>
                  <NFormItem :label="L.cacheEnabledLabel">
                    <NSwitch
                      v-model:value="cacheEnabled"
                      @update:value="syncCacheJsonFromControls"
                    >
                      <template #checked>
                        {{ t("common.enabled") }}
                      </template>
                      <template #unchecked>
                        {{ L.cacheBypass }}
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

              <NFormItem :label="L.cachePolicyJson" path="cachePolicyJson">
                <div class="w-full flex flex-col gap-1">
                  <div class="flex justify-end">
                    <NButton
                      text
                      size="tiny"
                      type="primary"
                      @click="formatEndpointJsonField('cachePolicyJson')"
                    >
                      {{ L.formatJson }}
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
                :label="L.transportOverrideJson"
                path="transportOverrideJson"
              >
                <div class="w-full flex flex-col gap-1">
                  <div class="flex justify-end">
                    <NButton
                      text
                      size="tiny"
                      type="primary"
                      @click="formatEndpointJsonField('transportOverrideJson')"
                    >
                      {{ L.formatJson }}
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

            <NTabPane name="presets" :tab="L.tabPresets">
              <NGrid :cols="2" :x-gap="14">
                <NGi>
                  <NFormItem
                    :label="L.presetParamsJson"
                    path="presetParamsJson"
                  >
                    <div class="w-full flex flex-col gap-1">
                      <div class="flex justify-end">
                        <NButton
                          text
                          size="tiny"
                          type="primary"
                          @click="formatEndpointJsonField('presetParamsJson')"
                        >
                          {{ L.formatJson }}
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
                    :label="L.presetHeadersJson"
                    path="presetHeadersJson"
                  >
                    <div class="w-full flex flex-col gap-1">
                      <div class="flex justify-end">
                        <NButton
                          text
                          size="tiny"
                          type="primary"
                          @click="formatEndpointJsonField('presetHeadersJson')"
                        >
                          {{ L.formatJson }}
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
                    :label="L.allowedHeadersJson"
                    path="allowedHeadersJson"
                  >
                    <div class="w-full flex flex-col gap-1">
                      <div class="flex justify-end">
                        <NButton
                          text
                          size="tiny"
                          type="primary"
                          @click="formatEndpointJsonField('allowedHeadersJson')"
                        >
                          {{ L.formatJson }}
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
                    :label="L.contextBindingsJson"
                    path="contextBindingsJson"
                  >
                    <div class="w-full flex flex-col gap-1">
                      <div class="flex justify-end">
                        <NButton
                          text
                          size="tiny"
                          type="primary"
                          @click="formatEndpointJsonField('contextBindingsJson')"
                        >
                          {{ L.formatJson }}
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

            <NTabPane name="secrets" :tab="L.tabSecrets">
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
            </NTabPane>
          </NTabs>
        </NForm>
      </NSpin>

      <template #footer>
        <div class="flex justify-end gap-2">
          <NButton
            size="small"
            :disabled="saveEndpointSubmit.busy.value"
            @click="modalVisible = false"
          >
            {{ t("common.cancel") }}
          </NButton>
          <NButton
            size="small"
            type="primary"
            :loading="saveEndpointSubmit.busy.value"
            :disabled="modalLoading"
            @click="saveEndpointSubmit.submit()"
          >
            {{ isEditMode ? L.saveChanges : t("serviceCenter.createEndpoint") }}
          </NButton>
        </div>
      </template>
    </NModal>

    <!-- Interactive Proxy Debug Drawer -->
    <NDrawer v-model:show="debugDrawerVisible" :width="860" placement="right">
      <NDrawerContent
        :title="
          debugContext
            ? `${t('serviceCenter.debugDrawerTitle')} — ${debugContext.serviceCode} / ${debugContext.interfaceCode}`
            : t('serviceCenter.debugDrawerTitle')
        "
        closable
      >
        <NSpin :show="debugContextLoading">
          <div v-if="debugContext" class="flex flex-col gap-4">
            <NAlert
              v-if="debugContext.warnings.length > 0"
              type="warning"
              :title="L.debugWarningsTitle"
            >
              <ul class="m-0 pl-4 space-y-1 text-xs">
                <li v-for="(warn, idx) in debugContext.warnings" :key="idx">
                  {{ warn }}
                </li>
              </ul>
            </NAlert>

            <NDescriptions bordered :column="2" size="small" label-placement="left">
              <NDescriptionsItem :label="L.service">
                {{ debugContext.serviceName }}
                <span class="font-mono text-xs text-text-3">
                  ({{ debugContext.serviceCode }})
                </span>
              </NDescriptionsItem>
              <NDescriptionsItem :label="L.methodAndBody">
                <NTag size="small" :bordered="false" type="info" class="font-mono">
                  {{ debugContext.httpMethod }}
                </NTag>
                <span class="ml-2 text-xs text-text-3">
                  {{ debugContext.requestBodyType }}
                </span>
              </NDescriptionsItem>
              <NDescriptionsItem :label="t('serviceCenter.baseUrl')" :span="2">
                <span class="font-mono text-xs">{{ debugContext.baseUrl }}</span>
              </NDescriptionsItem>
              <NDescriptionsItem :label="L.upstreamPath" :span="2">
                <span class="font-mono text-xs">{{ debugContext.upstreamPath }}</span>
              </NDescriptionsItem>
            </NDescriptions>

            <NCard size="small" :title="L.requestConfigTitle">
              <div class="flex flex-col gap-3">
                <div class="flex flex-wrap items-center justify-between gap-2">
                  <div class="flex items-center gap-2">
                    <span class="text-xs font-medium text-text-3">
                      {{ L.invokeVia }}
                    </span>
                    <NRadioGroup v-model:value="debugInvokeMode" size="small">
                      <NRadioButton value="by-key">
                        {{ L.byKey }}
                      </NRadioButton>
                      <NRadioButton value="by-path">
                        {{ L.byPath }}
                      </NRadioButton>
                    </NRadioGroup>
                  </div>
                  <div class="flex items-center gap-2">
                    <span class="text-xs font-medium text-text-3">
                      X-Proxy-Response-Mode:
                    </span>
                    <NRadioGroup v-model:value="debugResponseMode" size="small">
                      <NRadioButton value="STANDARD">
                        STANDARD
                      </NRadioButton>
                      <NRadioButton value="RAW">
                        RAW
                      </NRadioButton>
                    </NRadioGroup>
                  </div>
                </div>

                <div
                  v-if="debugInvokeMode === 'by-path'"
                  class="flex items-center gap-2"
                >
                  <span class="text-xs text-text-3 shrink-0">
                    {{ t("serviceCenter.routePath") }}:
                  </span>
                  <NInput
                    v-model:value="debugPathInput"
                    size="small"
                    class="font-mono"
                    placeholder="/orders/123"
                  />
                </div>

                <div
                  class="px-3 py-2 rounded bg-fill border border-line font-mono text-xs break-all flex items-center justify-between gap-2"
                >
                  <span>
                    <strong>{{ debugContext.httpMethod }}</strong>
                    {{ debugComputedPath }}
                  </span>
                  <NButton
                    size="small"
                    type="primary"
                    :loading="debugInvoking"
                    @click="handleSendDebugRequest"
                  >
                    <template #icon>
                      <DynamicIcon name="i-tabler-send" :size="14" />
                    </template>
                    {{ t("serviceCenter.invokeProxy") }}
                  </NButton>
                </div>

                <NDivider class="!my-1" />

                <!-- Query Parameters -->
                <div>
                  <div class="flex items-center justify-between mb-1.5">
                    <span class="text-xs font-semibold">{{ L.queryParams }}</span>
                    <NButton
                      size="tiny"
                      dashed
                      @click="addKvRow(debugQueryRows)"
                    >
                      {{ L.addParam }}
                    </NButton>
                  </div>
                  <div
                    v-for="row in debugQueryRows"
                    :key="row.uid"
                    class="flex items-center gap-2 mb-1.5"
                  >
                    <NInput
                      v-model:value="row.key"
                      size="small"
                      class="w-200px font-mono"
                      placeholder="key"
                    />
                    <NInput
                      v-model:value="row.value"
                      size="small"
                      class="flex-1 font-mono"
                      placeholder="value"
                    />
                    <NButton
                      size="tiny"
                      quaternary
                      type="error"
                      @click="removeKvRow('query', row.uid)"
                    >
                      {{ L.removeBtn }}
                    </NButton>
                  </div>
                </div>

                <!-- Custom Headers -->
                <div>
                  <div class="flex items-center justify-between mb-1.5">
                    <span class="text-xs font-semibold">
                      {{ L.requestHeaders }}
                      <span class="font-normal text-text-3">
                        ({{ L.allowedPrefix }}:
                        {{ debugContext.allowedHeadersJson || "[]" }})
                      </span>
                    </span>
                    <NButton
                      size="tiny"
                      dashed
                      @click="addKvRow(debugHeaderRows)"
                    >
                      {{ L.addHeader }}
                    </NButton>
                  </div>
                  <div
                    v-for="row in debugHeaderRows"
                    :key="row.uid"
                    class="flex items-center gap-2 mb-1.5"
                  >
                    <NInput
                      v-model:value="row.key"
                      size="small"
                      class="w-200px font-mono"
                      placeholder="Header-Name"
                    />
                    <NInput
                      v-model:value="row.value"
                      size="small"
                      class="flex-1 font-mono"
                      placeholder="Header value"
                    />
                    <NButton
                      size="tiny"
                      quaternary
                      type="error"
                      @click="removeKvRow('header', row.uid)"
                    >
                      {{ L.removeBtn }}
                    </NButton>
                  </div>
                </div>

                <!-- Request Body -->
                <div v-if="debugMethodSupportsBody">
                  <div class="flex items-center justify-between mb-1">
                    <span class="text-xs font-semibold">{{ L.requestBody }}</span>
                    <NButton
                      text
                      size="tiny"
                      type="primary"
                      @click="formatDebugBodyJson"
                    >
                      {{ L.formatJson }}
                    </NButton>
                  </div>
                  <NInput
                    v-model:value="debugBodyText"
                    type="textarea"
                    :rows="4"
                    class="font-mono text-xs"
                    placeholder="{&quot;id&quot;: 1}"
                  />
                </div>
              </div>
            </NCard>

            <!-- Response Inspector -->
            <NCard size="small" :title="L.responseInspectorTitle">
              <div
                v-if="!debugResponse"
                class="text-xs text-text-3 py-4 text-center"
              >
                {{ L.debugEmptyHint }}
              </div>
              <div v-else class="flex flex-col gap-3">
                <NSpace :size="8" wrap>
                  <NTag
                    size="small"
                    :type="debugResponse.ok ? 'success' : 'error'"
                    :bordered="false"
                  >
                    HTTP {{ debugResponse.status }}
                  </NTag>
                  <NTag size="small" type="info" :bordered="false">
                    X-Proxy-Response-Mode: {{ debugResponse.responseMode || "-" }}
                  </NTag>
                  <NTag
                    size="small"
                    :type="debugResponse.proxyCache === 'HIT' ? 'success' : 'default'"
                    :bordered="false"
                  >
                    {{ t("serviceCenter.proxyCache") }} (X-Proxy-Cache):
                    {{ debugResponse.proxyCache || "-" }}
                  </NTag>
                  <NTag size="small" type="warning" :bordered="false">
                    {{ t("serviceCenter.upstreamStatus") }}:
                    {{ debugResponse.upstreamStatus ?? "-" }}
                  </NTag>
                  <NTag size="small" :bordered="false" class="font-mono">
                    X-Trace-Id: {{ debugResponse.traceId || "-" }}
                  </NTag>
                  <NTag size="small" :bordered="false">
                    {{ debugResponse.elapsedMs }} ms
                  </NTag>
                </NSpace>

                <NTabs
                  v-model:value="debugActiveResultTab"
                  type="line"
                  size="small"
                >
                  <NTabPane name="body" :tab="L.tabPayload">
                    <div class="flex justify-between items-center mb-1.5">
                      <span class="text-xs text-text-3 font-mono">
                        {{ debugResponse.contentType || "text/plain" }}
                      </span>
                      <NButton size="tiny" secondary @click="copyDebugBody">
                        {{ t("common.copy") }}
                      </NButton>
                    </div>
                    <pre
                      class="m-0 p-3 rounded bg-neutral-900 text-neutral-100 text-xs font-mono overflow-auto max-h-340px whitespace-pre-wrap break-all"
                    >{{ debugResponse.bodyFormatted || L.emptyBody }}</pre>
                  </NTabPane>

                  <NTabPane
                    name="headers"
                    :tab="L.tabHeaders(debugResponse.headers.length)"
                  >
                    <NDataTable
                      size="small"
                      :columns="debugHeaderColumns"
                      :data="debugResponse.headers"
                      :bordered="false"
                      :max-height="300"
                    />
                  </NTabPane>

                  <NTabPane name="context" :tab="L.tabContext">
                    <div class="grid grid-cols-1 gap-2 text-xs font-mono">
                      <div>
                        <div class="font-sans font-semibold mb-1">
                          {{ L.presetParamsTitle }}
                        </div>
                        <pre class="m-0 p-2 rounded bg-fill border border-line overflow-auto">{{ debugContext.presetParamsJson }}</pre>
                      </div>
                      <div>
                        <div class="font-sans font-semibold mb-1">
                          {{ L.presetHeadersTitle }}
                        </div>
                        <pre class="m-0 p-2 rounded bg-fill border border-line overflow-auto">{{ debugContext.presetHeadersJson }}</pre>
                      </div>
                      <div>
                        <div class="font-sans font-semibold mb-1">
                          {{ L.contextBindingsTitle }}
                        </div>
                        <pre class="m-0 p-2 rounded bg-fill border border-line overflow-auto">{{ debugContext.contextBindingsJson }}</pre>
                      </div>
                    </div>
                  </NTabPane>
                </NTabs>
              </div>
            </NCard>
          </div>
        </NSpin>
      </NDrawerContent>
    </NDrawer>
  </div>
</template>
