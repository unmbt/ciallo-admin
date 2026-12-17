<script setup lang="ts">
import { NCascader } from 'naive-ui'
import { computed, onMounted, ref } from 'vue'
import { useI18n } from 'vue-i18n'
import { api } from '@/api/client'
import type { RegionLookupItem } from '@ciallo-admin/api-client'
import type { CascaderOption } from 'naive-ui'

defineOptions({
  name: 'RegionCascader',
})

const props = withDefaults(
  defineProps<{
    value?: string | null
    placeholder?: string
    clearable?: boolean
    disabled?: boolean
    checkStrategy?: 'all' | 'child'
    maxLevel?: number
  }>(),
  {
    value: null,
    placeholder: undefined,
    clearable: true,
    disabled: false,
    checkStrategy: 'all',
    maxLevel: 5,
  },
)

const emit = defineEmits<{
  (e: 'update:value', value: string | null): void
  (e: 'select', item: RegionLookupItem | null): void
}>()

const { locale } = useI18n()

const resolvedPlaceholder = computed(() => {
  if (props.placeholder)
    return props.placeholder
  return locale.value === 'zh-CN'
    ? '请选择行政区划'
    : 'Select region'
})

const options = ref<CascaderOption[]>([])
const loading = ref(false)
const regionMap = new Map<string, RegionLookupItem>()

function toOption(item: RegionLookupItem): CascaderOption {
  regionMap.set(item.id, item)
  return {
    value: item.id,
    label: `${item.name} (${item.code})`,
    depth: item.level,
    isLeaf: item.level >= props.maxLevel,
  }
}

async function fetchChildren(parentId: string): Promise<CascaderOption[]> {
  const res = await api.safe.lookup.regionPage(
    {
      query: {
        parentId,
        pageNum: 1,
        pageSize: 200,
      },
    },
    {
      meta: { silent: true },
    },
  )
  if (!res.ok)
    return []
  return res.data.records.map(toOption)
}

async function handleLoad(option: CascaderOption): Promise<void> {
  const parentId = String(option.value ?? '0')
  const children = await fetchChildren(parentId)
  option.children = children
  if (children.length === 0) {
    option.isLeaf = true
  }
}

function handleUpdateValue(val: string | null): void {
  emit('update:value', val)
  emit('select', val
    ? (regionMap.get(val) ?? null)
    : null)
}

onMounted(async () => {
  loading.value = true
  try {
    options.value = await fetchChildren('0')
  }
  finally {
    loading.value = false
  }
})
</script>

<template>
  <NCascader
    :value="value"
    :options="options"
    :placeholder="resolvedPlaceholder"
    :clearable="clearable"
    :disabled="disabled"
    :check-strategy="checkStrategy"
    :loading="loading"
    remote
    :on-load="handleLoad"
    @update:value="handleUpdateValue"
  />
</template>
