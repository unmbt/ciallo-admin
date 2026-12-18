<script setup lang="ts">
import type { DataTableColumns, FormInst, FormRules, SelectOption, TreeOption, TreeSelectOption } from 'naive-ui'
import {

  extractProblemMessage,

} from '@ciallo-admin/api-client'
import type { CreateDictItemReq, CreateDictTypeReq, DictItemResp, DictTypeItem, MoveParentReq, UpdateDictItemReq, UpdateDictTypeReq } from '@ciallo-admin/api-client'
import { listToTree, parseTotalCount } from '@web/common'
import { api, rawApi } from '@/api/client'
import { showErrorMessage, showSuccessMessage } from '@/api/ui-bridge'
import { useAuthStore } from '@/stores/auth'
import { useDictStore } from '@/stores/dict'

interface DictTypeTreeNode extends DictTypeItem {
  children?: DictTypeTreeNode[]
}

interface DictItemTreeNode extends DictItemResp {
  children?: DictItemTreeNode[]
}

const authStore = useAuthStore()
const dictStore = useDictStore()
const { t, locale } = useI18n()

const L = computed(() =>
  locale.value === 'zh-CN'
    ? {
        rootParent: '根节点（顶级）',
        filterTypePlaceholder: '按名称或编码筛选...',
        noTypes: '暂无字典类型',
        disabledBanner: '当前字典类型已停用，其所有字典项在查询接口中均视为「未生效」。',
        inactive: '未生效',
        effectiveLabel: '生效中',
        searchItemsPlaceholder: '搜索字典项标签或值',
        hierarchicalItemsTitle: '树形字典项',
        newRootItem: '新增根节点',
        addChild: '加子项',
        parentType: '上级类型',
        parentItem: '上级字典项',
        codeRequired: '请输入字典编码',
        codeMax: '最多 64 个字符',
        nameRequired: '请输入字典名称',
        nameMax: '最多 128 个字符',
        structureRequired: '请选择结构模式',
        itemValueRequired: '请输入字典值',
        itemLabelRequired: '请输入显示标签',
        codePlaceholder: '例如：sys_order_status',
        namePlaceholder: '请输入字典名称',
        valuePlaceholder: '稳定的存储值',
        labelPlaceholder: '人类可读的显示标签',
        remarkPlaceholder: '可选说明备注',
        moveItemTitle: '调整字典项父级',
        moveItemTarget: '当前字典项',
        moveItemNewParent: '目标父级',
        moveBtn: '确认调整',
        deleteFailed: (status: number) => `删除失败 (HTTP ${status})`,
        updatedTypeMsg: (name: string) => `已更新字典类型「${name}」`,
        createdTypeMsg: (name: string) => `已创建字典类型「${name}」`,
        toggledTypeMsg: (name: string, enabled: boolean) =>
          `已${enabled ? '启用' : '停用'}字典类型「${name}」`,
        deletedTypeMsg: (name: string) => `已删除字典类型「${name}」`,
        updatedItemMsg: (name: string) => `已更新字典项「${name}」`,
        createdItemMsg: (name: string) => `已创建字典项「${name}」`,
        toggledItemMsg: (name: string, enabled: boolean) =>
          `已${enabled ? '启用' : '停用'}字典项「${name}」`,
        deletedItemMsg: (name: string) => `已删除字典项「${name}」`,
        movedItemMsg: (name: string) => `已移动字典项「${name}」`,
        deleteTypeConfirm: (name: string, ver: string) =>
          `确定删除字典类型「${name}」(v${ver}) 吗？`,
        deleteItemConfirm: (name: string, ver: string) =>
          `确定删除字典项「${name}」(v${ver}) 吗？`,
      }
    : {
        rootParent: 'Root (Top-level)',
        filterTypePlaceholder: 'Filter by name or code...',
        noTypes: 'No dictionary types',
        disabledBanner:
          'This dictionary type is disabled; all child items currently evaluate to Inactive in lookup endpoints.',
        inactive: 'Inactive',
        effectiveLabel: 'Effective',
        searchItemsPlaceholder: 'Search item label or value',
        hierarchicalItemsTitle: 'Hierarchical Dictionary Items',
        newRootItem: 'New Root Item',
        addChild: '+ Child',
        parentType: 'Parent Type',
        parentItem: 'Parent Item',
        codeRequired: 'Dictionary code is required',
        codeMax: 'Max 64 characters',
        nameRequired: 'Dictionary name is required',
        nameMax: 'Max 128 characters',
        structureRequired: 'Structure is required',
        itemValueRequired: 'Item value is required',
        itemLabelRequired: 'Display label is required',
        codePlaceholder: 'e.g. sys_order_status',
        namePlaceholder: 'Display name',
        valuePlaceholder: 'Stable stored value',
        labelPlaceholder: 'Human-readable label',
        remarkPlaceholder: 'Optional description',
        moveItemTitle: 'Move Dictionary Item',
        moveItemTarget: 'Item',
        moveItemNewParent: 'New Parent',
        moveBtn: 'Move',
        deleteFailed: (status: number) => `Delete failed (HTTP ${status})`,
        updatedTypeMsg: (name: string) => `Updated dictionary type "${name}"`,
        createdTypeMsg: (name: string) => `Created dictionary type "${name}"`,
        toggledTypeMsg: (name: string, enabled: boolean) =>
          `${enabled ? 'Enabled' : 'Disabled'} dictionary type "${name}"`,
        deletedTypeMsg: (name: string) => `Deleted dictionary type "${name}"`,
        updatedItemMsg: (name: string) => `Updated item "${name}"`,
        createdItemMsg: (name: string) => `Created item "${name}"`,
        toggledItemMsg: (name: string, enabled: boolean) =>
          `${enabled ? 'Enabled' : 'Disabled'} item "${name}"`,
        deletedItemMsg: (name: string) => `Deleted item "${name}"`,
        movedItemMsg: (name: string) => `Moved "${name}"`,
        deleteTypeConfirm: (name: string, ver: string) =>
          `Delete "${name}" (v${ver})?`,
        deleteItemConfirm: (name: string, ver: string) =>
          `Delete item "${name}" (v${ver})?`,
      },
)

const canCreateType = computed(() => authStore.hasPerm('system:dict-type:create'))
const canUpdateType = computed(() => authStore.hasPerm('system:dict-type:update'))
const canDeleteType = computed(() => authStore.hasPerm('system:dict-type:delete'))
const canToggleTypeStatus = computed(() => authStore.hasPerm('system:dict-type:changeStatus'))

const canQueryItem = computed(() => authStore.hasPerm('system:dict-item:query'))
const canCreateItem = computed(() => authStore.hasPerm('system:dict-item:create'))
const canUpdateItem = computed(() => authStore.hasPerm('system:dict-item:update'))
const canDeleteItem = computed(() => authStore.hasPerm('system:dict-item:delete'))
const canToggleItemStatus = computed(() => authStore.hasPerm('system:dict-item:changeStatus'))
const canMoveItem = computed(() => authStore.hasPerm('system:dict-item:move'))

// ---------- Left Pane: Dict Types ----------
const typesLoading = ref(false)
const allTypes = ref<DictTypeItem[]>([])
const selectedTypeId = ref<string | null>(null)
const typeFilter = reactive<{
  keyword: string
  status: number | null
  structure: string | null
}>({
  keyword: '',
  status: null,
  structure: null,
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

const structureFilterOptions = computed<SelectOption[]>(() => [
  {
    label: t('dict.structureFlat'),
    value: 'FLAT',
  },
  {
    label: t('dict.structureTree'),
    value: 'TREE',
  },
])

function structureLabel(structure: string): string {
  return structure === 'TREE'
    ? t('dict.structureTree')
    : t('dict.structureFlat')
}

const selectedType = computed<DictTypeItem | null>(() => {
  if (!selectedTypeId.value)
    return null
  return allTypes.value.find(item => item.id === selectedTypeId.value) ?? null
})

const filteredTypes = computed<DictTypeItem[]>(() => {
  const kw = typeFilter.keyword.trim().toLowerCase()
  return allTypes.value.filter((item) => {
    if (typeFilter.status !== null && item.status !== typeFilter.status)
      return false
    if (typeFilter.structure !== null && item.structure !== typeFilter.structure)
      return false
    if (kw && !item.name.toLowerCase().includes(kw) && !item.code.toLowerCase().includes(kw)) {
      return false
    }
    return true
  })
})

function toDictTypeTreeOption(node: DictTypeTreeNode): TreeOption {
  const children = node.children?.map(toDictTypeTreeOption)
  return {
    key: node.id,
    label: node.name,
    raw: node,
    children: children && children.length > 0
      ? children
      : undefined,
  }
}

const typeTreeOptions = computed<TreeOption[]>(() => {
  const kw = typeFilter.keyword.trim()
  if (kw || typeFilter.status !== null || typeFilter.structure !== null) {
    return filteredTypes.value.map(item => ({
      key: item.id,
      label: item.name,
      raw: item,
    }))
  }
  const tree = listToTree(allTypes.value, {
    sortBy: (a, b) => a.sortOrder - b.sortOrder,
  }) as unknown as DictTypeTreeNode[]
  return tree.map(toDictTypeTreeOption)
})

function toParentTypeSelectOption(
  node: DictTypeTreeNode,
  excludeId: string | null,
): TreeSelectOption | null {
  if (excludeId && node.id === excludeId)
    return null
  const children = (node.children ?? [])
    .map(child => toParentTypeSelectOption(child, excludeId))
    .filter((c): c is TreeSelectOption => c !== null)
  return {
    key: node.id,
    label: `${node.name} (${node.code})`,
    children: children.length > 0
      ? children
      : undefined,
  }
}

async function loadTypes(): Promise<void> {
  typesLoading.value = true
  try {
    const list = await api.systemDictType.list()
    allTypes.value = list
    if (selectedTypeId.value && !list.some(item => item.id === selectedTypeId.value)) {
      selectedTypeId.value = list[0]?.id ?? null
    }
    else if (!selectedTypeId.value && list.length > 0) {
      selectedTypeId.value = list[0].id
    }
  }
  catch {
    // handled by global client error bridge
  }
  finally {
    typesLoading.value = false
  }
}

function handleSelectType(keys: Array<string | number>): void {
  const next = keys[0]
  if (next !== undefined && next !== null) {
    selectedTypeId.value = String(next)
  }
}

function renderTypeLabel({ option }: { option: TreeOption }): ReturnType<typeof h> {
  const item = option.raw as DictTypeItem | undefined
  if (!item)
    return h('span', String(option.label ?? ''))
  return h('div', { class: 'flex items-center justify-between gap-2 py-0.5 min-w-0 w-full' }, [
    h('div', { class: 'min-w-0 flex-1' }, [
      h('div', { class: 'flex items-center gap-1.5' }, [
        h('span', { class: 'font-medium truncate' }, item.name),
        h(
          NTag,
          {
            size: 'small',
            bordered: false,
            type: item.structure === 'TREE'
              ? 'info'
              : 'default',
          },
          {
            default: () => structureLabel(item.structure),
          },
        ),
        item.status === 0
          ? h(
              NTag,
              { size: 'small', bordered: false, type: 'warning' },
              {
                default: () => t('common.disabled'),
              },
            )
          : null,
      ]),
      h('div', { class: 'text-sm opacity-60 font-mono truncate' }, item.code),
    ]),
  ])
}

// ---------- Dict Type Create / Edit Modal ----------
const typeFormRef = ref<FormInst | null>(null)
const typeModal = reactive<{
  show: boolean
  submitting: boolean
  editing: DictTypeItem | null
  form: {
    parentId: string
    code: string
    name: string
    structure: string
    status: number
    sortOrder: number
    remark: string
  }
}>({
  show: false,
  submitting: false,
  editing: null,
  form: {
    parentId: '0',
    code: '',
    name: '',
    structure: 'FLAT',
    status: 1,
    sortOrder: 0,
    remark: '',
  },
})

const parentTypeSelectOptions = computed<TreeSelectOption[]>(() => {
  const excludeId = typeModal.editing ? typeModal.editing.id : null
  const tree = listToTree(allTypes.value, {
    sortBy: (a, b) => a.sortOrder - b.sortOrder,
  }) as unknown as DictTypeTreeNode[]
  const mapped = tree
    .map(node => toParentTypeSelectOption(node, excludeId))
    .filter((n): n is TreeSelectOption => n !== null)
  return [
    { key: '0', label: L.value.rootParent },
    ...mapped,
  ]
})

const typeFormRules = computed<FormRules>(() => ({
  code: [
    {
      required: true,
      message: L.value.codeRequired,
      trigger: ['blur', 'input'],
    },
    {
      max: 64,
      message: L.value.codeMax,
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
  structure: [
    { required: true, message: L.value.structureRequired, trigger: 'change' },
  ],
}))

function openCreateTypeModal(parentId = '0'): void {
  typeModal.editing = null
  typeModal.form = {
    parentId,
    code: '',
    name: '',
    structure: 'FLAT',
    status: canToggleTypeStatus.value ? 1 : 0,
    sortOrder: 0,
    remark: '',
  }
  typeModal.show = true
}

function openEditTypeModal(item: DictTypeItem): void {
  typeModal.editing = item
  typeModal.form = {
    parentId: item.parentId || '0',
    code: item.code,
    name: item.name,
    structure: item.structure,
    status: item.status,
    sortOrder: item.sortOrder,
    remark: item.remark ?? '',
  }
  typeModal.show = true
}

async function submitTypeModal(): Promise<void> {
  if (typeFormRef.value) {
    try {
      await typeFormRef.value.validate()
    }
    catch {
      return
    }
  }
  typeModal.submitting = true
  try {
    if (typeModal.editing) {
      const body: UpdateDictTypeReq = {
        version: typeModal.editing.version,
        parentId: typeModal.form.parentId || '0',
        name: typeModal.form.name.trim(),
        sortOrder: typeModal.form.sortOrder,
        remark: typeModal.form.remark.trim() || undefined,
      }
      const updated = await api.systemDictType.update({
        params: { id: typeModal.editing.id },
        body,
      })
      showSuccessMessage(L.value.updatedTypeMsg(updated.name))
    }
    else {
      const body: CreateDictTypeReq = {
        parentId: typeModal.form.parentId || '0',
        code: typeModal.form.code.trim(),
        name: typeModal.form.name.trim(),
        structure: typeModal.form.structure,
        status: typeModal.form.status,
        sortOrder: typeModal.form.sortOrder,
        remark: typeModal.form.remark.trim() || undefined,
      }
      const created = await api.systemDictType.create({ body })
      selectedTypeId.value = created.id
      showSuccessMessage(L.value.createdTypeMsg(created.name))
    }
    typeModal.show = false
    dictStore.clearDict()
    await loadTypes()
    if (selectedTypeId.value) {
      await loadItems()
    }
  }
  catch {
    // error displayed by api client
  }
  finally {
    typeModal.submitting = false
  }
}

async function handleToggleTypeStatus(item: DictTypeItem, nextEnabled: boolean): Promise<void> {
  try {
    await api.systemDictType.changeStatus({
      params: { id: item.id },
      body: {
        version: item.version,
        status: nextEnabled ? 1 : 0,
      },
    })
    showSuccessMessage(L.value.toggledTypeMsg(item.name, nextEnabled))
    dictStore.clearDict()
    await loadTypes()
    if (selectedTypeId.value === item.id) {
      await loadItems()
    }
  }
  catch {
    // error displayed by api client
  }
}

async function deleteWithVersion(path: string, version: string): Promise<boolean> {
  const res = await rawApi.invokeProxyRaw(path, {
    method: 'DELETE',
    query: { version },
  })
  if (res.ok)
    return true
  const payload = await res.response.json().catch(() => null)
  showErrorMessage(extractProblemMessage(payload, L.value.deleteFailed(res.status)))
  return false
}

async function handleDeleteType(item: DictTypeItem): Promise<void> {
  const ok = await deleteWithVersion(
    `/api/v1/system/dict-types/${encodeURIComponent(item.id)}`,
    item.version,
  )
  if (!ok)
    return
  showSuccessMessage(L.value.deletedTypeMsg(item.name))
  dictStore.clearDict()
  if (selectedTypeId.value === item.id) {
    selectedTypeId.value = null
  }
  await loadTypes()
}

// ---------- Right Pane: Dict Items ----------
const itemsLoading = ref(false)
const flatItems = ref<DictItemResp[]>([])
const treeRawItems = ref<DictItemResp[]>([])
const itemPageNum = ref(1)
const itemPageSize = ref(20)
const itemTotalCount = ref<string | number>('0')
interface ItemFilters {
  keyword: string
  status: number | null
}

function createItemFilters(): ItemFilters {
  return { keyword: '', status: null }
}

const itemQuery = reactive<ItemFilters>(createItemFilters())
const treeSearch = useSearchState<ItemFilters>({ createSearchModel: createItemFilters })

const isTreeType = computed(() => selectedType.value?.structure === 'TREE')

const filteredTreeItems = computed<DictItemTreeNode[]>(() => {
  const kw = itemQuery.keyword.trim().toLowerCase()
  const hasFilter = kw.length > 0 || itemQuery.status !== null
  const source = hasFilter
    ? treeRawItems.value.filter((row) => {
        if (itemQuery.status !== null && row.status !== itemQuery.status)
          return false
        if (kw && !row.name.toLowerCase().includes(kw) && !row.value.toLowerCase().includes(kw)) {
          return false
        }
        return true
      })
    : treeRawItems.value
  if (hasFilter) {
    return source.map(r => ({ ...r }))
  }
  const built = listToTree(source, {
    sortBy: (a, b) => a.sortOrder - b.sortOrder,
  }) as unknown as DictItemTreeNode[]
  const normalize = (nodes: DictItemTreeNode[]): DictItemTreeNode[] =>
    nodes.map(node => ({
      ...node,
      children:
        node.children && node.children.length > 0
          ? normalize(node.children)
          : undefined,
    }))
  return normalize(built)
})

const previewValues = computed<string[]>(() => {
  const src = isTreeType.value ? treeRawItems.value : flatItems.value
  return src
    .filter(i => i.effective)
    .slice(0, 8)
    .map(i => i.value)
})

async function loadItems(): Promise<void> {
  const type = selectedType.value
  if (!type || !canQueryItem.value) {
    flatItems.value = []
    treeRawItems.value = []
    itemTotalCount.value = '0'
    return
  }
  itemsLoading.value = true
  try {
    if (type.structure === 'TREE') {
      const list = await api.systemDictItem.list({
        params: { id: type.id },
      })
      treeRawItems.value = list
      itemTotalCount.value = String(list.length)
    }
    else {
      const page = await api.systemDictItem.page({
        params: { id: type.id },
        query: {
          pageNum: itemPageNum.value,
          pageSize: itemPageSize.value,
          keyword: itemQuery.keyword.trim() || undefined,
          status: itemQuery.status ?? undefined,
        },
      })
      flatItems.value = page.records
      itemTotalCount.value = page.totalCount
    }
    if (type.status === 1) {
      void dictStore.getDict(type.code).catch(() => {})
    }
  }
  catch {
    // error displayed by api client
  }
  finally {
    itemsLoading.value = false
  }
}

function handleSearchItems(query: ItemFilters): void {
  Object.assign(itemQuery, query)
  itemPageNum.value = 1
  void loadItems()
}

function handleTreeSearch(): void {
  handleSearchItems(treeSearch.commit())
}

function handleResetItems(): void {
  Object.assign(itemQuery, createItemFilters())
  itemPageNum.value = 1
  void loadItems()
}

function handlePageChange(payload: { pageNum: number, pageSize: number }): void {
  itemPageNum.value = payload.pageNum
  itemPageSize.value = payload.pageSize
  void loadItems()
}

// ---------- Dict Item Create / Edit Modal ----------
const itemFormRef = ref<FormInst | null>(null)
const itemModal = reactive<{
  show: boolean
  submitting: boolean
  editing: DictItemResp | null
  form: {
    parentId: string
    value: string
    name: string
    status: number
    sortOrder: number
    remark: string
  }
}>({
  show: false,
  submitting: false,
  editing: null,
  form: {
    parentId: '0',
    value: '',
    name: '',
    status: 1,
    sortOrder: 0,
    remark: '',
  },
})

const itemFormRules = computed<FormRules>(() => ({
  value: [
    {
      required: true,
      message: L.value.itemValueRequired,
      trigger: ['blur', 'input'],
    },
    {
      max: 128,
      message: L.value.nameMax,
      trigger: ['blur', 'input'],
    },
  ],
  name: [
    {
      required: true,
      message: L.value.itemLabelRequired,
      trigger: ['blur', 'input'],
    },
    {
      max: 128,
      message: L.value.nameMax,
      trigger: ['blur', 'input'],
    },
  ],
}))

function toParentItemSelectOption(
  node: DictItemTreeNode,
  excludeId: string | null,
): TreeSelectOption | null {
  if (excludeId && node.id === excludeId)
    return null
  const children = (node.children ?? [])
    .map(child => toParentItemSelectOption(child, excludeId))
    .filter((c): c is TreeSelectOption => c !== null)
  return {
    key: node.id,
    label: `${node.name} (${node.value})`,
    children: children.length > 0
      ? children
      : undefined,
  }
}

function buildParentItemOptions(excludeId: string | null): TreeSelectOption[] {
  const tree = listToTree(treeRawItems.value, {
    sortBy: (a, b) => a.sortOrder - b.sortOrder,
  }) as unknown as DictItemTreeNode[]
  const mapped = tree
    .map(node => toParentItemSelectOption(node, excludeId))
    .filter((n): n is TreeSelectOption => n !== null)
  return [
    { key: '0', label: L.value.rootParent },
    ...mapped,
  ]
}

const createParentItemOptions = computed(() => buildParentItemOptions(null))

function openCreateItemModal(parentId = '0'): void {
  itemModal.editing = null
  itemModal.form = {
    parentId,
    value: '',
    name: '',
    status: canToggleItemStatus.value ? 1 : 0,
    sortOrder: 0,
    remark: '',
  }
  itemModal.show = true
}

function openEditItemModal(row: DictItemResp): void {
  itemModal.editing = row
  itemModal.form = {
    parentId: row.parentId || '0',
    value: row.value,
    name: row.name,
    status: row.status,
    sortOrder: row.sortOrder,
    remark: row.remark ?? '',
  }
  itemModal.show = true
}

async function submitItemModal(): Promise<void> {
  const type = selectedType.value
  if (!type)
    return
  if (itemFormRef.value) {
    try {
      await itemFormRef.value.validate()
    }
    catch {
      return
    }
  }
  itemModal.submitting = true
  try {
    if (itemModal.editing) {
      const body: UpdateDictItemReq = {
        version: itemModal.editing.version,
        name: itemModal.form.name.trim(),
        sortOrder: itemModal.form.sortOrder,
        remark: itemModal.form.remark.trim() || undefined,
      }
      await api.systemDictItem.update({
        params: { id: type.id, itemId: itemModal.editing.id },
        body,
      })
      showSuccessMessage(L.value.updatedItemMsg(body.name))
    }
    else {
      const body: CreateDictItemReq = {
        parentId: isTreeType.value
          ? itemModal.form.parentId || '0'
          : '0',
        value: itemModal.form.value.trim(),
        name: itemModal.form.name.trim(),
        status: itemModal.form.status,
        sortOrder: itemModal.form.sortOrder,
        remark: itemModal.form.remark.trim() || undefined,
      }
      await api.systemDictItem.create({
        params: { id: type.id },
        body,
      })
      showSuccessMessage(L.value.createdItemMsg(body.name))
    }
    itemModal.show = false
    dictStore.clearDict()
    await loadItems()
  }
  catch {
    // error displayed by api client
  }
  finally {
    itemModal.submitting = false
  }
}

async function handleToggleItemStatus(row: DictItemResp, nextEnabled: boolean): Promise<void> {
  const type = selectedType.value
  if (!type)
    return
  try {
    await api.systemDictItem.changeStatus({
      params: { id: type.id, itemId: row.id },
      body: {
        version: row.version,
        status: nextEnabled ? 1 : 0,
      },
    })
    showSuccessMessage(L.value.toggledItemMsg(row.name, nextEnabled))
    dictStore.clearDict()
    await loadItems()
  }
  catch {
    // error displayed by api client
  }
}

async function handleDeleteItem(row: DictItemResp): Promise<void> {
  const type = selectedType.value
  if (!type)
    return
  const ok = await deleteWithVersion(
    `/api/v1/system/dict-types/${encodeURIComponent(type.id)}/items/${encodeURIComponent(row.id)}`,
    row.version,
  )
  if (!ok)
    return
  showSuccessMessage(L.value.deletedItemMsg(row.name))
  dictStore.clearDict()
  await loadItems()
}

// ---------- Move Item Parent Modal (TREE types) ----------
const moveModal = reactive<{
  show: boolean
  submitting: boolean
  target: DictItemResp | null
  parentId: string
}>({
  show: false,
  submitting: false,
  target: null,
  parentId: '0',
})

const moveParentOptions = computed(() =>
  buildParentItemOptions(moveModal.target?.id ?? null),
)

function openMoveModal(row: DictItemResp): void {
  moveModal.target = row
  moveModal.parentId = row.parentId || '0'
  moveModal.show = true
}

async function submitMoveModal(): Promise<void> {
  const type = selectedType.value
  const target = moveModal.target
  if (!type || !target)
    return
  moveModal.submitting = true
  try {
    const body: MoveParentReq = {
      version: target.version,
      parentId: moveModal.parentId || '0',
    }
    await api.systemDictItem.move({
      params: { id: type.id, itemId: target.id },
      body,
    })
    showSuccessMessage(L.value.movedItemMsg(target.name))
    moveModal.show = false
    dictStore.clearDict()
    await loadItems()
  }
  catch {
    // error displayed by api client
  }
  finally {
    moveModal.submitting = false
  }
}

const itemColumns = computed<DataTableColumns<DictItemResp>>(() => [
  {
    title: t('dict.itemLabel'),
    key: 'name',
    minWidth: 160,
    ellipsis: { tooltip: true },
  },
  {
    title: t('dict.itemValue'),
    key: 'value',
    width: 140,
    render: row => h('span', { class: 'font-mono text-sm' }, row.value),
  },
  {
    title: t('common.status'),
    key: 'status',
    width: 100,
    render: row =>
      canToggleItemStatus.value
        ? h(NSwitch, {
            size: 'small',
            value: row.status === 1,
            onUpdateValue: (val: boolean) => void handleToggleItemStatus(row, val),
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
    width: 105,
    render: row =>
      h(
        NTag,
        {
          size: 'small',
          bordered: false,
          type: row.effective ? 'success' : 'default',
        },
        {
          default: () => (row.effective ? L.value.effectiveLabel : L.value.inactive),
        },
      ),
  },
  {
    title: t('common.sortOrder'),
    key: 'sortOrder',
    width: 75,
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
    width: isTreeType.value ? 260 : 170,
    fixed: 'right',
    render: (row) => {
      const actions: Array<ReturnType<typeof h>> = []
      if (isTreeType.value && canCreateItem.value) {
        actions.push(
          h(
            NButton,
            {
              size: 'small',
              quaternary: true,
              type: 'primary',
              onClick: () => openCreateItemModal(row.id),
            },
            {
              default: () => L.value.addChild,
            },
          ),
        )
      }
      if (canUpdateItem.value) {
        actions.push(
          h(
            NButton,
            {
              size: 'small',
              quaternary: true,
              type: 'info',
              onClick: () => openEditItemModal(row),
            },
            {
              default: () => t('common.edit'),
            },
          ),
        )
      }
      if (isTreeType.value && canMoveItem.value) {
        actions.push(
          h(
            NButton,
            {
              size: 'small',
              quaternary: true,
              onClick: () => openMoveModal(row),
            },
            {
              default: () => t('dict.moveParent'),
            },
          ),
        )
      }
      if (canDeleteItem.value) {
        actions.push(
          h(
            NPopconfirm,
            {
              onPositiveClick: () => void handleDeleteItem(row),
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
              default: () => L.value.deleteItemConfirm(row.name, row.version),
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

watch(selectedTypeId, () => {
  itemPageNum.value = 1
  Object.assign(itemQuery, createItemFilters())
  treeSearch.reset()
  void loadItems()
})

onMounted(() => {
  void loadTypes()
})
</script>

<template>
  <div class="grid grid-cols-1 lg:grid-cols-12 gap-4">
    <!-- Left Pane: Dictionary Types -->
    <NCard
      :bordered="false"
      class="lg:col-span-4 shadow-sm"
      content-style="padding: 16px;"
    >
      <div class="flex items-center justify-between gap-2 mb-3">
        <div class="flex items-center gap-2">
          <DynamicIcon name="i-tabler-book" :size="18" />
          <span class="font-semibold text-base">{{ t("dict.typeList") }}</span>
          <NTag size="small" :bordered="false" round>
            {{ allTypes.length }}
          </NTag>
        </div>
        <NSpace :size="6">
          <NButton
            v-if="canCreateType"
            type="primary"
            size="small"
            @click="openCreateTypeModal('0')"
          >
            <template #icon>
              <DynamicIcon name="i-tabler-plus" :size="15" />
            </template>
            {{ t("common.create") }}
          </NButton>
          <NButton quaternary circle size="small" @click="loadTypes">
            <template #icon>
              <DynamicIcon name="i-tabler-refresh" :size="15" />
            </template>
          </NButton>
        </NSpace>
      </div>

      <div class="flex flex-col gap-2 mb-3">
        <NInput
          v-model:value="typeFilter.keyword"
          size="small"
          clearable
          :placeholder="L.filterTypePlaceholder"
        />
        <div class="grid grid-cols-2 gap-2">
          <NSelect
            v-model:value="typeFilter.status"
            size="small"
            clearable
            :placeholder="t('common.status')"
            :options="statusFilterOptions"
          />
          <NSelect
            v-model:value="typeFilter.structure"
            size="small"
            clearable
            :placeholder="t('dict.structure')"
            :options="structureFilterOptions"
          />
        </div>
      </div>

      <NSpin :show="typesLoading">
        <div v-if="typeTreeOptions.length === 0" class="py-8">
          <NEmpty :description="L.noTypes" />
        </div>
        <NTree
          v-else
          block-line
          selectable
          default-expand-all
          :data="typeTreeOptions"
          :selected-keys="selectedTypeId ? [selectedTypeId] : []"
          :render-label="renderTypeLabel"
          @update:selected-keys="handleSelectType"
        />
      </NSpin>
    </NCard>

    <!-- Right Pane: Selected Type Details & Dict Items -->
    <div class="lg:col-span-8 flex flex-col gap-4 min-w-0">
      <NCard
        v-if="selectedType"
        :bordered="false"
        class="shadow-sm"
        content-style="padding: 16px;"
      >
        <div class="flex flex-wrap items-start justify-between gap-3">
          <div class="min-w-0">
            <div class="flex flex-wrap items-center gap-2">
              <span class="text-lg font-semibold">{{ selectedType.name }}</span>
              <NTag size="small" :bordered="false" class="font-mono">
                {{ selectedType.code }}
              </NTag>
              <NTag
                size="small"
                :bordered="false"
                :type="selectedType.structure === 'TREE' ? 'info' : 'default'"
              >
                {{ structureLabel(selectedType.structure) }}
              </NTag>
              <NTag size="small" :bordered="false">
                v{{ selectedType.version }}
              </NTag>
            </div>
            <p v-if="selectedType.remark" class="text-sm opacity-70 mt-1 mb-0">
              {{ selectedType.remark }}
            </p>
          </div>

          <NSpace :size="8" align="center">
            <NSwitch
              v-if="canToggleTypeStatus"
              size="small"
              :value="selectedType.status === 1"
              @update:value="(val: boolean) => selectedType && handleToggleTypeStatus(selectedType, val)"
            >
              <template #checked>
                {{ t("common.enabled") }}
              </template>
              <template #unchecked>
                {{ t("common.disabled") }}
              </template>
            </NSwitch>
            <NButton
              v-if="canUpdateType"
              size="small"
              secondary
              @click="openEditTypeModal(selectedType)"
            >
              {{ t("dict.editType") }}
            </NButton>
            <NPopconfirm
              v-if="canDeleteType"
              @positive-click="handleDeleteType(selectedType)"
            >
              <template #trigger>
                <NButton size="small" secondary type="error">
                  {{ t("common.delete") }}
                </NButton>
              </template>
              {{ L.deleteTypeConfirm(selectedType.name, selectedType.version) }}
            </NPopconfirm>
          </NSpace>
        </div>

        <template v-if="selectedType.status === 1 && previewValues.length > 0">
          <NDivider style="margin: 12px 0;" />
          <div class="flex flex-wrap items-center gap-2">
            <span class="text-sm opacity-70">{{ t("dict.tagPreview") }}:</span>
            <DictTag
              v-for="val in previewValues"
              :key="val"
              :code="selectedType.code"
              :value="val"
            />
          </div>
        </template>
        <NAlert
          v-else-if="selectedType.status === 0"
          type="warning"
          :bordered="false"
          class="mt-3"
        >
          {{ L.disabledBanner }}
        </NAlert>
      </NCard>

      <NCard v-else :bordered="false" class="shadow-sm">
        <NEmpty :description="t('dict.selectTypeHint')" />
      </NCard>

      <template v-if="selectedType">
        <SearchPanel
          v-if="isTreeType"
          :search-model="treeSearch.searchModel.value"
          :loading="itemsLoading"
          @search="handleTreeSearch"
          @reset="() => { treeSearch.reset(); handleResetItems() }"
        >
          <template #default="{ searchModel }">
            <NFormItem :label="t('common.keyword')">
              <NInput v-model:value="searchModel.keyword" clearable :placeholder="L.searchItemsPlaceholder" />
            </NFormItem>
            <NFormItem :label="t('common.status')">
              <NSelect v-model:value="searchModel.status" clearable :placeholder="t('common.status')" :options="statusFilterOptions" />
            </NFormItem>
          </template>
        </SearchPanel>

        <!-- TREE structure items -->
        <NCard
          v-if="isTreeType"
          :bordered="false"
          class="shadow-sm"
          content-style="padding: 16px;"
        >
          <div class="flex items-center justify-between gap-2 mb-4">
            <div class="flex items-center gap-2">
              <span class="text-base font-semibold">{{ L.hierarchicalItemsTitle }}</span>
              <NTag size="small" :bordered="false" round>
                {{ parseTotalCount(itemTotalCount) }}
              </NTag>
            </div>
            <NSpace :size="8">
              <NButton
                v-if="canCreateItem"
                type="primary"
                size="small"
                @click="openCreateItemModal('0')"
              >
                <template #icon>
                  <DynamicIcon name="i-tabler-plus" :size="15" />
                </template>
                {{ L.newRootItem }}
              </NButton>
              <NButton quaternary circle size="small" @click="loadItems">
                <template #icon>
                  <DynamicIcon name="i-tabler-refresh" :size="16" />
                </template>
              </NButton>
            </NSpace>
          </div>
          <NDataTable
            :columns="itemColumns"
            :data="filteredTreeItems"
            :loading="itemsLoading"
            :row-key="(row: DictItemResp) => row.id"
            default-expand-all
            :scroll-x="860"
            :bordered="false"
            striped
          />
        </NCard>

        <!-- FLAT structure items -->
        <DataTable
          v-else
          :title="t('dict.itemList')"
          :columns="itemColumns"
          :data="flatItems"
          :loading="itemsLoading"
          :row-key="(row: DictItemResp) => row.id"
          :page-num="itemPageNum"
          :page-size="itemPageSize"
          :total-count="itemTotalCount"
          :scroll-x="800"
          :search-model="itemQuery"
          :create-search-model="createItemFilters"
          @search="handleSearchItems"
          @reset="handleResetItems"
          @page-change="handlePageChange"
          @refresh="loadItems"
        >
          <template #search="{ searchModel }">
            <NFormItem :label="t('common.keyword')">
              <NInput v-model:value="searchModel.keyword" clearable :placeholder="L.searchItemsPlaceholder" />
            </NFormItem>
            <NFormItem :label="t('common.status')">
              <NSelect v-model:value="searchModel.status" clearable :placeholder="t('common.status')" :options="statusFilterOptions" />
            </NFormItem>
          </template>
          <template #toolbar>
            <NButton
              v-if="canCreateItem"
              type="primary"
              size="small"
              @click="openCreateItemModal('0')"
            >
              <template #icon>
                <DynamicIcon name="i-tabler-plus" :size="15" />
              </template>
              {{ t("dict.createItem") }}
            </NButton>
          </template>
        </DataTable>
      </template>
    </div>

    <!-- Modal: Create / Edit Dict Type -->
    <NModal
      v-model:show="typeModal.show"
      preset="card"
      style="width: 520px; max-width: 95vw;"
      :title="
        typeModal.editing
          ? `${t('dict.editType')} (v${typeModal.editing.version})`
          : t('dict.createType')
      "
    >
      <NForm
        ref="typeFormRef"
        :model="typeModal.form"
        :rules="typeFormRules"
        label-placement="left"
        label-width="110"
      >
        <NFormItem :label="L.parentType" path="parentId">
          <NTreeSelect
            v-model:value="typeModal.form.parentId"
            :options="parentTypeSelectOptions"
            default-expand-all
          />
        </NFormItem>
        <NFormItem :label="t('dict.typeCode')" path="code">
          <NInput
            v-model:value="typeModal.form.code"
            :disabled="Boolean(typeModal.editing)"
            :placeholder="L.codePlaceholder"
          />
        </NFormItem>
        <NFormItem :label="t('dict.typeName')" path="name">
          <NInput v-model:value="typeModal.form.name" :placeholder="L.namePlaceholder" />
        </NFormItem>
        <NFormItem :label="t('dict.structure')" path="structure">
          <NRadioGroup
            v-model:value="typeModal.form.structure"
            :disabled="Boolean(typeModal.editing)"
          >
            <NRadioButton value="FLAT">
              {{ t("dict.structureFlat") }}
            </NRadioButton>
            <NRadioButton value="TREE">
              {{ t("dict.structureTree") }}
            </NRadioButton>
          </NRadioGroup>
        </NFormItem>
        <NFormItem v-if="!typeModal.editing" :label="t('common.status')" path="status">
          <NSwitch
            :value="typeModal.form.status === 1"
            :disabled="!canToggleTypeStatus"
            @update:value="(v: boolean) => (typeModal.form.status = v ? 1 : 0)"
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
          <NInputNumber v-model:value="typeModal.form.sortOrder" :min="0" class="w-full" />
        </NFormItem>
        <NFormItem :label="t('common.remark')" path="remark">
          <NInput
            v-model:value="typeModal.form.remark"
            type="textarea"
            :autosize="{ minRows: 2, maxRows: 4 }"
            :placeholder="L.remarkPlaceholder"
          />
        </NFormItem>
      </NForm>
      <template #footer>
        <div class="flex justify-end gap-2">
          <NButton size="small" @click="typeModal.show = false">
            {{ t("common.cancel") }}
          </NButton>
          <NButton
            type="primary"
            size="small"
            :loading="typeModal.submitting"
            @click="submitTypeModal"
          >
            {{ t("common.save") }}
          </NButton>
        </div>
      </template>
    </NModal>

    <!-- Modal: Create / Edit Dict Item -->
    <NModal
      v-model:show="itemModal.show"
      preset="card"
      style="width: 500px; max-width: 95vw;"
      :title="
        itemModal.editing
          ? `${t('dict.editItem')} (v${itemModal.editing.version})`
          : t('dict.createItem')
      "
    >
      <NForm
        ref="itemFormRef"
        :model="itemModal.form"
        :rules="itemFormRules"
        label-placement="left"
        label-width="105"
      >
        <NFormItem
          v-if="isTreeType && !itemModal.editing"
          :label="L.parentItem"
          path="parentId"
        >
          <NTreeSelect
            v-model:value="itemModal.form.parentId"
            :options="createParentItemOptions"
            default-expand-all
          />
        </NFormItem>
        <NFormItem :label="t('dict.itemValue')" path="value">
          <NInput
            v-model:value="itemModal.form.value"
            :disabled="Boolean(itemModal.editing)"
            :placeholder="L.valuePlaceholder"
          />
        </NFormItem>
        <NFormItem :label="t('dict.itemLabel')" path="name">
          <NInput v-model:value="itemModal.form.name" :placeholder="L.labelPlaceholder" />
        </NFormItem>
        <NFormItem v-if="!itemModal.editing" :label="t('common.status')" path="status">
          <NSwitch
            :value="itemModal.form.status === 1"
            :disabled="!canToggleItemStatus"
            @update:value="(v: boolean) => (itemModal.form.status = v ? 1 : 0)"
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
          <NInputNumber v-model:value="itemModal.form.sortOrder" :min="0" class="w-full" />
        </NFormItem>
        <NFormItem :label="t('common.remark')" path="remark">
          <NInput
            v-model:value="itemModal.form.remark"
            type="textarea"
            :autosize="{ minRows: 2, maxRows: 4 }"
            :placeholder="L.remarkPlaceholder"
          />
        </NFormItem>
      </NForm>
      <template #footer>
        <div class="flex justify-end gap-2">
          <NButton size="small" @click="itemModal.show = false">
            {{ t("common.cancel") }}
          </NButton>
          <NButton
            type="primary"
            size="small"
            :loading="itemModal.submitting"
            @click="submitItemModal"
          >
            {{ t("common.save") }}
          </NButton>
        </div>
      </template>
    </NModal>

    <!-- Modal: Move Tree Dict Item -->
    <NModal
      v-model:show="moveModal.show"
      preset="card"
      style="width: 460px; max-width: 95vw;"
      :title="L.moveItemTitle"
    >
      <NForm label-placement="left" label-width="110">
        <NFormItem :label="L.moveItemTarget">
          <span class="font-medium">{{ moveModal.target?.name }}</span>
        </NFormItem>
        <NFormItem :label="L.moveItemNewParent">
          <NTreeSelect
            v-model:value="moveModal.parentId"
            :options="moveParentOptions"
            default-expand-all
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
            {{ L.moveBtn }}
          </NButton>
        </div>
      </template>
    </NModal>
  </div>
</template>
