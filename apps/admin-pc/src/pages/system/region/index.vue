<script setup lang="ts">
import { computed, h, onMounted, reactive, ref } from 'vue'
import { useI18n } from 'vue-i18n'
import {

  NAlert,
  NBreadcrumb,
  NBreadcrumbItem,
  NButton,
  NCard,
  NDataTable,
  NDrawer,
  NDrawerContent,
  NForm,
  NFormItem,
  NInput,
  NInputNumber,
  NModal,
  NPopconfirm,
  NResult,
  NSelect,
  NSpace,
  NStatistic,
  NStep,
  NSteps,
  NSwitch,
  NTabPane,
  NTabs,
  NTag,
  NUpload,
  NUploadDragger,

} from 'naive-ui'
import type { DataTableColumns, FormInst, FormRules, SelectOption, UploadCustomRequestOptions } from 'naive-ui'
import {

  extractProblemMessage,

} from '@ciallo-admin/api-client'
import type { CreateRegionReq, MoveParentReq, RegionImportDiffRow, RegionImportErrorRow, RegionImportJobView, RegionItem, RegionLookupItem, UpdateRegionReq } from '@ciallo-admin/api-client'
import { parseTotalCount } from '@web/common'
import { api, rawApi } from '@/api/client'
import { showErrorMessage, showSuccessMessage, showWarningMessage } from '@/api/ui-bridge'
import { useAuthStore } from '@/stores/auth'
import DataTable from '@/components/DataTable.vue'
import DynamicIcon from '@/components/DynamicIcon.vue'
import QueryBar from '@/components/QueryBar.vue'
import RegionCascader from '@/components/RegionCascader.vue'

interface RegionTreeRow extends RegionItem {
  isLeaf?: boolean
  children?: RegionTreeRow[]
}

const authStore = useAuthStore()
const { t, locale } = useI18n()

const L = computed(() =>
  locale.value === 'zh-CN'
    ? {
        levels: {
          1: 'L1 省级',
          2: 'L2 地市',
          3: 'L3 区县',
          4: 'L4 乡镇街道',
          5: 'L5 村社区',
        } as Record<number, string>,
        levelOptionsFull: {
          '1': 'L1 省级（6 位数字）',
          '2': 'L2 地市（6 位数字）',
          '3': 'L3 区县（6 位数字）',
          '3Direct': 'L3 区县 / 直辖区（6 位数字）',
          '4': 'L4 乡镇街道（9 位数字）',
          '5': 'L5 村社区（12 位数字）',
        },
        codeRuleHint: (digits: number, level: number) =>
          `L${level} 级别需要严格 ${digits} 位纯数字编码`,
        codeRequired: '请输入区划代码',
        codeDigitsError: (digits: number) => `必须为严格 ${digits} 位 ASCII 数字`,
        nameRequired: '请输入区划名称',
        nameMax: '最多 128 个字符',
        l5NoChildren: 'L5 村社区级行政区划不能再新增下级节点',
        searchPlaceholder: '搜索区划名称或代码',
        ancestorPlaceholder: '按上级区划子树筛选',
        allRegions: '全部行政区划',
        clearFilter: '清除筛选',
        filteredTitle: '行政区划（筛选结果）',
        lazyTreeTag: '懒加载树',
        newProvince: '新增省级区划',
        importBtn: '导入 CSV / XLSX',
        newRootTitle: '新增顶级省级区划',
        newChildTitle: (name: string) => `在「${name}」下新增子区划`,
        rootProvinceParent: '根节点（省级）',
        codePlaceholder: '例如：330100',
        namePlaceholder: '请输入区划名称',
        remarkPlaceholder: '可选备注说明',
        effectiveLabel: '生效中',
        inactiveLabel: '未生效',
        addChild: '加下级',
        moveSubtreeTitle: '迁移区划子树',
        moveAlert: '迁移行政区划会自动重算整棵子树的 sys_region_closure 闭包路径并递增区划版本号。',
        moveTargetLabel: '当前区划',
        moveParentLabel: '目标上级',
        moveParentPlaceholder: '请选择新的上级行政区划',
        moveConfirmBtn: '确认迁移',
        step1Title: '上传 CSV / XLSX',
        step1Desc: '流式解析与校验',
        step2Title: '预览差异与错误',
        step2Desc: '核对闭包变更',
        step3Title: '已发布生效',
        step3Desc: '原子提交完成',
        uploadAlert:
          '支持 UTF-8 .csv 与 DEFLATE 压缩 .xlsx 文件（列：code, name, level, parentCode, status, sortOrder, remark）。XLSX 工作表采用有界内存流式解析并内置 Zip-Bomb 防护。',
        needTemplate: '需要标准导入模板？',
        uploadingText: '正在上传并流式解析...',
        uploadPrompt: '点击或拖拽 .csv / .xlsx 文件到此处',
        uploadLimitHint: '最大 50 MiB · 先写入暂存表校验，确认后原子发布',
        jobPrefix: (id: string) => `任务 #${id}`,
        previewVer: (v: string | number) => `预览 v${v}`,
        baseRev: (r: string | number) => `基线版本 ${r}`,
        refreshStatus: '刷新状态',
        statProcessed: '已解析',
        statCreate: '新增',
        statUpdate: '更新',
        statUnchanged: '无变更',
        statErrors: '错误',
        failureAlert: (code: string) =>
          `失败编码：${code} — 请查看「校验错误」页签或修正源文件后重新上传。`,
        uploadAnother: '重新上传文件',
        cancelJobConfirm: '确定取消本次导入任务并清理暂存数据吗？',
        publishedTitle: '行政区划导入已发布生效',
        publishedDesc: (c: string | number, u: string | number, s: string | number) =>
          `本次新增 ${c} 条、更新 ${u} 条、跳过无变更 ${s} 条，并已重建闭包表。`,
        importAnother: '继续导入其他文件',
        doneBtn: '完成',
        diffAction: '变更类型',
        diffParentCode: '父级代码',
        diffChanges: '变更标记',
        diffMoved: '迁移父级',
        diffEnable: '启用',
        diffDisable: '停用',
        diffActionLabels: {
          CREATE: '新增',
          UPDATE: '更新',
          UNCHANGED: '无变更',
        } as Record<string, string>,
        errorRowNo: '行号',
        errorMessage: '校验错误信息',
        updatedMsg: (name: string) => `已更新区划「${name}」`,
        createdMsg: (name: string) => `已创建区划「${name}」`,
        toggledMsg: (name: string, enabled: boolean) =>
          `已${enabled ? '启用' : '停用'}区划「${name}」`,
        deletedMsg: (name: string) => `已删除区划「${name}」`,
        deleteFailed: (status: number) => `删除失败 (HTTP ${status})`,
        movedMsg: (name: string) => `已迁移区划「${name}」并重算闭包表`,
        parsedJobMsg: (fmt: string, id: string) => `已解析 ${fmt} 导入任务 #${id}`,
        revalidatedMsg: (v: string | number) => `已重新校验预览 (v${v})`,
        retriedMsg: (id: string) => `已重试导入任务 #${id}`,
        publishedMsg: '行政区划已发布生效，闭包表已更新',
        cancelledMsg: '导入任务已取消，暂存数据已清理',
        deleteConfirm: (name: string, ver: string) => `确定删除区划「${name}」(v${ver}) 吗？`,
      }
    : {
        levels: {
          1: 'L1 Province',
          2: 'L2 City',
          3: 'L3 County',
          4: 'L4 Town',
          5: 'L5 Village',
        } as Record<number, string>,
        levelOptionsFull: {
          '1': 'L1 Province (6 digits)',
          '2': 'L2 City (6 digits)',
          '3': 'L3 County (6 digits)',
          '3Direct': 'L3 County / Direct District (6 digits)',
          '4': 'L4 Town / Street (9 digits)',
          '5': 'L5 Village / Community (12 digits)',
        },
        codeRuleHint: (digits: number, level: number) =>
          `Exactly ${digits} ASCII digits required for level ${level}`,
        codeRequired: 'Region code is required',
        codeDigitsError: (digits: number) => `Must be exactly ${digits} ASCII digits`,
        nameRequired: 'Region name is required',
        nameMax: 'Max 128 characters',
        l5NoChildren: 'Level 5 village regions cannot have children',
        searchPlaceholder: 'Search region name or code',
        ancestorPlaceholder: 'Filter by ancestor subtree',
        allRegions: 'All Regions',
        clearFilter: 'Clear Filter',
        filteredTitle: 'Administrative Regions (Filtered)',
        lazyTreeTag: 'Lazy Tree',
        newProvince: 'New Province',
        importBtn: 'Import CSV / XLSX',
        newRootTitle: 'New Root Province',
        newChildTitle: (name: string) => `New Child Under ${name}`,
        rootProvinceParent: 'Root (Province Level)',
        codePlaceholder: 'e.g. 330100',
        namePlaceholder: 'Region name',
        remarkPlaceholder: 'Optional remark',
        effectiveLabel: 'Effective',
        inactiveLabel: 'Inactive',
        addChild: '+ Child',
        moveSubtreeTitle: 'Move Region Subtree',
        moveAlert:
          'Moving a region automatically recomputes sys_region_closure edges for its entire subtree and bumps the region revision.',
        moveTargetLabel: 'Region',
        moveParentLabel: 'New Parent',
        moveParentPlaceholder: 'Select new parent region',
        moveConfirmBtn: 'Move Subtree',
        step1Title: 'Upload CSV / XLSX',
        step1Desc: 'Stream & validate',
        step2Title: 'Preview Diff & Errors',
        step2Desc: 'Verify closure changes',
        step3Title: 'Published',
        step3Desc: 'Atomic commit',
        uploadAlert:
          'Supports UTF-8 .csv and DEFLATE-compressed .xlsx files (columns: code, name, level, parentCode, status, sortOrder, remark). XLSX sheets are streamed with bounded memory and zip-bomb protection.',
        needTemplate: 'Need a starter template?',
        uploadingText: 'Uploading & streaming parse...',
        uploadPrompt: 'Click or drag a .csv / .xlsx file here',
        uploadLimitHint: 'Max 50 MiB · Validated in staging tables before live publish',
        jobPrefix: (id: string) => `Job #${id}`,
        previewVer: (v: string | number) => `Preview v${v}`,
        baseRev: (r: string | number) => `Base Rev ${r}`,
        refreshStatus: 'Refresh Status',
        statProcessed: 'Processed',
        statCreate: 'Create',
        statUpdate: 'Update',
        statUnchanged: 'Unchanged',
        statErrors: 'Errors',
        failureAlert: (code: string) =>
          `Failure code: ${code} — inspect the Validation Errors tab or fix the source file and re-upload.`,
        uploadAnother: 'Upload Another File',
        cancelJobConfirm: 'Cancel this import job and purge staging rows?',
        publishedTitle: 'Region Import Published',
        publishedDesc: (c: string | number, u: string | number, s: string | number) =>
          `Created ${c}, updated ${u}, skipped ${s} rows and rebuilt closure table.`,
        importAnother: 'Import Another File',
        doneBtn: 'Done',
        diffAction: 'Action',
        diffParentCode: 'Parent Code',
        diffChanges: 'Changes',
        diffMoved: 'Moved',
        diffEnable: 'Enable',
        diffDisable: 'Disable',
        diffActionLabels: {
          CREATE: 'CREATE',
          UPDATE: 'UPDATE',
          UNCHANGED: 'UNCHANGED',
        } as Record<string, string>,
        errorRowNo: 'Row #',
        errorMessage: 'Validation Message',
        updatedMsg: (name: string) => `Updated region "${name}"`,
        createdMsg: (name: string) => `Created region "${name}"`,
        toggledMsg: (name: string, enabled: boolean) =>
          `${enabled ? 'Enabled' : 'Disabled'} region "${name}"`,
        deletedMsg: (name: string) => `Deleted region "${name}"`,
        deleteFailed: (status: number) => `Delete failed (HTTP ${status})`,
        movedMsg: (name: string) => `Moved region "${name}" and recomputed closure`,
        parsedJobMsg: (fmt: string, id: string) => `Parsed ${fmt} import job #${id}`,
        revalidatedMsg: (v: string | number) => `Revalidated preview (v${v})`,
        retriedMsg: (id: string) => `Retried import job #${id}`,
        publishedMsg: 'Regions published and closure table updated',
        cancelledMsg: 'Import job cancelled and staging cleaned',
        deleteConfirm: (name: string, ver: string) => `Delete region "${name}" (v${ver})?`,
      },
)

const canCreate = computed(() => authStore.hasPerm('system:region:create'))
const canUpdate = computed(() => authStore.hasPerm('system:region:update'))
const canDelete = computed(() => authStore.hasPerm('system:region:delete'))
const canToggleStatus = computed(() => authStore.hasPerm('system:region:changeStatus'))
const canMove = computed(() => authStore.hasPerm('system:region:move'))
const canImport = computed(() => authStore.hasPerm('system:region:import'))

const LEVEL_DIGITS: Record<number, number> = { 1: 6, 2: 6, 3: 6, 4: 9, 5: 12 }
const LEVEL_TONE: Record<number, 'info' | 'primary' | 'success' | 'warning' | 'default'> = {
  1: 'primary',
  2: 'info',
  3: 'success',
  4: 'warning',
  5: 'default',
}

const statusOptions = computed<SelectOption[]>(() => [
  {
    label: t('common.enabled'),
    value: 1,
  },
  {
    label: t('common.disabled'),
    value: 0,
  },
])

const levelFilterOptions = computed<SelectOption[]>(() => [
  { label: L.value.levels[1], value: 1 },
  { label: L.value.levels[2], value: 2 },
  { label: L.value.levels[3], value: 3 },
  { label: L.value.levels[4], value: 4 },
  { label: L.value.levels[5], value: 5 },
])

// ---------- Query & View State ----------
const loading = ref(false)
const query = reactive<{
  keyword: string
  status: number | null
  level: number | null
  ancestorId: string | null
}>({
  keyword: '',
  status: null,
  level: null,
  ancestorId: null,
})

const treeRows = ref<RegionTreeRow[]>([])
const pageRows = ref<RegionItem[]>([])
const pageNum = ref(1)
const pageSize = ref(20)
const totalCount = ref<string | number>('0')
const breadcrumbs = ref<RegionItem[]>([])

const isSearchMode = computed(
  () =>
    query.keyword.trim().length > 0
    || query.status !== null
    || query.level !== null
    || query.ancestorId !== null,
)

const displayedPageRows = computed<RegionItem[]>(() => {
  if (query.level === null)
    return pageRows.value
  return pageRows.value.filter(r => r.level === query.level)
})

function toTreeRow(item: RegionItem): RegionTreeRow {
  return {
    ...item,
    isLeaf: !item.hasChildren,
  }
}

async function loadTreeRoot(): Promise<void> {
  loading.value = true
  try {
    const roots = await api.systemRegion.children({
      query: { parentId: '0' },
    })
    treeRows.value = roots.map(toTreeRow)
  }
  catch {
    // error displayed by api client
  }
  finally {
    loading.value = false
  }
}

async function handleLazyLoadChildren(row: Record<string, unknown>): Promise<void> {
  const node = row as unknown as RegionTreeRow
  const children = await api.systemRegion.children({
    query: { parentId: node.id },
  })
  node.children = children.map(toTreeRow)
  node.isLeaf = children.length === 0
}

async function loadPage(): Promise<void> {
  loading.value = true
  try {
    const res = await api.systemRegion.page({
      query: {
        pageNum: pageNum.value,
        pageSize: pageSize.value,
        keyword: query.keyword.trim() || undefined,
        status: query.status ?? undefined,
        ancestorId: query.ancestorId ?? undefined,
      },
    })
    pageRows.value = res.records
    totalCount.value = res.totalCount
  }
  catch {
    // error displayed by api client
  }
  finally {
    loading.value = false
  }
}

async function refreshCurrentView(): Promise<void> {
  if (isSearchMode.value) {
    await loadPage()
  }
  else {
    await loadTreeRoot()
  }
}

async function loadAncestors(regionId: string | null): Promise<void> {
  if (!regionId || regionId === '0') {
    breadcrumbs.value = []
    return
  }
  const res = await api.safe.systemRegion.ancestors(
    {
      params: { id: regionId },
    },
    {
      meta: { silent: true },
    },
  )
  breadcrumbs.value = res.ok
    ? res.data
    : []
}

function handleSearch(): void {
  pageNum.value = 1
  void loadAncestors(query.ancestorId)
  void refreshCurrentView()
}

function handleReset(): void {
  query.keyword = ''
  query.status = null
  query.level = null
  query.ancestorId = null
  breadcrumbs.value = []
  pageNum.value = 1
  void loadTreeRoot()
}

function handleSelectCascader(item: RegionLookupItem | null): void {
  query.ancestorId = item ? item.id : null
  pageNum.value = 1
  void loadAncestors(query.ancestorId)
  void refreshCurrentView()
}

function handleBreadcrumbClick(regionId: string | null): void {
  query.ancestorId = regionId
  pageNum.value = 1
  void loadAncestors(regionId)
  void refreshCurrentView()
}

function handlePageChange(payload: { pageNum: number, pageSize: number }): void {
  pageNum.value = payload.pageNum
  pageSize.value = payload.pageSize
  void loadPage()
}

// ---------- Region Create / Edit Modal ----------
const regionFormRef = ref<FormInst | null>(null)
const regionModal = reactive<{
  show: boolean
  submitting: boolean
  editing: RegionItem | null
  parentRegion: RegionItem | null
  form: {
    parentId: string
    code: string
    name: string
    level: number
    status: number
    sortOrder: number
    remark: string
  }
}>({
  show: false,
  submitting: false,
  editing: null,
  parentRegion: null,
  form: {
    parentId: '0',
    code: '',
    name: '',
    level: 1,
    status: 1,
    sortOrder: 0,
    remark: '',
  },
})

const allowedChildLevels = computed<SelectOption[]>(() => {
  const parent = regionModal.parentRegion
  const opts = L.value.levelOptionsFull
  if (!parent) {
    return [
      { label: opts[1], value: 1 },
    ]
  }
  if (parent.level === 1) {
    return [
      { label: opts[2], value: 2 },
      { label: opts['3Direct'], value: 3 },
    ]
  }
  if (parent.level === 2) {
    return [
      { label: opts[3], value: 3 },
      { label: opts[4], value: 4 },
    ]
  }
  if (parent.level === 3) {
    return [
      { label: opts[4], value: 4 },
    ]
  }
  if (parent.level === 4) {
    return [
      { label: opts[5], value: 5 },
    ]
  }
  return []
})

const codeRuleHint = computed(() => {
  const digits = LEVEL_DIGITS[regionModal.form.level] ?? 6
  return L.value.codeRuleHint(digits, regionModal.form.level)
})

const regionFormRules = computed<FormRules>(() => ({
  code: [
    {
      required: true,
      message: L.value.codeRequired,
      trigger: ['blur', 'input'],
    },
    {
      validator: (_rule, value: string) => {
        const expected = LEVEL_DIGITS[regionModal.form.level] ?? 6
        const trimmed = (value ?? '').trim()
        if (!/^\d+$/.test(trimmed) || trimmed.length !== expected) {
          return new Error(L.value.codeDigitsError(expected))
        }
        return true
      },
      trigger: ['blur', 'input'],
    },
  ],
  name: [
    {
      required: true,
      message: L.value.nameRequired,
      trigger: ['blur', 'input'],
    },
    {
      max: 128,
      message: L.value.nameMax,
      trigger: ['blur', 'input'],
    },
  ],
}))

function openCreateRegionModal(parent: RegionItem | null): void {
  if (parent && parent.level >= 5) {
    showWarningMessage(L.value.l5NoChildren)
    return
  }
  regionModal.editing = null
  regionModal.parentRegion = parent
  const defaultLevel = parent
    ? Math.min(parent.level + 1, 5)
    : 1
  regionModal.form = {
    parentId: parent ? parent.id : '0',
    code: '',
    name: '',
    level: defaultLevel,
    status: canToggleStatus.value ? 1 : 0,
    sortOrder: 0,
    remark: '',
  }
  regionModal.show = true
}

function openEditRegionModal(row: RegionItem): void {
  regionModal.editing = row
  regionModal.parentRegion = null
  regionModal.form = {
    parentId: row.parentId,
    code: row.code,
    name: row.name,
    level: row.level,
    status: row.status,
    sortOrder: row.sortOrder,
    remark: row.remark ?? '',
  }
  regionModal.show = true
}

async function submitRegionModal(): Promise<void> {
  if (regionFormRef.value) {
    try {
      await regionFormRef.value.validate()
    }
    catch {
      return
    }
  }
  regionModal.submitting = true
  try {
    if (regionModal.editing) {
      const body: UpdateRegionReq = {
        version: regionModal.editing.version,
        name: regionModal.form.name.trim(),
        sortOrder: regionModal.form.sortOrder,
        remark: regionModal.form.remark.trim() || undefined,
      }
      await api.systemRegion.update({
        params: { id: regionModal.editing.id },
        body,
      })
      showSuccessMessage(L.value.updatedMsg(body.name))
    }
    else {
      const body: CreateRegionReq = {
        parentId: regionModal.form.parentId || '0',
        code: regionModal.form.code.trim(),
        name: regionModal.form.name.trim(),
        level: regionModal.form.level,
        status: regionModal.form.status,
        sortOrder: regionModal.form.sortOrder,
        remark: regionModal.form.remark.trim() || undefined,
      }
      await api.systemRegion.create({ body })
      showSuccessMessage(L.value.createdMsg(body.name))
    }
    regionModal.show = false
    await refreshCurrentView()
  }
  catch {
    // error displayed by api client
  }
  finally {
    regionModal.submitting = false
  }
}

async function handleToggleStatus(row: RegionItem, enabled: boolean): Promise<void> {
  try {
    await api.systemRegion.changeStatus({
      params: { id: row.id },
      body: {
        version: row.version,
        status: enabled ? 1 : 0,
      },
    })
    showSuccessMessage(L.value.toggledMsg(row.name, enabled))
    await refreshCurrentView()
  }
  catch {
    // error displayed by api client
  }
}

async function handleDeleteRegion(row: RegionItem): Promise<void> {
  const res = await rawApi.invokeProxyRaw(
    `/api/v1/system/regions/${encodeURIComponent(row.id)}`,
    {
      method: 'DELETE',
      query: { version: row.version },
    },
  )
  if (!res.ok) {
    const payload = await res.response.json().catch(() => null)
    showErrorMessage(extractProblemMessage(payload, L.value.deleteFailed(res.status)))
    return
  }
  showSuccessMessage(L.value.deletedMsg(row.name))
  await refreshCurrentView()
}

// ---------- Move Region Subtree Modal ----------
const moveModal = reactive<{
  show: boolean
  submitting: boolean
  target: RegionItem | null
  parentId: string | null
}>({
  show: false,
  submitting: false,
  target: null,
  parentId: null,
})

function openMoveModal(row: RegionItem): void {
  moveModal.target = row
  moveModal.parentId = row.parentId === '0'
    ? null
    : row.parentId
  moveModal.show = true
}

async function submitMoveModal(): Promise<void> {
  const target = moveModal.target
  if (!target)
    return
  moveModal.submitting = true
  try {
    const body: MoveParentReq = {
      version: target.version,
      parentId: moveModal.parentId ?? '0',
    }
    await api.systemRegion.move({
      params: { id: target.id },
      body,
    })
    showSuccessMessage(L.value.movedMsg(target.name))
    moveModal.show = false
    await refreshCurrentView()
  }
  catch {
    // error displayed by api client
  }
  finally {
    moveModal.submitting = false
  }
}

// ---------- Table Columns ----------
const regionColumns = computed<DataTableColumns<RegionItem>>(() => [
  {
    title: t('region.name'),
    key: 'name',
    minWidth: 200,
    render: row =>
      h(
        'button',
        {
          type: 'button',
          class:
            'bg-transparent border-0 p-0 cursor-pointer text-left font-medium hover:underline',
          onClick: () => handleBreadcrumbClick(row.id),
        },
        row.name,
      ),
  },
  {
    title: t('region.code'),
    key: 'code',
    width: 135,
    render: row => h('span', { class: 'font-mono text-sm' }, row.code),
  },
  {
    title: t('region.level'),
    key: 'level',
    width: 120,
    render: (row) => {
      const label = L.value.levels[row.level] ?? `L${row.level}`
      const tone = LEVEL_TONE[row.level] ?? 'default'
      return h(NTag, { size: 'small', bordered: false, type: tone }, {
        default: () => label,
      })
    },
  },
  {
    title: t('common.status'),
    key: 'status',
    width: 95,
    render: row =>
      canToggleStatus.value
        ? h(NSwitch, {
            size: 'small',
            value: row.status === 1,
            onUpdateValue: (val: boolean) => void handleToggleStatus(row, val),
          })
        : h(
            NTag,
            {
              size: 'small',
              bordered: false,
              type: row.status === 1
                ? 'success'
                : 'warning',
            },
            {
              default: () => (row.status === 1
                ? t('common.enabled')
                : t('common.disabled')),
            },
          ),
  },
  {
    title: t('dict.effective'),
    key: 'effective',
    width: 100,
    render: row =>
      h(
        NTag,
        {
          size: 'small',
          bordered: false,
          type: row.effective ? 'success' : 'default',
        },
        {
          default: () => (row.effective ? L.value.effectiveLabel : L.value.inactiveLabel),
        },
      ),
  },
  {
    title: t('common.sortOrder'),
    key: 'sortOrder',
    width: 70,
  },
  {
    title: t('common.remark'),
    key: 'remark',
    minWidth: 140,
    ellipsis: { tooltip: true },
    render: row => row.remark || '-',
  },
  {
    title: t('common.actions'),
    key: 'actions',
    width: 280,
    fixed: 'right',
    render: (row) => {
      const actions: Array<ReturnType<typeof h>> = []
      if (canCreate.value && row.level < 5) {
        actions.push(
          h(
            NButton,
            {
              size: 'small',
              quaternary: true,
              type: 'primary',
              onClick: () => openCreateRegionModal(row),
            },
            {
              default: () => L.value.addChild,
            },
          ),
        )
      }
      if (canUpdate.value) {
        actions.push(
          h(
            NButton,
            {
              size: 'small',
              quaternary: true,
              type: 'info',
              onClick: () => openEditRegionModal(row),
            },
            {
              default: () => t('common.edit'),
            },
          ),
        )
      }
      if (canMove.value && row.level > 1) {
        actions.push(
          h(
            NButton,
            {
              size: 'small',
              quaternary: true,
              onClick: () => openMoveModal(row),
            },
            {
              default: () => t('region.moveRegion'),
            },
          ),
        )
      }
      if (canDelete.value) {
        actions.push(
          h(
            NPopconfirm,
            {
              onPositiveClick: () => void handleDeleteRegion(row),
            },
            {
              trigger: () =>
                h(
                  NButton,
                  { size: 'small', quaternary: true, type: 'error' },
                  {
                    default: () => t('common.delete'),
                  },
                ),
              default: () => L.value.deleteConfirm(row.name, row.version),
            },
          ),
        )
      }
      return h(NSpace, { size: 4 }, {
        default: () => actions,
      })
    },
  },
])

// ---------- Streaming CSV / XLSX Import Wizard Drawer ----------
const importDrawer = reactive<{
  show: boolean
  uploading: boolean
  actionLoading: boolean
  downloadingTemplate: boolean
  job: RegionImportJobView | null
  activeTab: 'diff' | 'errors'
  diffLoading: boolean
  diffRows: RegionImportDiffRow[]
  diffPageNum: number
  diffPageSize: number
  diffTotal: string
  errorsLoading: boolean
  errorRows: RegionImportErrorRow[]
  errorsPageNum: number
  errorsPageSize: number
  errorsTotal: string
}>({
  show: false,
  uploading: false,
  actionLoading: false,
  downloadingTemplate: false,
  job: null,
  activeTab: 'diff',
  diffLoading: false,
  diffRows: [],
  diffPageNum: 1,
  diffPageSize: 10,
  diffTotal: '0',
  errorsLoading: false,
  errorRows: [],
  errorsPageNum: 1,
  errorsPageSize: 10,
  errorsTotal: '0',
})

const wizardStep = computed<number>(() => {
  if (!importDrawer.job)
    return 1
  if (importDrawer.job.state === 'SUCCESS')
    return 3
  return 2
})

const wizardStepStatus = computed<'process' | 'finish' | 'error'>(() => {
  if (!importDrawer.job)
    return 'process'
  if (importDrawer.job.state === 'FAILED')
    return 'error'
  if (importDrawer.job.state === 'SUCCESS')
    return 'finish'
  return 'process'
})

const jobStateTone = computed<'default' | 'info' | 'success' | 'warning' | 'error'>(() => {
  const st = importDrawer.job?.state ?? ''
  if (st === 'SUCCESS')
    return 'success'
  if (st === 'PREVIEW_READY')
    return 'info'
  if (st === 'FAILED')
    return 'error'
  if (st === 'CANCELLED')
    return 'warning'
  return 'default'
})

const canConfirmJob = computed(() => {
  const j = importDrawer.job
  return Boolean(j && j.state === 'PREVIEW_READY' && parseTotalCount(j.errorCount) === 0)
})

function openImportDrawer(): void {
  importDrawer.show = true
}

function resetImportWizard(): void {
  importDrawer.job = null
  importDrawer.diffRows = []
  importDrawer.diffTotal = '0'
  importDrawer.diffPageNum = 1
  importDrawer.errorRows = []
  importDrawer.errorsTotal = '0'
  importDrawer.errorsPageNum = 1
  importDrawer.activeTab = 'diff'
}

async function handleDownloadTemplate(): Promise<void> {
  importDrawer.downloadingTemplate = true
  try {
    const res = await rawApi.fetchBlob('/api/v1/system/regions/imports/template.csv')
    const url = URL.createObjectURL(res.blob)
    const link = document.createElement('a')
    link.href = url
    link.download = res.filename || 'regions.csv'
    document.body.appendChild(link)
    link.click()
    link.remove()
    URL.revokeObjectURL(url)
  }
  catch {
    // error displayed by rawApi
  }
  finally {
    importDrawer.downloadingTemplate = false
  }
}

async function loadImportDiff(): Promise<void> {
  const job = importDrawer.job
  if (!job)
    return
  importDrawer.diffLoading = true
  try {
    const page = await api.systemRegionImport.diffPage({
      params: { id: job.id },
      query: {
        pageNum: importDrawer.diffPageNum,
        pageSize: importDrawer.diffPageSize,
      },
    })
    importDrawer.diffRows = page.records
    importDrawer.diffTotal = page.totalCount
  }
  catch {
    // handled by client
  }
  finally {
    importDrawer.diffLoading = false
  }
}

async function loadImportErrors(): Promise<void> {
  const job = importDrawer.job
  if (!job)
    return
  importDrawer.errorsLoading = true
  try {
    const page = await api.systemRegionImport.errorsPage({
      params: { id: job.id },
      query: {
        pageNum: importDrawer.errorsPageNum,
        pageSize: importDrawer.errorsPageSize,
      },
    })
    importDrawer.errorRows = page.records
    importDrawer.errorsTotal = page.totalCount
  }
  catch {
    // handled by client
  }
  finally {
    importDrawer.errorsLoading = false
  }
}

async function syncImportDetails(job: RegionImportJobView): Promise<void> {
  importDrawer.job = job
  importDrawer.diffPageNum = 1
  importDrawer.errorsPageNum = 1
  importDrawer.activeTab = parseTotalCount(job.errorCount) > 0
    ? 'errors'
    : 'diff'
  await Promise.all([
    loadImportDiff(),
    loadImportErrors(),
  ])
}

async function handleUploadRequest(options: UploadCustomRequestOptions): Promise<void> {
  const rawFile = options.file.file
  if (!rawFile) {
    options.onError()
    return
  }
  importDrawer.uploading = true
  try {
    const form = new FormData()
    form.append('file', rawFile, rawFile.name)
    const job = await rawApi.uploadFile<RegionImportJobView>(
      '/api/v1/system/regions/imports',
      form,
    )
    options.onFinish()
    showSuccessMessage(L.value.parsedJobMsg(job.format, job.id))
    await syncImportDetails(job)
  }
  catch {
    options.onError()
  }
  finally {
    importDrawer.uploading = false
  }
}

async function handleRefreshImportJob(): Promise<void> {
  if (!importDrawer.job)
    return
  importDrawer.actionLoading = true
  try {
    const fresh = await api.systemRegionImport.get({
      params: { id: importDrawer.job.id },
    })
    await syncImportDetails(fresh)
  }
  catch {
    // handled by client
  }
  finally {
    importDrawer.actionLoading = false
  }
}

async function handleRevalidateImport(): Promise<void> {
  if (!importDrawer.job)
    return
  importDrawer.actionLoading = true
  try {
    const fresh = await api.systemRegionImport.revalidate({
      params: { id: importDrawer.job.id },
    })
    showSuccessMessage(L.value.revalidatedMsg(fresh.previewVersion))
    await syncImportDetails(fresh)
  }
  catch {
    // handled by client
  }
  finally {
    importDrawer.actionLoading = false
  }
}

async function handleRetryImport(): Promise<void> {
  if (!importDrawer.job)
    return
  importDrawer.actionLoading = true
  try {
    const fresh = await api.systemRegionImport.retry({
      params: { id: importDrawer.job.id },
    })
    showSuccessMessage(L.value.retriedMsg(fresh.id))
    await syncImportDetails(fresh)
  }
  catch {
    // handled by client
  }
  finally {
    importDrawer.actionLoading = false
  }
}

async function handleConfirmImport(): Promise<void> {
  const job = importDrawer.job
  if (!job)
    return
  importDrawer.actionLoading = true
  try {
    const done = await api.systemRegionImport.confirm({
      params: { id: job.id },
      body: { previewVersion: job.previewVersion },
    })
    importDrawer.job = done
    showSuccessMessage(L.value.publishedMsg)
    await refreshCurrentView()
  }
  catch {
    // handled by client (e.g. 409 VERSION_CONFLICT suggests revalidate)
  }
  finally {
    importDrawer.actionLoading = false
  }
}

async function handleCancelImport(): Promise<void> {
  const job = importDrawer.job
  if (!job)
    return
  importDrawer.actionLoading = true
  try {
    const cancelled = await api.systemRegionImport.cancel({
      params: { id: job.id },
    })
    importDrawer.job = cancelled
    importDrawer.diffRows = []
    importDrawer.errorRows = []
    showSuccessMessage(L.value.cancelledMsg)
  }
  catch {
    // handled by client
  }
  finally {
    importDrawer.actionLoading = false
  }
}

const diffColumns = computed<DataTableColumns<RegionImportDiffRow>>(() => [
  {
    title: L.value.diffAction,
    key: 'action',
    width: 110,
    render: (row) => {
      const tone
        = row.action === 'CREATE'
          ? 'success'
          : row.action === 'UPDATE'
            ? 'info'
            : 'default'
      return h(
        NTag,
        { size: 'small', bordered: false, type: tone },
        {
          default: () => L.value.diffActionLabels[row.action] ?? row.action,
        },
      )
    },
  },
  {
    title: t('region.code'),
    key: 'code',
    width: 125,
    render: row => h('span', { class: 'font-mono text-sm' }, row.code),
  },
  {
    title: t('region.name'),
    key: 'name',
    minWidth: 160,
    render: row =>
      row.beforeName && row.beforeName !== row.name
        ? h('span', [
            h('span', { class: 'line-through opacity-50 mr-1.5' }, row.beforeName),
            h('span', { class: 'font-medium' }, row.name),
          ])
        : h('span', row.name),
  },
  {
    title: t('region.level'),
    key: 'level',
    width: 70,
    render: row => `L${row.level}`,
  },
  {
    title: L.value.diffParentCode,
    key: 'parentCode',
    width: 115,
    render: row => row.parentCode || '-',
  },
  {
    title: L.value.diffChanges,
    key: 'flags',
    width: 150,
    render: (row) => {
      const tags: Array<ReturnType<typeof h>> = []
      if (row.moved) {
        tags.push(
          h(
            NTag,
            { size: 'small', bordered: false, type: 'warning' },
            {
              default: () => L.value.diffMoved,
            },
          ),
        )
      }
      if (row.statusChanged) {
        tags.push(
          h(
            NTag,
            { size: 'small', bordered: false, type: 'info' },
            {
              default: () => (row.status === 1
                ? L.value.diffEnable
                : L.value.diffDisable),
            },
          ),
        )
      }
      return tags.length > 0
        ? h(NSpace, { size: 4 }, {
            default: () => tags,
          })
        : '-'
    },
  },
])

const errorColumns = computed<DataTableColumns<RegionImportErrorRow>>(() => [
  {
    title: L.value.errorRowNo,
    key: 'rowNo',
    width: 90,
    render: row => h('span', { class: 'font-mono' }, `#${row.rowNo}`),
  },
  {
    title: L.value.errorMessage,
    key: 'message',
  },
])

onMounted(() => {
  void loadTreeRoot()
})
</script>

<template>
  <div class="flex flex-col gap-4">
    <!-- Filter & Cascader Quick Jump -->
    <QueryBar :loading="loading" @search="handleSearch" @reset="handleReset">
      <div class="w-56">
        <NInput
          v-model:value="query.keyword"
          clearable
          :placeholder="L.searchPlaceholder"
        />
      </div>
      <div class="w-40">
        <NSelect
          v-model:value="query.level"
          clearable
          :placeholder="t('region.level')"
          :options="levelFilterOptions"
        />
      </div>
      <div class="w-36">
        <NSelect
          v-model:value="query.status"
          clearable
          :placeholder="t('common.status')"
          :options="statusOptions"
        />
      </div>
      <div class="w-64">
        <RegionCascader
          :value="query.ancestorId"
          :placeholder="L.ancestorPlaceholder"
          @select="handleSelectCascader"
        />
      </div>
    </QueryBar>

    <!-- Ancestor Breadcrumb Bar -->
    <NCard
      v-if="breadcrumbs.length > 0"
      :bordered="false"
      class="shadow-sm"
      content-style="padding: 10px 16px;"
    >
      <div class="flex items-center justify-between gap-2">
        <NBreadcrumb>
          <NBreadcrumbItem @click="handleBreadcrumbClick(null)">
            {{ L.allRegions }}
          </NBreadcrumbItem>
          <NBreadcrumbItem
            v-for="crumb in breadcrumbs"
            :key="crumb.id"
            @click="handleBreadcrumbClick(crumb.id)"
          >
            {{ crumb.name }} ({{ crumb.code }})
          </NBreadcrumbItem>
        </NBreadcrumb>
        <NButton size="small" quaternary @click="handleBreadcrumbClick(null)">
          {{ L.clearFilter }}
        </NButton>
      </div>
    </NCard>

    <!-- Search / Paginated Mode -->
    <DataTable
      v-if="isSearchMode"
      :title="L.filteredTitle"
      :columns="regionColumns"
      :data="displayedPageRows"
      :loading="loading"
      :row-key="(row: RegionItem) => row.id"
      :page-num="pageNum"
      :page-size="pageSize"
      :total-count="totalCount"
      :scroll-x="1080"
      @page-change="handlePageChange"
      @refresh="refreshCurrentView"
    >
      <template #toolbar>
        <NButton
          v-if="canCreate"
          type="primary"
          size="small"
          @click="openCreateRegionModal(null)"
        >
          <template #icon>
            <DynamicIcon name="i-tabler-plus" :size="15" />
          </template>
          {{ L.newProvince }}
        </NButton>
        <NButton
          v-if="canImport"
          size="small"
          secondary
          type="info"
          @click="openImportDrawer"
        >
          <template #icon>
            <DynamicIcon name="i-tabler-upload" :size="15" />
          </template>
          {{ L.importBtn }}
        </NButton>
      </template>
    </DataTable>

    <!-- Lazy Expandable Tree Mode -->
    <NCard v-else :bordered="false" class="shadow-sm" content-style="padding: 16px;">
      <div class="flex flex-wrap items-center justify-between gap-3 mb-4">
        <div class="flex items-center gap-2">
          <DynamicIcon name="i-tabler-map-pin" :size="18" />
          <span class="text-base font-semibold">{{ t("region.title") }}</span>
          <NTag size="small" :bordered="false" round>
            {{ L.lazyTreeTag }}
          </NTag>
        </div>
        <NSpace :size="8">
          <NButton
            v-if="canCreate"
            type="primary"
            size="small"
            @click="openCreateRegionModal(null)"
          >
            <template #icon>
              <DynamicIcon name="i-tabler-plus" :size="15" />
            </template>
            {{ L.newProvince }}
          </NButton>
          <NButton
            v-if="canImport"
            size="small"
            secondary
            type="info"
            @click="openImportDrawer"
          >
            <template #icon>
              <DynamicIcon name="i-tabler-upload" :size="15" />
            </template>
            {{ L.importBtn }}
          </NButton>
          <NButton quaternary circle size="small" @click="loadTreeRoot">
            <template #icon>
              <DynamicIcon name="i-tabler-refresh" :size="16" />
            </template>
          </NButton>
        </NSpace>
      </div>

      <NDataTable
        :columns="regionColumns"
        :data="treeRows"
        :loading="loading"
        :row-key="(row: RegionItem) => row.id"
        :on-load="handleLazyLoadChildren"
        :scroll-x="1080"
        :bordered="false"
        striped
      />
    </NCard>

    <!-- Modal: Create / Edit Region -->
    <NModal
      v-model:show="regionModal.show"
      preset="card"
      style="width: 520px; max-width: 95vw;"
      :title="
        regionModal.editing
          ? `${t('region.editRegion')} (v${regionModal.editing.version})`
          : regionModal.parentRegion
            ? L.newChildTitle(regionModal.parentRegion.name)
            : L.newRootTitle
      "
    >
      <NForm
        ref="regionFormRef"
        :model="regionModal.form"
        :rules="regionFormRules"
        label-placement="left"
        label-width="110"
      >
        <NFormItem v-if="!regionModal.editing" :label="t('region.parentRegion')">
          <span>
            {{
              regionModal.parentRegion
                ? `${regionModal.parentRegion.name} (${regionModal.parentRegion.code})`
                : L.rootProvinceParent
            }}
          </span>
        </NFormItem>
        <NFormItem v-if="!regionModal.editing" :label="t('region.level')" path="level">
          <NSelect
            v-model:value="regionModal.form.level"
            :options="allowedChildLevels"
          />
        </NFormItem>
        <NFormItem
          :label="t('region.code')"
          path="code"
          :feedback="regionModal.editing ? undefined : codeRuleHint"
        >
          <NInput
            v-model:value="regionModal.form.code"
            :disabled="Boolean(regionModal.editing)"
            :placeholder="L.codePlaceholder"
          />
        </NFormItem>
        <NFormItem :label="t('region.name')" path="name">
          <NInput v-model:value="regionModal.form.name" :placeholder="L.namePlaceholder" />
        </NFormItem>
        <NFormItem v-if="!regionModal.editing" :label="t('common.status')" path="status">
          <NSwitch
            :value="regionModal.form.status === 1"
            :disabled="!canToggleStatus"
            @update:value="(v: boolean) => (regionModal.form.status = v ? 1 : 0)"
          >
            <template #checked>
              {{ t("common.enabled") }}
            </template>
            <template #unchecked>
              {{ t("common.disabled") }}
            </template>
          </NSwitch>
        </NFormItem>
        <NFormItem :label="t('common.sortOrder')" path="sortOrder">
          <NInputNumber v-model:value="regionModal.form.sortOrder" :min="0" class="w-full" />
        </NFormItem>
        <NFormItem :label="t('common.remark')" path="remark">
          <NInput
            v-model:value="regionModal.form.remark"
            type="textarea"
            :autosize="{ minRows: 2, maxRows: 4 }"
            :placeholder="L.remarkPlaceholder"
          />
        </NFormItem>
      </NForm>
      <template #footer>
        <div class="flex justify-end gap-2">
          <NButton size="small" @click="regionModal.show = false">
            {{ t("common.cancel") }}
          </NButton>
          <NButton
            type="primary"
            size="small"
            :loading="regionModal.submitting"
            @click="submitRegionModal"
          >
            {{ t("common.save") }}
          </NButton>
        </div>
      </template>
    </NModal>

    <!-- Modal: Move Region Subtree -->
    <NModal
      v-model:show="moveModal.show"
      preset="card"
      style="width: 480px; max-width: 95vw;"
      :title="L.moveSubtreeTitle"
    >
      <NAlert type="info" :bordered="false" class="mb-4">
        {{ L.moveAlert }}
      </NAlert>
      <NForm label-placement="left" label-width="110">
        <NFormItem :label="L.moveTargetLabel">
          <span class="font-medium">
            {{ moveModal.target?.name }} ({{ moveModal.target?.code }})
          </span>
        </NFormItem>
        <NFormItem :label="L.moveParentLabel">
          <RegionCascader
            :value="moveModal.parentId"
            :max-level="Math.max(1, (moveModal.target?.level ?? 2) - 1)"
            :placeholder="L.moveParentPlaceholder"
            @update:value="(v: string | null) => (moveModal.parentId = v)"
          />
        </NFormItem>
      </NForm>
      <template #footer>
        <div class="flex justify-end gap-2">
          <NButton size="small" @click="moveModal.show = false">
            {{ t("common.cancel") }}
          </NButton>
          <NButton
            type="primary"
            size="small"
            :loading="moveModal.submitting"
            @click="submitMoveModal"
          >
            {{ L.moveConfirmBtn }}
          </NButton>
        </div>
      </template>
    </NModal>

    <!-- Drawer: Streaming CSV / XLSX Import Wizard -->
    <NDrawer v-model:show="importDrawer.show" :width="840" placement="right">
      <NDrawerContent :title="t('region.importWizard')" closable>
        <NSteps :current="wizardStep" :status="wizardStepStatus" size="small" class="mb-6">
          <NStep :title="L.step1Title" :description="L.step1Desc" />
          <NStep :title="L.step2Title" :description="L.step2Desc" />
          <NStep :title="L.step3Title" :description="L.step3Desc" />
        </NSteps>

        <!-- Step 1: Upload -->
        <div v-if="wizardStep === 1" class="flex flex-col gap-4">
          <NAlert type="info" :bordered="false">
            {{ L.uploadAlert }}
          </NAlert>

          <div class="flex items-center justify-between">
            <span class="text-sm font-medium">{{ L.needTemplate }}</span>
            <NButton
              size="small"
              secondary
              :loading="importDrawer.downloadingTemplate"
              @click="handleDownloadTemplate"
            >
              {{ t("region.downloadTemplate") }}
            </NButton>
          </div>

          <NUpload
            accept=".csv,.xlsx,text/csv,application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
            :max="1"
            :show-file-list="false"
            :disabled="importDrawer.uploading"
            :custom-request="handleUploadRequest"
          >
            <NUploadDragger>
              <div class="py-6 flex flex-col items-center gap-2">
                <DynamicIcon name="i-tabler-upload" :size="32" />
                <div class="text-base font-medium">
                  {{ importDrawer.uploading ? L.uploadingText : L.uploadPrompt }}
                </div>
                <div class="text-sm opacity-60">
                  {{ L.uploadLimitHint }}
                </div>
              </div>
            </NUploadDragger>
          </NUpload>
        </div>

        <!-- Step 2: Preview Diff & Errors -->
        <div v-else-if="wizardStep === 2 && importDrawer.job" class="flex flex-col gap-4">
          <NCard size="small" :bordered="true">
            <div class="flex flex-wrap items-center justify-between gap-2 mb-3">
              <div class="flex items-center gap-2">
                <span class="font-semibold">{{ L.jobPrefix(importDrawer.job.id) }}</span>
                <NTag size="small" :bordered="false" :type="jobStateTone">
                  {{ importDrawer.job.state }}
                </NTag>
                <NTag size="small" :bordered="false">
                  {{ importDrawer.job.format }}
                </NTag>
                <NTag size="small" :bordered="false">
                  {{ L.previewVer(importDrawer.job.previewVersion) }}
                </NTag>
                <NTag v-if="importDrawer.job.baseRevision" size="small" :bordered="false">
                  {{ L.baseRev(importDrawer.job.baseRevision) }}
                </NTag>
              </div>
              <NButton
                size="small"
                quaternary
                :loading="importDrawer.actionLoading"
                @click="handleRefreshImportJob"
              >
                {{ L.refreshStatus }}
              </NButton>
            </div>

            <div class="grid grid-cols-2 sm:grid-cols-5 gap-3">
              <NStatistic :label="L.statProcessed" :value="parseTotalCount(importDrawer.job.processed)" />
              <NStatistic :label="L.statCreate" :value="parseTotalCount(importDrawer.job.createdCount)" />
              <NStatistic :label="L.statUpdate" :value="parseTotalCount(importDrawer.job.updatedCount)" />
              <NStatistic :label="L.statUnchanged" :value="parseTotalCount(importDrawer.job.skippedCount)" />
              <NStatistic :label="L.statErrors" :value="parseTotalCount(importDrawer.job.errorCount)" />
            </div>

            <NAlert
              v-if="importDrawer.job.failureCode"
              type="error"
              :bordered="false"
              class="mt-3"
            >
              {{ L.failureAlert(importDrawer.job.failureCode) }}
            </NAlert>
          </NCard>

          <NTabs v-model:value="importDrawer.activeTab" type="line">
            <NTabPane
              name="diff"
              :tab="`${t('region.diffPreview')} (${parseTotalCount(importDrawer.diffTotal)})`"
            >
              <NDataTable
                remote
                size="small"
                :columns="diffColumns"
                :data="importDrawer.diffRows"
                :loading="importDrawer.diffLoading"
                :row-key="(r: RegionImportDiffRow) => r.nodeId"
                :pagination="{
                  page: importDrawer.diffPageNum,
                  pageSize: importDrawer.diffPageSize,
                  itemCount: parseTotalCount(importDrawer.diffTotal),
                  onUpdatePage: (p: number) => {
                    importDrawer.diffPageNum = p;
                    void loadImportDiff();
                  },
                }"
              />
            </NTabPane>

            <NTabPane
              name="errors"
              :tab="`${t('region.validationErrors')} (${parseTotalCount(importDrawer.errorsTotal)})`"
            >
              <NDataTable
                remote
                size="small"
                :columns="errorColumns"
                :data="importDrawer.errorRows"
                :loading="importDrawer.errorsLoading"
                :row-key="(r: RegionImportErrorRow) => r.rowNo"
                :pagination="{
                  page: importDrawer.errorsPageNum,
                  pageSize: importDrawer.errorsPageSize,
                  itemCount: parseTotalCount(importDrawer.errorsTotal),
                  onUpdatePage: (p: number) => {
                    importDrawer.errorsPageNum = p;
                    void loadImportErrors();
                  },
                }"
              />
            </NTabPane>
          </NTabs>

          <div class="flex flex-wrap items-center justify-between gap-2 pt-2">
            <NSpace :size="8">
              <NButton size="small" @click="resetImportWizard">
                {{ L.uploadAnother }}
              </NButton>
              <NPopconfirm
                v-if="importDrawer.job.state !== 'CANCELLED'"
                @positive-click="handleCancelImport"
              >
                <template #trigger>
                  <NButton
                    size="small"
                    secondary
                    type="error"
                    :loading="importDrawer.actionLoading"
                  >
                    {{ t("region.cancelImport") }}
                  </NButton>
                </template>
                {{ L.cancelJobConfirm }}
              </NPopconfirm>
            </NSpace>

            <NSpace :size="8">
              <NButton
                v-if="importDrawer.job.state === 'FAILED'"
                size="small"
                secondary
                type="warning"
                :loading="importDrawer.actionLoading"
                @click="handleRetryImport"
              >
                {{ t("region.retry") }}
              </NButton>
              <NButton
                v-if="importDrawer.job.state !== 'CANCELLED'"
                size="small"
                secondary
                :loading="importDrawer.actionLoading"
                @click="handleRevalidateImport"
              >
                {{ t("region.revalidate") }}
              </NButton>
              <NButton
                type="primary"
                size="small"
                :disabled="!canConfirmJob"
                :loading="importDrawer.actionLoading"
                @click="handleConfirmImport"
              >
                {{ t("region.confirmPublish") }}
              </NButton>
            </NSpace>
          </div>
        </div>

        <!-- Step 3: Published -->
        <div v-else-if="wizardStep === 3 && importDrawer.job" class="py-6">
          <NResult
            status="success"
            :title="L.publishedTitle"
            :description="
              L.publishedDesc(
                importDrawer.job.createdCount,
                importDrawer.job.updatedCount,
                importDrawer.job.skippedCount,
              )
            "
          >
            <template #footer>
              <NSpace justify="center">
                <NButton size="small" @click="resetImportWizard">
                  {{ L.importAnother }}
                </NButton>
                <NButton type="primary" size="small" @click="importDrawer.show = false">
                  {{ L.doneBtn }}
                </NButton>
              </NSpace>
            </template>
          </NResult>
        </div>
      </NDrawerContent>
    </NDrawer>
  </div>
</template>
