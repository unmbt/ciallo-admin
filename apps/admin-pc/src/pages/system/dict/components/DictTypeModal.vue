<script setup lang="ts">
import { listToTree } from '@web/common'
import { api } from '@/api/client'
import { useModalForm } from '@/hooks'
import type { CreateDictTypeReq, UpdateDictTypeReq } from '@ciallo-admin/api-client'
import type { FormRules, TreeSelectOption } from 'naive-ui'
import type { DictTypeModalParams, DictTypeModalResult, DictTypeTreeNode } from './dict-types'

const props = defineProps<{ params?: DictTypeModalParams }>()
const emit = defineEmits<{ close: [payload?: DictTypeModalResult] }>()

const { t } = useI18n()

const editing = computed(() => props.params?.editing ?? null)
const canToggleStatus = computed(() => props.params?.canToggleStatus ?? false)

const form = reactive({
  parentId: editing.value?.parentId || props.params?.parentId || '0',
  code: editing.value?.code ?? '',
  name: editing.value?.name ?? '',
  structure: editing.value?.structure ?? 'FLAT',
  status: editing.value?.status ?? (canToggleStatus.value ? 1 : 0),
  sortOrder: editing.value?.sortOrder ?? 0,
  remark: editing.value?.remark ?? '',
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

const parentTypeSelectOptions = computed<TreeSelectOption[]>(() => {
  const excludeId = editing.value ? editing.value.id : null
  const tree = listToTree(props.params?.allTypes ?? [], {
    sortBy: (a, b) => a.sortOrder - b.sortOrder,
  }) as unknown as DictTypeTreeNode[]
  const mapped = tree
    .map(node => toParentTypeSelectOption(node, excludeId))
    .filter((n): n is TreeSelectOption => n !== null)
  return [
    {
      key: '0',
      label: t('dataPage.dict.rootParent'),
    },
    ...mapped,
  ]
})

const formRules = computed<FormRules>(() => ({
  code: [
    {
      required: true,
      message: t('dataPage.dict.codeRequired'),
      trigger: ['blur', 'input'],
    },
    {
      max: 64,
      message: t('dataPage.dict.codeMax'),
      trigger: ['blur', 'input'],
    },
  ],
  name: [
    {
      required: true,
      message: t('dataPage.dict.nameRequired'),
      trigger: ['blur', 'input'],
    },
    {
      max: 128,
      message: t('dataPage.dict.nameMax'),
      trigger: ['blur', 'input'],
    },
  ],
  structure: [
    {
      required: true,
      message: t('dataPage.dict.structureRequired'),
      trigger: 'change',
    },
  ],
}))

const { setFormRef, footerProps, submit, canClose } = useModalForm<unknown, DictTypeModalResult>({
  async onSubmit() {
    const current = editing.value
    if (current) {
      const body: UpdateDictTypeReq = {
        version: current.version,
        parentId: form.parentId || '0',
        name: form.name.trim(),
        sortOrder: form.sortOrder,
        remark: form.remark.trim() || undefined,
      }
      const updated = await api.systemDictType.update({
        params: { id: current.id },
        body,
      })
      return { mode: 'update', item: updated }
    }
    const body: CreateDictTypeReq = {
      parentId: form.parentId || '0',
      code: form.code.trim(),
      name: form.name.trim(),
      structure: form.structure,
      status: form.status,
      sortOrder: form.sortOrder,
      remark: form.remark.trim() || undefined,
    }
    const created = await api.systemDictType.create({ body })
    return { mode: 'create', item: created }
  },
  onSuccess: result => emit('close', result),
})

defineExpose({ canClose })
</script>

<template>
  <div class="space-y-4">
    <NForm
      :ref="setFormRef"
      :model="form"
      :rules="formRules"
      label-placement="left"
      label-width="110"
    >
      <NFormItem :label="t('dataPage.dict.parentType')" path="parentId">
        <NTreeSelect
          v-model:value="form.parentId"
          :options="parentTypeSelectOptions"
          default-expand-all
        />
      </NFormItem>
      <NFormItem :label="t('dict.typeCode')" path="code">
        <NInput
          v-model:value="form.code"
          :disabled="Boolean(editing)"
          :placeholder="t('dataPage.dict.codePlaceholder')"
        />
      </NFormItem>
      <NFormItem :label="t('dict.typeName')" path="name">
        <NInput v-model:value="form.name" :placeholder="t('dataPage.dict.namePlaceholder')" />
      </NFormItem>
      <NFormItem :label="t('dict.structure')" path="structure">
        <NRadioGroup v-model:value="form.structure" :disabled="Boolean(editing)">
          <NRadioButton value="FLAT">
            {{ t("dict.structureFlat") }}
          </NRadioButton>
          <NRadioButton value="TREE">
            {{ t("dict.structureTree") }}
          </NRadioButton>
        </NRadioGroup>
      </NFormItem>
      <NFormItem v-if="!editing" :label="t('common.status')" path="status">
        <NSwitch
          :value="form.status === 1"
          :disabled="!canToggleStatus"
          @update:value="(v: boolean) => (form.status = v ? 1 : 0)"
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
        <NInputNumber v-model:value="form.sortOrder" :min="0" class="w-full" />
      </NFormItem>
      <NFormItem :label="t('common.remark')" path="remark">
        <NInput
          v-model:value="form.remark"
          type="textarea"
          :autosize="{ minRows: 2, maxRows: 4 }"
          :placeholder="t('dataPage.dict.remarkPlaceholder')"
        />
      </NFormItem>
    </NForm>

    <ModalFooter
      v-bind="footerProps"
      :cancel-text="t('common.cancel')"
      :confirm-text="t('common.save')"
      @cancel="emit('close')"
      @confirm="submit()"
    />
  </div>
</template>
