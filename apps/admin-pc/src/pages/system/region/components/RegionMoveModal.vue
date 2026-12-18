<script setup lang="ts">
import type { MoveParentReq } from '@ciallo-admin/api-client'
import { api } from '@/api/client'
import { useSubmit } from '@/hooks'
import type { RegionMoveModalParams, RegionMoveModalResult } from './region-types'

const props = defineProps<{ params?: RegionMoveModalParams }>()
const emit = defineEmits<{ close: [payload?: RegionMoveModalResult] }>()

const { t } = useI18n()

const target = computed(() => props.params?.target ?? null)
const parentId = ref<string | null>(
  target.value && target.value.parentId !== '0'
    ? target.value.parentId
    : null,
)

const { busy, submit, canClose } = useSubmit(
  async (): Promise<RegionMoveModalResult> => {
    const current = target.value
    if (!current)
      throw new Error('missing move target')
    const body: MoveParentReq = {
      version: current.version,
      parentId: parentId.value ?? '0',
    }
    await api.systemRegion.move({
      params: { id: current.id },
      body,
    })
    return { name: current.name }
  },
  {
    onSuccess: result => emit('close', result),
  },
)

defineExpose({ canClose })
</script>

<template>
  <div class="space-y-4">
    <NAlert type="info" :bordered="false">
      {{ t('dataPage.region.moveAlert') }}
    </NAlert>
    <NForm label-placement="left" label-width="110">
      <NFormItem :label="t('dataPage.region.moveTargetLabel')">
        <span class="font-medium">
          {{ target?.name }} ({{ target?.code }})
        </span>
      </NFormItem>
      <NFormItem :label="t('dataPage.region.moveParentLabel')">
        <RegionCascader
          :value="parentId"
          :max-level="Math.max(1, (target?.level ?? 2) - 1)"
          :placeholder="t('dataPage.region.moveParentPlaceholder')"
          @update:value="(v: string | null) => (parentId = v)"
        />
      </NFormItem>
    </NForm>

    <ModalFooter
      :loading="busy"
      :cancel-text="t('common.cancel')"
      :confirm-text="t('dataPage.region.moveConfirmBtn')"
      @cancel="emit('close')"
      @confirm="submit()"
    />
  </div>
</template>
