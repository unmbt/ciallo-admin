<script setup lang="ts">
import { computed, nextTick, onUnmounted, ref, watch } from 'vue'
import { useI18n } from 'vue-i18n'
import { NInput, NModal } from 'naive-ui'
import type { InputInst } from 'naive-ui'
import DynamicIcon from '@/components/DynamicIcon.vue'
import type { AppMenuItem } from '@/router/menu'

export interface SearchMenuItem {
  key: string
  label: string
  path: string
  iconName?: string
  breadcrumbs: string[]
}

const props = defineProps<{
  show: boolean
  menus: readonly AppMenuItem[]
}>()

const emit = defineEmits<{
  (e: 'update:show', value: boolean): void
  (e: 'select', path: string): void
}>()

const { t } = useI18n()
const inputInstRef = ref<InputInst | null>(null)
const listContainerRef = ref<HTMLElement | null>(null)
const itemRefs = ref<(HTMLElement | null)[]>([])

const keyword = ref('')
const activeIndex = ref(0)

function setItemRef(el: unknown, index: number): void {
  if (el instanceof HTMLElement) {
    itemRefs.value[index] = el
  }
}

function flattenLeaves(
  items: readonly AppMenuItem[],
  parentBreadcrumbs: string[] = [],
): SearchMenuItem[] {
  const result: SearchMenuItem[] = []
  for (const item of items) {
    const chain = [...parentBreadcrumbs, item.label]
    if (item.children && item.children.length > 0) {
      result.push(...flattenLeaves(item.children, chain))
    }
    else if (!item.isExternal) {
      const targetPath = item.path || (item.key.startsWith('/')
        ? item.key
        : '')
      if (targetPath) {
        result.push({
          key: item.key,
          label: item.label,
          path: targetPath,
          iconName: item.iconName,
          breadcrumbs: chain,
        })
      }
    }
  }
  return result
}

const allMenuItems = computed<SearchMenuItem[]>(() => flattenLeaves(props.menus))

const searchResults = computed<SearchMenuItem[]>(() => {
  const q = keyword.value.trim().toLowerCase()
  if (!q)
    return allMenuItems.value
  return allMenuItems.value.filter((item) => {
    return (
      item.label.toLowerCase().includes(q)
      || item.path.toLowerCase().includes(q)
      || item.breadcrumbs.some(b => b.toLowerCase().includes(q))
    )
  })
})

watch(searchResults, () => {
  activeIndex.value = 0
  itemRefs.value = []
})

function closeModal(): void {
  emit('update:show', false)
}

function handleSelect(item: SearchMenuItem): void {
  emit('select', item.path)
  emit('update:show', false)
}

function scrollToActiveItem(): void {
  void nextTick(() => {
    const target = itemRefs.value[activeIndex.value]
    if (target && listContainerRef.value) {
      target.scrollIntoView({ block: 'nearest', behavior: 'smooth' })
    }
  })
}

function handleKeyDown(e: KeyboardEvent): void {
  if (!props.show || e.isComposing)
    return
  if (e.key === 'ArrowDown') {
    e.preventDefault()
    if (searchResults.value.length === 0)
      return
    activeIndex.value = (activeIndex.value + 1) % searchResults.value.length
    scrollToActiveItem()
  }
  else if (e.key === 'ArrowUp') {
    e.preventDefault()
    if (searchResults.value.length === 0)
      return
    activeIndex.value
      = (activeIndex.value - 1 + searchResults.value.length)
        % searchResults.value.length
    scrollToActiveItem()
  }
  else if (e.key === 'Enter') {
    e.preventDefault()
    const current = searchResults.value[activeIndex.value]
    if (current)
      handleSelect(current)
  }
  else if (e.key === 'Escape') {
    e.preventDefault()
    closeModal()
  }
}

watch(
  () => props.show,
  (visible) => {
    if (visible) {
      keyword.value = ''
      activeIndex.value = 0
      window.addEventListener('keydown', handleKeyDown)
      void nextTick(() => {
        inputInstRef.value?.focus()
      })
    }
    else {
      window.removeEventListener('keydown', handleKeyDown)
    }
  },
)

onUnmounted(() => {
  window.removeEventListener('keydown', handleKeyDown)
})
</script>

<template>
  <NModal
    :show="show"
    preset="card"
    :title="t('layout.menuSearchTitle')"
    style="width: 620px; max-width: calc(100vw - 32px)"
    content-style="padding: 0;"
    @update:show="(v: boolean) => emit('update:show', v)"
  >
    <div class="flex flex-col">
      <div class="border-b border-divider p-4">
        <NInput
          ref="inputInstRef"
          v-model:value="keyword"
          size="large"
          clearable
          :placeholder="t('layout.menuSearchPlaceholder')"
        >
          <template #prefix>
            <div class="i-tabler-search mr-1.5 text-lg text-text-3" />
          </template>
        </NInput>
      </div>

      <div
        ref="listContainerRef"
        class="max-h-96 min-h-32 overflow-y-auto p-3 space-y-1.5"
      >
        <template v-if="searchResults.length > 0">
          <div
            v-for="(item, index) in searchResults"
            :key="item.key"
            :ref="(el) => setItemRef(el, index)"
            class="flex cursor-pointer select-none items-center justify-between rounded-lg px-3.5 py-2.5 transition-all duration-150"
            :class="
              index === activeIndex
                ? 'bg-primary text-white shadow-sm'
                : 'bg-transparent text-text-1 hover:bg-fill'
            "
            @click="handleSelect(item)"
            @mouseenter="activeIndex = index"
          >
            <div class="min-w-0 flex flex-1 items-center gap-3">
              <DynamicIcon
                :name="item.iconName || 'i-tabler-file-text'"
                :size="18"
                :class="index === activeIndex ? 'text-white' : 'text-text-2'"
              />
              <div class="min-w-0 flex flex-col">
                <div class="flex items-center gap-1.5 truncate text-14">
                  <template v-if="item.breadcrumbs.length > 1">
                    <span
                      class="truncate"
                      :class="index === activeIndex ? 'text-white/80' : 'text-text-3'"
                    >
                      {{ item.breadcrumbs.slice(0, -1).join(' / ') }}
                    </span>
                    <span :class="index === activeIndex ? 'text-white/60' : 'text-text-4'">/</span>
                  </template>
                  <span
                    class="truncate font-medium"
                    :class="index === activeIndex ? 'text-white' : 'text-text-1'"
                  >
                    {{ item.label }}
                  </span>
                </div>
                <span
                  class="truncate text-xs font-mono"
                  :class="index === activeIndex ? 'text-white/75' : 'text-text-3'"
                >
                  {{ item.path }}
                </span>
              </div>
            </div>

            <div
              class="i-tabler-corner-down-left ml-3 shrink-0 text-base"
              :class="index === activeIndex ? 'text-white' : 'text-text-3'"
            />
          </div>
        </template>

        <div v-else class="flex flex-col items-center justify-center py-10 text-text-3">
          <div class="i-tabler-file-search mb-2 text-4xl text-text-4" />
          <span class="text-sm font-medium">{{ t('layout.menuSearchEmpty') }}</span>
        </div>
      </div>

      <div class="flex flex-wrap select-none items-center gap-4 border-t border-divider px-4 py-2.5 text-sm text-text-3">
        <div class="flex items-center gap-1.5">
          <kbd class="h-5 min-w-5 flex items-center justify-center border border-line rounded bg-fill px-1.5 text-xs text-text-2 font-mono">
            ↵
          </kbd>
          <span>{{ t('layout.menuSearchConfirm') }}</span>
        </div>
        <div class="flex items-center gap-1.5">
          <kbd class="h-5 min-w-5 flex items-center justify-center border border-line rounded bg-fill px-1 text-xs text-text-2 font-mono">
            ↑
          </kbd>
          <kbd class="h-5 min-w-5 flex items-center justify-center border border-line rounded bg-fill px-1 text-xs text-text-2 font-mono">
            ↓
          </kbd>
          <span>{{ t('layout.menuSearchNavigate') }}</span>
        </div>
        <div class="flex items-center gap-1.5">
          <kbd class="h-5 min-w-7 flex items-center justify-center border border-line rounded bg-fill px-1.5 text-xs text-text-2 font-mono">
            ESC
          </kbd>
          <span>{{ t('layout.menuSearchClose') }}</span>
        </div>
        <div class="ml-auto text-xs text-text-4">
          {{ t('layout.menuSearchHint') }}
        </div>
      </div>
    </div>
  </NModal>
</template>
