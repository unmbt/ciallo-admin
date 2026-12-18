<script setup lang="ts">
import { useClipboard } from '@vueuse/core'
import { loadTablerIconNames } from '@/utils'
import {
  CATEGORIES,
  CHINESE_KEYWORD_MAP,
  FEATURED_ICONS,
  formatIconName,
  normalizeIconName,
} from './data'
import type { IconPickerModalParams, IconStyle } from './types'

defineOptions({
  name: 'IconPickerView',
})

const props = withDefaults(
  defineProps<{
    modelValue?: string
    format?: 'class' | 'colon'
    pageSize?: number
    params?: IconPickerModalParams
  }>(),
  {
    modelValue: '',
    format: 'class',
    pageSize: 60,
  },
)

const emit = defineEmits<{
  (e: 'update:modelValue', val: string): void
  (e: 'confirm', val: string): void
  (e: 'cancel'): void
  (e: 'close', val?: string): void
}>()

const { t } = useI18n()
const message = useMessage()
const { copy, copied } = useClipboard()

const effectiveIcon = computed(() => props.params?.currentIcon ?? props.modelValue ?? '')
const effectiveFormat = computed(() => props.params?.format ?? props.format ?? 'class')

const loading = ref(true)
const allIcons = ref<string[]>([])
const searchKeyword = ref('')
const activeCategory = ref('featured')
const activeStyle = ref<IconStyle>('all')
const currentPage = ref(1)
const selectedIcon = ref(normalizeIconName(effectiveIcon.value))

watch(effectiveIcon, (val) => {
  selectedIcon.value = normalizeIconName(val)
})

onMounted(async () => {
  loading.value = true
  try {
    allIcons.value = await loadTablerIconNames()
  }
  finally {
    loading.value = false
  }
})

watch([searchKeyword, activeCategory, activeStyle], () => {
  currentPage.value = 1
})

const parsedSearchTokens = computed(() => {
  const raw = searchKeyword.value.trim().toLowerCase()
  if (!raw)
    return []

  const tokens = new Set<string>()
  tokens.add(raw)

  for (const [cnKey, enTokens] of Object.entries(CHINESE_KEYWORD_MAP)) {
    if (raw.includes(cnKey) || cnKey.includes(raw)) {
      enTokens.forEach(token => tokens.add(token))
    }
  }

  return Array.from(tokens)
})

const filteredIcons = computed(() => {
  let list: string[] = []

  if (activeCategory.value === 'featured') {
    list = [...FEATURED_ICONS]
  }
  else if (activeCategory.value === 'all') {
    list = allIcons.value
  }
  else {
    const cat = CATEGORIES.find(c => c.key === activeCategory.value)
    if (cat?.keywords && cat.keywords.length > 0) {
      const kws = cat.keywords
      list = allIcons.value.filter(name => kws.some(kw => name.includes(kw)))
    }
    else {
      list = allIcons.value
    }
  }

  if (activeStyle.value === 'outline') {
    list = list.filter(name => !name.endsWith('-filled'))
  }
  else if (activeStyle.value === 'filled') {
    list = list.filter(name => name.endsWith('-filled'))
  }

  const tokens = parsedSearchTokens.value
  if (tokens.length > 0) {
    list = list.filter((name) => {
      const lower = name.toLowerCase()
      return tokens.some(token => lower.includes(token))
    })
  }

  return list
})

const pagedIcons = computed(() => {
  const start = (currentPage.value - 1) * props.pageSize
  return filteredIcons.value.slice(start, start + props.pageSize)
})

function handleSelect(name: string): void {
  selectedIcon.value = name
}

function handleDblClick(name: string): void {
  selectedIcon.value = name
  handleConfirm()
}

async function handleCopy(): Promise<void> {
  if (!selectedIcon.value)
    return
  const formatted = formatIconName(selectedIcon.value, effectiveFormat.value)
  await copy(formatted)
  message.success(t('components.iconPicker.copiedToast', { val: formatted }))
}

function handleClearSelection(): void {
  selectedIcon.value = ''
}

function handleConfirm(): void {
  const formatted = selectedIcon.value
    ? formatIconName(selectedIcon.value, effectiveFormat.value)
    : ''
  emit('update:modelValue', formatted)
  emit('confirm', formatted)
  emit('close', formatted)
}

function handleCancel(): void {
  emit('cancel')
  emit('close')
}
</script>

<template>
  <div class="flex flex-col select-none gap-3.5">
    <div class="flex flex-wrap items-center justify-between gap-3">
      <div class="min-w-260px flex-1">
        <NInput
          v-model:value="searchKeyword"
          :placeholder="t('components.iconPicker.searchPlaceholder')"
          clearable
          size="medium"
        >
          <template #prefix>
            <DynamicIcon name="i-tabler-search" :size="16" class="mr-1 text-text-3" />
          </template>
        </NInput>
      </div>

      <div class="flex items-center gap-3">
        <NRadioGroup v-model:value="activeStyle" size="small">
          <NRadioButton value="all">
            {{ t('components.iconPicker.styleAll') }}
          </NRadioButton>
          <NRadioButton value="outline">
            {{ t('components.iconPicker.styleOutline') }}
          </NRadioButton>
          <NRadioButton value="filled">
            {{ t('components.iconPicker.styleFilled') }}
          </NRadioButton>
        </NRadioGroup>

        <span class="border border-line rounded-md bg-fill px-2.5 py-1 text-sm text-text-3 font-mono">
          {{ filteredIcons.length > 0 ? t('components.iconPicker.count', { n: filteredIcons.length }) : t('components.iconPicker.noMatch') }}
        </span>
      </div>
    </div>

    <div class="flex items-center gap-1.5 overflow-x-auto pb-1">
      <button
        v-for="cat in CATEGORIES"
        :key="cat.key"
        type="button"
        class="inline-flex cursor-pointer items-center gap-1.5 whitespace-nowrap border rounded-lg px-3 py-1.5 text-sm transition-all duration-150"
        :class="
          activeCategory === cat.key
            ? 'bg-primary text-white border-primary shadow-sm font-medium'
            : 'bg-fill text-text-2 border-line hover:text-primary hover:border-primary'
        "
        @click="activeCategory = cat.key"
      >
        <DynamicIcon v-if="cat.icon" :icon="cat.icon" :size="15" />
        <span>{{ t(`components.iconPicker.categories.${cat.key}`) }}</span>
      </button>
    </div>

    <NSpin :show="loading">
      <div
        v-if="pagedIcons.length > 0"
        class="grid grid-cols-6 max-h-380px min-h-340px gap-2.5 overflow-y-auto border border-line rounded-xl bg-fill p-2 md:grid-cols-10 sm:grid-cols-8"
      >
        <div
          v-for="name in pagedIcons"
          :key="name"
          class="group relative flex flex-col cursor-pointer items-center justify-center border rounded-xl p-2 text-center transition-all duration-150"
          :class="
            selectedIcon === name
              ? 'border-primary bg-primary/10 text-primary shadow-sm'
              : 'border-line bg-container hover:border-primary/60 hover:bg-fill-hover'
          "
          :title="name"
          @click="handleSelect(name)"
          @dblclick="handleDblClick(name)"
        >
          <div
            v-if="selectedIcon === name"
            class="absolute right-1 top-1 h-4 w-4 flex items-center justify-center rounded-full bg-primary text-white"
          >
            <DynamicIcon name="i-tabler-check" :size="11" />
          </div>

          <div class="mb-1 h-8 w-8 flex items-center justify-center">
            <DynamicIcon :icon="`tabler:${name}`" :size="22" />
          </div>

          <span
            class="w-full truncate text-xs leading-tight transition-colors"
            :class="selectedIcon === name ? 'text-primary font-medium' : 'text-text-2 group-hover:text-primary'"
          >
            {{ name }}
          </span>
        </div>
      </div>

      <div
        v-else-if="!loading"
        class="min-h-340px flex flex-col items-center justify-center border border-line rounded-xl border-dashed bg-fill p-8"
      >
        <NEmpty :description="t('components.iconPicker.emptyDesc')">
          <template #extra>
            <NButton
              size="small"
              secondary
              @click="searchKeyword = ''; activeCategory = 'all'; activeStyle = 'all'"
            >
              {{ t('components.iconPicker.clearFilters') }}
            </NButton>
          </template>
        </NEmpty>
      </div>
    </NSpin>

    <div v-if="filteredIcons.length > pageSize" class="flex justify-center py-1">
      <NPagination
        v-model:page="currentPage"
        :page-size="pageSize"
        :item-count="filteredIcons.length"
        size="small"
        show-quick-jumper
      />
    </div>

    <div class="flex flex-wrap items-center justify-between gap-3 border-t border-line pt-3">
      <div class="min-h-42px flex items-center gap-3">
        <template v-if="selectedIcon">
          <div class="h-10 w-10 flex shrink-0 items-center justify-center border border-primary/40 rounded-lg bg-primary/10 text-primary">
            <DynamicIcon :icon="`tabler:${selectedIcon}`" :size="24" />
          </div>
          <div class="flex flex-col">
            <div class="flex items-center gap-2">
              <span class="text-sm text-text-1 font-semibold font-mono">
                {{ formatIconName(selectedIcon, effectiveFormat) }}
              </span>
              <NButton
                size="small"
                quaternary
                type="primary"
                @click="handleCopy"
              >
                <template #icon>
                  <DynamicIcon :name="copied ? 'i-tabler-check' : 'i-tabler-copy'" :size="14" />
                </template>
                {{ copied ? t('components.iconPicker.copiedText') : t('components.iconPicker.copyClass') }}
              </NButton>
            </div>
            <span class="text-xs text-text-3">{{ t('components.iconPicker.dblClickHint') }}</span>
          </div>
        </template>
        <template v-else>
          <div class="flex items-center gap-2 text-sm text-text-3">
            <DynamicIcon name="i-tabler-info-circle" :size="16" />
            <span>{{ t('components.iconPicker.notSelectedHint') }}</span>
          </div>
        </template>
      </div>

      <div class="flex items-center gap-2">
        <NButton
          v-if="selectedIcon"
          size="medium"
          quaternary
          @click="handleClearSelection"
        >
          {{ t('components.iconPicker.clearSelection') }}
        </NButton>
        <NButton size="medium" @click="handleCancel">
          {{ t('common.cancel') }}
        </NButton>
        <NButton
          type="primary"
          size="medium"
          :disabled="!selectedIcon"
          @click="handleConfirm"
        >
          {{ t('components.iconPicker.confirmSelect') }}
        </NButton>
      </div>
    </div>
  </div>
</template>
