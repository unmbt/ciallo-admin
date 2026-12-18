<script setup lang="ts">
import { api } from '@/api/client'
import { useModalForm } from '@/hooks'
import type { FormRules, SelectOption } from 'naive-ui'
import type { CreateRegionReq, UpdateRegionReq } from '@ciallo-admin/api-client'
import type { RegionFormModalParams, RegionFormModalResult } from './region-types'

const props = defineProps<{ params?: RegionFormModalParams }>()
const emit = defineEmits<{ close: [payload?: RegionFormModalResult] }>()

const { t } = useI18n()

const LEVEL_DIGITS: Record<number, number> = { 1: 6, 2: 6, 3: 6, 4: 9, 5: 12 }

const editing = computed(() => props.params?.editing ?? null)
const parentRegion = computed(() => props.params?.parent ?? null)
const canToggleStatus = computed(() => props.params?.canToggleStatus ?? false)

const form = reactive({
  parentId: editing.value?.parentId ?? parentRegion.value?.id ?? '0',
  code: editing.value?.code ?? '',
  name: editing.value?.name ?? '',
  level: editing.value?.level ?? (parentRegion.value
    ? Math.min(parentRegion.value.level + 1, 5)
    : 1),
  status: editing.value?.status ?? (canToggleStatus.value ? 1 : 0),
  sortOrder: editing.value?.sortOrder ?? 0,
  remark: editing.value?.remark ?? '',
})

const allowedChildLevels = computed<SelectOption[]>(() => {
  const parent = parentRegion.value
  if (!parent) {
    return [
      {
        label: t('dataPage.region.levelOptionsFull.l1'),
        value: 1,
      },
    ]
  }
  if (parent.level === 1) {
    return [
      {
        label: t('dataPage.region.levelOptionsFull.l2'),
        value: 2,
      },
      {
        label: t('dataPage.region.levelOptionsFull.l3Direct'),
        value: 3,
      },
    ]
  }
  if (parent.level === 2) {
    return [
      {
        label: t('dataPage.region.levelOptionsFull.l3'),
        value: 3,
      },
      {
        label: t('dataPage.region.levelOptionsFull.l4'),
        value: 4,
      },
    ]
  }
  if (parent.level === 3) {
    return [
      {
        label: t('dataPage.region.levelOptionsFull.l4'),
        value: 4,
      },
    ]
  }
  if (parent.level === 4) {
    return [
      {
        label: t('dataPage.region.levelOptionsFull.l5'),
        value: 5,
      },
    ]
  }
  return []
})

const codeRuleHint = computed(() => {
  const digits = LEVEL_DIGITS[form.level] ?? 6
  return t('dataPage.region.codeRuleHint', { digits, level: form.level })
})

const formRules = computed<FormRules>(() => ({
  code: [
    {
      required: true,
      message: t('dataPage.region.codeRequired'),
      trigger: ['blur', 'input'],
    },
    {
      validator: (_rule, value: string) => {
        const expected = LEVEL_DIGITS[form.level] ?? 6
        const trimmed = (value ?? '').trim()
        if (!/^\d+$/.test(trimmed) || trimmed.length !== expected) {
          return new Error(t('dataPage.region.codeDigitsError', { digits: expected }))
        }
        return true
      },
      trigger: ['blur', 'input'],
    },
  ],
  name: [
    {
      required: true,
      message: t('dataPage.region.nameRequired'),
      trigger: ['blur', 'input'],
    },
    {
      max: 128,
      message: t('dataPage.region.nameMax'),
      trigger: ['blur', 'input'],
    },
  ],
}))

const { setFormRef, footerProps, submit, canClose } = useModalForm<unknown, RegionFormModalResult>({
  async onSubmit() {
    const current = editing.value
    if (current) {
      const body: UpdateRegionReq = {
        version: current.version,
        name: form.name.trim(),
        sortOrder: form.sortOrder,
        remark: form.remark.trim() || undefined,
      }
      await api.systemRegion.update({
        params: { id: current.id },
        body,
      })
      return { mode: 'update', name: body.name }
    }
    const body: CreateRegionReq = {
      parentId: form.parentId || '0',
      code: form.code.trim(),
      name: form.name.trim(),
      level: form.level,
      status: form.status,
      sortOrder: form.sortOrder,
      remark: form.remark.trim() || undefined,
    }
    await api.systemRegion.create({ body })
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
      label-width="110"
    >
      <NFormItem v-if="!editing" :label="t('region.parentRegion')">
        <span>
          {{
            parentRegion
              ? `${parentRegion.name} (${parentRegion.code})`
              : t('dataPage.region.rootProvinceParent')
          }}
        </span>
      </NFormItem>
      <NFormItem v-if="!editing" :label="t('region.level')" path="level">
        <NSelect
          v-model:value="form.level"
          :options="allowedChildLevels"
        />
      </NFormItem>
      <NFormItem
        :label="t('region.code')"
        path="code"
        :feedback="editing ? undefined : codeRuleHint"
      >
        <NInput
          v-model:value="form.code"
          :disabled="Boolean(editing)"
          :placeholder="t('dataPage.region.codePlaceholder')"
        />
      </NFormItem>
      <NFormItem :label="t('region.name')" path="name">
        <NInput v-model:value="form.name" :placeholder="t('dataPage.region.namePlaceholder')" />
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
          :placeholder="t('dataPage.region.remarkPlaceholder')"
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
