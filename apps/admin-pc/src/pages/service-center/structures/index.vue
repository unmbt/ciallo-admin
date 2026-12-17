<script setup lang="ts">
import { computed, h, onMounted, reactive, ref } from 'vue'
import type { VNodeChild } from 'vue'
import { useI18n } from 'vue-i18n'
import {

  NAlert,
  NButton,
  NForm,
  NFormItem,
  NGi,
  NGrid,
  NInput,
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
import type { CreateProxyStructureReq, ProxyStructureDetail, ProxyStructureItem, UpdateProxyStructureReq } from '@ciallo-admin/api-client'
import {
  formatDateTime,
  formatProblemMessage,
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
        searchPlaceholder: '搜索响应结构标题或描述',
        resultKind: '结果形态',
        kindSingle: 'SINGLE（单对象 / 单值）',
        kindList: 'LIST（列表数组）',
        kindPage: 'PAGE（分页列表 + 总数）',
        description: '描述说明',
        rev: '版本',
        pointerSlashErr: 'JSON Pointer 必须以 "/" 开头（RFC 6901，例如 /data/items）',
        mustBeJsonObject: '必须是合法的 JSON 对象',
        mustBeJsonArray: '必须是合法的 JSON 数组',
        titleRequired: '请输入结构名称',
        resultKindRequired: '请选择结果形态',
        successValuesPrefix: '成功状态值 JSON',
        requestMappingPrefix: '请求参数映射 JSON',
        invalidJsonWarn: '当前内容不是合法 JSON',
        updatedStructure: (title: string) => `已更新响应结构「${title}」`,
        createdStructure: (title: string) => `已创建响应结构「${title}」`,
        enabledStructure: (title: string) => `已启用响应结构「${title}」`,
        disabledStructure: (title: string) => `已停用响应结构「${title}」`,
        deletedStructure: (title: string) => `已删除响应结构「${title}」`,
        deleteFailed: (status: number) => `删除失败（HTTP ${status}）`,
        deleteConfirm: (title: string, rev: string) =>
          `确认删除响应结构「${title}」（rev ${rev}）吗？`,
        titlePlaceholder: '例如 标准 ERP 响应信封',
        descPlaceholder: '说明上游响应信封格式约定',
        pointerNotice:
          '指针遵循 RFC 6901 JSON Pointer 规范（如 /data、/result/records、/meta/total）。留空则直接取根节点。',
        successValuesLabel: '成功状态值 JSON（数组）',
        validJsonArray: 'JSON 数组校验通过',
        requestMappingLabel: '请求参数映射 JSON（对象）',
        validJsonObject: 'JSON 对象校验通过',
        formatJson: '格式化 JSON',
        initialStatus: '初始状态',
        saveChanges: '保存修改',
      }
    : {
        searchPlaceholder: 'Search structure title or description',
        resultKind: 'Result Kind',
        kindSingle: 'SINGLE (Single object/value)',
        kindList: 'LIST (Array of items)',
        kindPage: 'PAGE (Paginated list + total)',
        description: 'Description',
        rev: 'Rev',
        pointerSlashErr:
          'JSON Pointer must start with "/" (RFC 6901, e.g. /data/items)',
        mustBeJsonObject: 'Must be a valid JSON object',
        mustBeJsonArray: 'Must be a valid JSON array',
        titleRequired: 'Structure title is required',
        resultKindRequired: 'Result kind is required',
        successValuesPrefix: 'Success Values JSON',
        requestMappingPrefix: 'Request Mapping JSON',
        invalidJsonWarn: 'Field does not contain valid JSON',
        updatedStructure: (title: string) => `Updated structure "${title}"`,
        createdStructure: (title: string) => `Created structure "${title}"`,
        enabledStructure: (title: string) => `Enabled structure "${title}"`,
        disabledStructure: (title: string) => `Disabled structure "${title}"`,
        deletedStructure: (title: string) => `Deleted structure "${title}"`,
        deleteFailed: (status: number) => `Delete failed (HTTP ${status})`,
        deleteConfirm: (title: string, rev: string) =>
          `Delete structure "${title}" (rev ${rev})?`,
        titlePlaceholder: 'e.g. Standard ERP Envelope',
        descPlaceholder: 'Explain upstream response envelope conventions',
        pointerNotice:
          'Pointers follow RFC 6901 JSON Pointer syntax (e.g. /data, /result/records, /meta/total). Leave empty to use root payload.',
        successValuesLabel: 'Success Values JSON (Array)',
        validJsonArray: 'Valid JSON array',
        requestMappingLabel: 'Request Mapping JSON (Object)',
        validJsonObject: 'Valid JSON object',
        formatJson: 'Format JSON',
        initialStatus: 'Initial Status',
        saveChanges: 'Save Changes',
      },
)

const canUpdate = computed(() =>
  authStore.hasPerm('service-center:structure:update'),
)
const canChangeStatus = computed(() =>
  authStore.hasPerm('service-center:structure:changeStatus'),
)
const canDelete = computed(() =>
  authStore.hasPerm('service-center:structure:delete'),
)

const filters = reactive<{
  keyword: string
  status: number | null
}>({
  keyword: '',
  status: null,
})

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

const resultKindOptions = computed<SelectOption[]>(() => [
  { label: L.value.kindSingle, value: 'SINGLE' },
  { label: L.value.kindList, value: 'LIST' },
  { label: L.value.kindPage, value: 'PAGE' },
])

const rows = ref<ProxyStructureItem[]>([])
const statusTogglingId = ref<string | null>(null)

const displayedRows = computed<ProxyStructureItem[]>(() => {
  if (filters.status === null)
    return rows.value
  return rows.value.filter(item => item.status === filters.status)
})

function validateJsonPointer(raw: string): string | null {
  const trimmed = raw.trim()
  if (!trimmed)
    return null
  if (!trimmed.startsWith('/')) {
    return L.value.pointerSlashErr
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
        return L.value.mustBeJsonObject
      }
    }
    else if (!Array.isArray(parsed)) {
      return L.value.mustBeJsonArray
    }
    return null
  }
  catch (err) {
    return err instanceof Error
      ? err.message
      : 'Invalid JSON syntax'
  }
}

const listRequest = useLatestRequest(async () => {
  const res = await api.serviceCenter.structurePage({
    query: {
      pageNum: pagination.pageNum.value,
      pageSize: pagination.pageSize.value,
      keyword: filters.keyword.trim() || undefined,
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
// Create / Edit Structure Modal
// ---------------------------------------------------------------------------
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

const modalVisible = ref(false)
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

const successValuesJsonError = computed(() =>
  validateJsonKind(formModel.successValuesJson, 'array'),
)
const requestMappingJsonError = computed(() =>
  validateJsonKind(formModel.requestMappingJson, 'object'),
)

const formRules = computed<FormRules>(() => ({
  title: [
    {
      required: true,
      message: L.value.titleRequired,
      trigger: ['input', 'blur'],
    },
  ],
  resultKind: [
    {
      required: true,
      message: L.value.resultKindRequired,
      trigger: ['change', 'blur'],
    },
  ],
  dataPointer: [
    {
      validator: (_rule, value: string) => {
        const err = validateJsonPointer(value ?? '')
        return err
          ? new Error(err)
          : true
      },
      trigger: ['input', 'blur'],
    },
  ],
  totalPointer: [
    {
      validator: (_rule, value: string) => {
        const err = validateJsonPointer(value ?? '')
        return err
          ? new Error(err)
          : true
      },
      trigger: ['input', 'blur'],
    },
  ],
  statusPointer: [
    {
      validator: (_rule, value: string) => {
        const err = validateJsonPointer(value ?? '')
        return err
          ? new Error(err)
          : true
      },
      trigger: ['input', 'blur'],
    },
  ],
  messagePointer: [
    {
      validator: (_rule, value: string) => {
        const err = validateJsonPointer(value ?? '')
        return err
          ? new Error(err)
          : true
      },
      trigger: ['input', 'blur'],
    },
  ],
  successValuesJson: [
    {
      validator: (_rule, value: string) => {
        const err = validateJsonKind(value ?? '', 'array')
        return err
          ? new Error(`${L.value.successValuesPrefix}: ${err}`)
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
          ? new Error(`${L.value.requestMappingPrefix}: ${err}`)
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
    showWarningMessage(L.value.invalidJsonWarn)
  }
}

function resetForm(): void {
  formModel.title = ''
  formModel.description = ''
  formModel.resultKind = 'SINGLE'
  formModel.dataPointer = '/data'
  formModel.totalPointer = ''
  formModel.statusPointer = '/code'
  formModel.messagePointer = '/message'
  formModel.successValuesJson = '[0, 200, "0", "OK"]'
  formModel.requestMappingJson = '{}'
  formModel.status = 1
}

function openCreateModal(): void {
  editingDetail.value = null
  resetForm()
  modalVisible.value = true
}

async function openEditModal(row: ProxyStructureItem): Promise<void> {
  resetForm()
  modalVisible.value = true
  modalLoading.value = true
  try {
    const detail = await api.serviceCenter.structureGet({
      params: { id: row.id },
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
    modalVisible.value = false
  }
  finally {
    modalLoading.value = false
  }
}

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
      showSuccessMessage(L.value.updatedStructure(body.title))
    }
    else {
      const body: CreateProxyStructureReq = {
        status: formModel.status,
        ...common,
      }
      await api.serviceCenter.structureCreate({ body })
      showSuccessMessage(L.value.createdStructure(body.title))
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
  row: ProxyStructureItem,
  nextValue: boolean,
): Promise<void> {
  if (!canChangeStatus.value || statusTogglingId.value)
    return
  statusTogglingId.value = row.id
  try {
    const nextStatus = nextValue ? 1 : 0
    const updated = await api.serviceCenter.structureChangeStatus({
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
        ? L.value.enabledStructure(row.title)
        : L.value.disabledStructure(row.title),
    )
  }
  finally {
    statusTogglingId.value = null
  }
}

async function handleDeleteStructure(row: ProxyStructureItem): Promise<void> {
  if (!canDelete.value)
    return
  const res = await rawApi.invokeProxyRaw(
    `/api/v1/service-center/structures/${encodeURIComponent(row.id)}`,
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
  showSuccessMessage(L.value.deletedStructure(row.title))
  await listRequest.run()
}

const columns = computed<DataTableColumns<ProxyStructureItem>>(() => [
  {
    title: t('serviceCenter.structureName'),
    key: 'title',
    width: 210,
    ellipsis: { tooltip: true },
    render: row => h('span', { class: 'font-medium' }, row.title),
  },
  {
    title: L.value.resultKind,
    key: 'resultKind',
    width: 118,
    render: row =>
      h(
        NTag,
        {
          size: 'small',
          bordered: false,
          type:
            row.resultKind === 'PAGE'
              ? 'info'
              : row.resultKind === 'LIST'
                ? 'success'
                : 'default',
        },
        () => row.resultKind,
      ),
  },
  {
    title: L.value.description,
    key: 'description',
    minWidth: 240,
    ellipsis: { tooltip: true },
    render: row => row.description || '-',
  },
  {
    title: L.value.rev,
    key: 'revision',
    width: 74,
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
    width: 165,
    render: row => formatDateTime(row.updatedAt),
  },
  {
    title: t('common.actions'),
    key: 'actions',
    width: 150,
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
              onPositiveClick: () => void handleDeleteStructure(row),
            },
            {
              trigger: () =>
                h(
                  NButton,
                  { size: 'tiny', secondary: true, type: 'error' },
                  () => t('common.delete'),
                ),
              default: () => L.value.deleteConfirm(row.title, row.revision),
            },
          ),
        )
      }
      return h(NSpace, { size: 6 }, () => buttons)
    },
  },
])

onMounted(() => {
  void listRequest.run()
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
        v-model:value="filters.status"
        :options="statusFilterOptions"
        :placeholder="t('common.status')"
        clearable
        class="w-140px"
      />
    </QueryBar>

    <DataTable
      :title="t('serviceCenter.structuresTitle')"
      :columns="columns"
      :data="displayedRows"
      :loading="listRequest.loading.value"
      :row-key="(row: ProxyStructureItem) => row.id"
      :page-num="pagination.pageNum.value"
      :page-size="pagination.pageSize.value"
      :total-count="pagination.totalCount.value"
      :scroll-x="1060"
      @page-change="handlePageChange"
      @refresh="listRequest.run()"
    >
      <template #toolbar>
        <NButton
          v-perm="'service-center:structure:create'"
          type="primary"
          size="small"
          @click="openCreateModal"
        >
          <template #icon>
            <DynamicIcon name="i-tabler-plus" :size="15" />
          </template>
          {{ t("serviceCenter.createStructure") }}
        </NButton>
      </template>
    </DataTable>

    <!-- Create / Edit Structure Modal -->
    <NModal
      v-model:show="modalVisible"
      preset="card"
      :title="
        isEditMode
          ? `${t('serviceCenter.editStructure')}: ${editingDetail?.title} (rev ${editingDetail?.revision})`
          : t('serviceCenter.createStructure')
      "
      class="w-740px max-w-95vw"
      :mask-closable="!saveStructureSubmit.busy.value"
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
              <NFormItem :label="t('serviceCenter.structureName')" path="title">
                <NInput
                  v-model:value="formModel.title"
                  :placeholder="L.titlePlaceholder"
                />
              </NFormItem>
            </NGi>
            <NGi>
              <NFormItem :label="L.resultKind" path="resultKind">
                <NSelect
                  v-model:value="formModel.resultKind"
                  :options="resultKindOptions"
                />
              </NFormItem>
            </NGi>
          </NGrid>

          <NFormItem :label="L.description" path="description">
            <NInput
              v-model:value="formModel.description"
              type="textarea"
              :rows="2"
              :placeholder="L.descPlaceholder"
            />
          </NFormItem>

          <NAlert type="info" :show-icon="true" class="mb-3">
            {{ L.pointerNotice }}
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

          <NFormItem :label="L.successValuesLabel" path="successValuesJson">
            <div class="w-full flex flex-col gap-1">
              <div class="flex items-center justify-between">
                <span
                  v-if="successValuesJsonError"
                  class="text-xs text-red-500"
                >
                  {{ successValuesJsonError }}
                </span>
                <span v-else class="text-xs text-emerald-600">
                  {{ L.validJsonArray }}
                </span>
                <NButton
                  text
                  size="tiny"
                  type="primary"
                  @click="formatJsonField('successValuesJson')"
                >
                  {{ L.formatJson }}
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

          <NFormItem :label="L.requestMappingLabel" path="requestMappingJson">
            <div class="w-full flex flex-col gap-1">
              <div class="flex items-center justify-between">
                <span
                  v-if="requestMappingJsonError"
                  class="text-xs text-red-500"
                >
                  {{ requestMappingJsonError }}
                </span>
                <span v-else class="text-xs text-emerald-600">
                  {{ L.validJsonObject }}
                </span>
                <NButton
                  text
                  size="tiny"
                  type="primary"
                  @click="formatJsonField('requestMappingJson')"
                >
                  {{ L.formatJson }}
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
        </NForm>
      </NSpin>

      <template #footer>
        <div class="flex justify-end gap-2">
          <NButton
            size="small"
            :disabled="saveStructureSubmit.busy.value"
            @click="modalVisible = false"
          >
            {{ t("common.cancel") }}
          </NButton>
          <NButton
            size="small"
            type="primary"
            :loading="saveStructureSubmit.busy.value"
            :disabled="modalLoading"
            @click="saveStructureSubmit.submit()"
          >
            {{ isEditMode ? L.saveChanges : t("serviceCenter.createStructure") }}
          </NButton>
        </div>
      </template>
    </NModal>
  </div>
</template>
