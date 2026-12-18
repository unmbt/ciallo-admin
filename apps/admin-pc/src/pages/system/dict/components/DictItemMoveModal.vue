<script setup lang="ts">
import { listToTree } from '@web/common'
import { api } from '@/api/client'
import { useSubmit } from '@/hooks'
import type { MoveParentReq } from '@ciallo-admin/api-client'
import type { TreeSelectOption } from 'naive-ui'
import type { DictItemMoveModalParams, DictItemMoveModalResult, DictItemTreeNode } from './dict-types'

const props = defineProps<{ params?: DictItemMoveModalParams }>()
const emit = defineEmits<{ close: [payload?: DictItemMoveModalResult] }>()

const { t } = useI18n()

const parentId = ref(props.params?.target.parentId || '0')

function toParentItemSelectOption(
  node: DictItemTreeNode,
  excludeId: string,
): TreeSelectOption | null {
  if (node.id === excludeId)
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

const moveParentOptions = computed<TreeSelectOption[]>(() => {
  const excludeId = props.params?.target.id ?? ''
  const tree = listToTree(props.params?.treeItems ?? [], {
    sortBy: (a, b) => a.sortOrder - b.sortOrder,
  }) as unknown as DictItemTreeNode[]
  const mapped = tree
    .map(node => toParentItemSelectOption(node, excludeId))
    .filter((n): n is TreeSelectOption => n !== null)
  return [
    {
      key: '0',
      label: t('dataPage.dict.rootParent'),
    },
    ...mapped,
  ]
})

const { busy, submit, canClose } = useSubmit(
  async (): Promise<DictItemMoveModalResult> => {
    const type = props.params?.type
    const target = props.params?.target
    if (!type || !target)
      throw new Error('missing move target')
    const body: MoveParentReq = {
      version: target.version,
      parentId: parentId.value || '0',
    }
    await api.systemDictItem.move({
      params: { id: type.id, itemId: target.id },
      body,
    })
    return { name: target.name }
  },
  {
    onSuccess: result => emit('close', result),
  },
)

defineExpose({ canClose })
</script>

<template>
  <div class="space-y-4">
    <NForm label-placement="left" label-width="110">
      <NFormItem :label="t('dataPage.dict.moveItemTarget')">
        <span class="font-medium">{{ params?.target.name }}</span>
      </NFormItem>
      <NFormItem :label="t('dataPage.dict.moveItemNewParent')">
        <NTreeSelect
          v-model:value="parentId"
          :options="moveParentOptions"
          default-expand-all
        />
      </NFormItem>
    </NForm>

    <ModalFooter
      :loading="busy"
      :cancel-text="t('common.cancel')"
      :confirm-text="t('dataPage.dict.moveBtn')"
      @cancel="emit('close')"
      @confirm="submit()"
    />
  </div>
</template>
