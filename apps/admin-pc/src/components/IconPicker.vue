<script setup lang="ts">
import { NButton, NInput, NInputGroup } from 'naive-ui'
import { computed, ref } from 'vue'
import { useI18n } from 'vue-i18n'
import CommonModal from './CommonModal.vue'
import DynamicIcon from './DynamicIcon.vue'
import IconPickerView from './icon-picker/IconPickerView.vue'
import type { CommonModalInstance } from './common-modal/types'
import type { IconPickerModalParams, IconPickerProps } from './icon-picker/types'

export type { IconCategory, IconPickerModalParams, IconPickerProps, IconStyle } from './icon-picker/types'

defineOptions({
  name: 'IconPicker',
})

const props = withDefaults(defineProps<IconPickerProps>(), {
  modelValue: undefined,
  value: undefined,
  placeholder: undefined,
  disabled: false,
  clearable: true,
  format: 'class',
})

const emit = defineEmits<{
  (e: 'update:modelValue', val: string): void
  (e: 'update:value', val: string): void
  (e: 'change', val: string): void
}>()

const { locale, t } = useI18n()
const modalRef = ref<CommonModalInstance | null>(null)

const currentVal = computed(() => props.modelValue ?? props.value ?? '')
const resolvedPlaceholder = computed(() => {
  if (props.placeholder)
    return props.placeholder
  return locale.value === 'zh-CN'
    ? '点击右侧按钮选择图标，或直接输入图标标识'
    : 'Click button to pick an icon or type icon name'
})

function updateValue(val: string): void {
  emit('update:modelValue', val)
  emit('update:value', val)
  emit('change', val)
}

function openModal(): void {
  if (props.disabled)
    return
  modalRef.value?.doOpen<IconPickerModalParams>({
    title: t('rbac.menu.selectIcon'),
    width: 880,
    component: IconPickerView,
    params: {
      currentIcon: currentVal.value,
      format: props.format,
    },
    onClose: (val: unknown) => {
      if (typeof val === 'string') {
        updateValue(val)
      }
    },
  })
}
</script>

<template>
  <div class="w-full">
    <NInputGroup>
      <div
        class="h-34px w-34px flex shrink-0 items-center justify-center border border-r-0 border-line rounded-l-md bg-fill text-text-1 transition-colors"
        :class="{ 'text-primary bg-primary/10 border-primary/40': currentVal }"
      >
        <DynamicIcon v-if="currentVal" :icon="currentVal" :size="18" />
        <DynamicIcon v-else name="i-tabler-photo" :size="16" class="text-text-3" />
      </div>

      <NInput
        :value="currentVal"
        :placeholder="resolvedPlaceholder"
        :disabled="disabled"
        :clearable="clearable"
        class="flex-1"
        @update:value="updateValue"
        @clear="updateValue('')"
      />

      <NButton
        type="primary"
        secondary
        :disabled="disabled"
        size="medium"
        class="px-3"
        @click="openModal"
      >
        <template #icon>
          <DynamicIcon name="i-tabler-grid-dots" :size="16" />
        </template>
        {{ t('rbac.menu.selectIcon') }}
      </NButton>
    </NInputGroup>

    <CommonModal ref="modalRef" />
  </div>
</template>
