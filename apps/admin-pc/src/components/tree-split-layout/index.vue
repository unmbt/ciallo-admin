<script setup lang="ts">
const props = withDefaults(defineProps<{
  /** 左侧树卡片标题 */
  title: string
  /** 左侧栏固定宽度（像素，采用静态 UnoCSS 类映射确保产物稳定） */
  siderWidth?: '240' | '300' | '320' | '340'
  /** 是否展示顶部刷新按钮 */
  showRefresh?: boolean
  /** 刷新按钮 loading 状态 */
  refreshLoading?: boolean
  /** 刷新按钮无障碍提示 */
  refreshLabel?: string
  /** 是否展示左侧顶部过滤输入框 */
  showFilter?: boolean
  /** 过滤关键字（v-model:filter） */
  filter?: string
  /** 过滤框占位文本 */
  filterPlaceholder?: string
  /** 右侧是否处于空态（为 true 时展示默认空态引导卡） */
  empty?: boolean
  /** 右侧空态图标类名 */
  emptyIcon?: string
  /** 右侧空态引导文案 */
  emptyText?: string
  /** 右侧容器额外 spacing 类（默认 space-y-4） */
  contentClass?: string
}>(), {
  siderWidth: '320',
  showRefresh: true,
  refreshLoading: false,
  refreshLabel: '刷新',
  showFilter: false,
  filter: '',
  filterPlaceholder: '输入关键字过滤',
  empty: false,
  emptyIcon: 'i-tabler-info-circle',
  emptyText: '请在左侧选择节点',
  contentClass: 'space-y-4',
})

const emit = defineEmits<{
  'refresh': []
  'update:filter': [value: string]
}>()

const GRID_WIDTH_CLASSES: Record<'240' | '300' | '320' | '340', string> = {
  240: 'lg:grid-cols-[240px_minmax(0,1fr)]',
  300: 'lg:grid-cols-[300px_minmax(0,1fr)]',
  320: 'lg:grid-cols-[320px_minmax(0,1fr)]',
  340: 'lg:grid-cols-[340px_minmax(0,1fr)]',
}

const gridClass = computed(() => GRID_WIDTH_CLASSES[props.siderWidth])
</script>

<template>
  <div class="space-y-6">
    <div class="grid grid-cols-1 items-start gap-5" :class="gridClass">
      <!-- 左侧树栏 -->
      <div class="border border-line rounded-xl bg-container p-4 shadow-sm lg:sticky lg:top-4 space-y-3">
        <div class="flex items-center justify-between border-b border-divider pb-2.5">
          <div class="flex items-center gap-2">
            <span class="text-sm text-text-1 font-semibold">{{ title }}</span>
            <slot name="sider-title-extra" />
          </div>
          <div class="flex items-center gap-1">
            <slot name="sider-actions" />
            <NButton
              v-if="showRefresh"
              size="small"
              quaternary
              :loading="refreshLoading"
              :aria-label="refreshLabel"
              :title="refreshLabel"
              @click="emit('refresh')"
            >
              <template #icon>
                <div class="i-tabler-refresh text-sm" />
              </template>
            </NButton>
          </div>
        </div>

        <NInput
          v-if="showFilter"
          :value="filter"
          :placeholder="filterPlaceholder"
          size="small"
          clearable
          @update:value="val => emit('update:filter', val)"
        >
          <template #prefix>
            <div class="i-tabler-search text-sm text-text-3" />
          </template>
        </NInput>

        <slot name="sider" />
      </div>

      <!-- 右侧内容区 -->
      <div class="min-w-0" :class="contentClass">
        <slot v-if="!empty" />
        <slot v-else name="empty">
          <div class="min-h-420px flex flex-col items-center justify-center border border-line rounded-xl bg-container p-8 text-sm text-text-3 shadow-sm">
            <div class="mb-3 text-4xl text-text-4" :class="emptyIcon" />
            <span>{{ emptyText }}</span>
          </div>
        </slot>
      </div>
    </div>

    <slot name="extra" />
  </div>
</template>
