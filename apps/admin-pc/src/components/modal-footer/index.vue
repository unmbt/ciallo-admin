<script setup lang="ts">
const props = withDefaults(defineProps<{
  /** submit: 取消 + 提交双按钮；close: 仅关闭按钮 */
  mode?: 'submit' | 'close'
  /** 内联面板模式：去除弹窗底部吸附分割线并隐藏取消按钮 */
  inline?: boolean
  /** 左侧/次要按钮文案，默认 submit 模式为“取消”，close 模式为“关闭” */
  cancelText?: string
  /** 主按钮文案 */
  confirmText?: string
  /** 主按钮加载态（默认同时禁用次要按钮） */
  loading?: boolean
  /** 禁用主按钮（如详情加载中或加载失败） */
  disabled?: boolean
  /** 独立控制次要按钮禁用态（未传时跟随 loading） */
  cancelDisabled?: boolean
  /** 是否使用左右分栏底栏（配合 #left 插槽） */
  split?: boolean
}>(), {
  mode: 'submit',
  inline: false,
  confirmText: '提交',
  loading: false,
  disabled: false,
  split: false,
})

const emit = defineEmits<{
  cancel: []
  confirm: []
}>()

const resolvedCancelText = computed(() =>
  props.cancelText ?? (props.mode === 'close'
    ? '关闭'
    : '取消'),
)
const resolvedCancelDisabled = computed(() =>
  props.cancelDisabled ?? props.loading,
)
const containerClass = computed(() => {
  if (props.inline) {
    return props.split
      ? 'flex items-center justify-between gap-2 pt-2'
      : 'flex justify-end gap-2 pt-2'
  }
  return props.split
    ? 'modal-footer--split'
    : 'modal-footer'
})
const showCancelButton = computed(() => !props.inline || props.mode === 'close')
</script>

<template>
  <div :class="containerClass">
    <div v-if="split" class="flex items-center gap-2">
      <slot name="left" />
    </div>

    <div :class="split ? 'flex items-center gap-2' : 'contents'">
      <NButton
        v-if="showCancelButton"
        size="medium"
        :disabled="resolvedCancelDisabled"
        @click="emit('cancel')"
      >
        {{ resolvedCancelText }}
      </NButton>
      <NButton
        v-if="mode === 'submit'"
        type="primary"
        size="medium"
        :loading="loading"
        :disabled="disabled"
        @click="emit('confirm')"
      >
        {{ confirmText }}
      </NButton>
    </div>
  </div>
</template>
