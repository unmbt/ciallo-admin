<script setup lang="ts">
import type { FormRules, TreeSelectOption } from 'naive-ui'
import type { CreateDictItemReq, UpdateDictItemReq } from '@ciallo-admin/api-client'
import { listToTree } from '@web/common'
import { api } from '@/api/client'
import { useModalForm } from '@/hooks'
import type { DictItemModalParams, DictItemModalResult, DictItemTreeNode } from './dict-types'

const props = defineProps<{ params?: DictItemModalParams }>()
const emit = defineEmits<{ close: [payload?: DictItemModalResult] }>()

const { t } = useI18n()

const editing = computed(() => props.params?.editing ?? null)
const isTree = computed(() => props.params?.isTree ?? false)
const canToggleStatus = computed(() => props.params?.canToggleStatus ?? false)

const form = reactive({
  parentId: editing.value?.parentId || props.params?.parentId || '0',
  value: editing.value?.value ?? '',
  name: editing.value?.name ?? '',
  status: editing.value?.status ?? (canToggleStatus.value ? 1 : 0),
  sortOrder: editing.value?.sortOrder ?? 0,
  remark: editing.value?.remark ?? '',
})

const formRules = computed<FormRules>(() => ({
  value: [
    {
      required: true,
      message: t('dataPage.dict.itemValueRequired'),
      trigger: ['blur', 'input'],
    },
    {
      max: 128,
      message: t('dataPage.dict.nameMax'),
      trigger: ['blur', 'input'],
    },
  ],
  name: [
    {
      required: true,
      message: t('dataPage.dict.itemLabelRequired'),
      trigger: ['blur', 'input'],
    },
    {
      max: 128,
      message: t('dataPage.dict.nameMax'),
      trigger: ['blur', 'input'],
    },
  ],
}))

function toParentItemSelectOption(node: DictItemTreeNode): TreeSelectOption {
  const children = (node.children ?? []).map(toParentItemSelectOption)
  return {
    key: node.id,
    label: `${node.name} (${node.value})`,
    children: children.length > 0
      ? children
      : undefined,
  }
}

const parentItemOptions = computed<TreeSelectOption[]>(() => {
  const tree = listToTree(props.params?.treeItems ?? [], {
    sortBy: (a, b) => a.sortOrder - b.sortOrder,
  }) as unknown as DictItemTreeNode[]
  return [
    {
      key: '0',
      label: t('dataPage.dict.rootParent'),
    },
    ...tree.map(toParentItemSelectOption),
  ]
})

const { setFormRef, footerProps, submit, canClose } = useModalForm<unknown, DictItemModalResult>({
  async onSubmit() {
    const type = props.params?.type
    if (!type)
      throw new Error('missing dict type')
    const current = editing.value
    if (current) {
      const body: UpdateDictItemReq = {
        version: current.version,
        name: form.name.trim(),
        sortOrder: form.sortOrder,
        remark: form.remark.trim() || undefined,
      }
      await api.systemDictItem.update({
        params: { id: type.id, itemId: current.id },
        body,
      })
      return { mode: 'update', name: body.name }
    }
    const body: CreateDictItemReq = {
      parentId: isTree.value
        ? form.parentId || '0'
        : '0',
      value: form.value.trim(),
      name: form.name.trim(),
      status: form.status,
      sortOrder: form.sortOrder,
      remark: form.remark.trim() || undefined,
    }
    await api.systemDictItem.create({
      params: { id: type.id },
      body,
    })
    return { mode: 'create', name: body.name }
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
      label-width="105"
    >
      <NFormItem
        v-if="isTree && !editing"
        :label="t('dataPage.dict.parentItem')"
        path="parentId"
      >
        <NTreeSelect
          v-model:value="form.parentId"
          :options="parentItemOptions"
          default-expand-all
        />
      </NFormItem>
      <NFormItem :label="t('dict.itemValue')" path="value">
        <NInput
          v-model:value="form.value"
          :disabled="Boolean(editing)"
          :placeholder="t('dataPage.dict.valuePlaceholder')"
        />
      </NFormItem>
      <NFormItem :label="t('dict.itemLabel')" path="name">
        <NInput v-model:value="form.name" :placeholder="t('dataPage.dict.labelPlaceholder')" />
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
