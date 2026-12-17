<script setup lang="ts">
import { Icon } from '@iconify/vue'
import { computed, ref, watch } from 'vue'
import {
  detectIconCollection,
  isCollectionLoaded,
  loadIconCollection,
  normalizeIconifyName,
} from '@/utils/icon-loader'

defineOptions({
  name: 'DynamicIcon',
})

const props = withDefaults(
  defineProps<{
    /** Legacy/primary icon prop (supports `i-tabler-xxx`, `i-carbon-xxx`, `i-line-md-xxx`, `tabler:xxx`, or bare name) */
    name?: string | null
    /** Alias prop compatible with demo-starter `<DynamicIcon icon="tabler:..." />` */
    icon?: string | null
    /** Explicit icon size in px or CSS length (defaults to 1em when omitted so parent font-size works) */
    size?: number | string
  }>(),
  {
    name: '',
    icon: '',
    size: undefined,
  },
)

const resolvedIcon = computed(() => normalizeIconifyName(props.name || props.icon))
const activeCollection = computed(() => detectIconCollection(resolvedIcon.value))

const isReady = ref(false)

watch(
  activeCollection,
  async (collection) => {
    if (!collection) {
      isReady.value = Boolean(resolvedIcon.value)
      return
    }
    if (isCollectionLoaded(collection)) {
      isReady.value = true
      return
    }
    isReady.value = false
    try {
      await loadIconCollection(collection)
      isReady.value = true
    }
    catch {
      isReady.value = false
    }
  },
  { immediate: true },
)

const sizeStyle = computed(() => {
  if (props.size === undefined)
    return undefined
  const val = typeof props.size === 'number'
    ? `${props.size}px`
    : props.size
  return {
    width: val,
    height: val,
    fontSize: val,
  }
})
</script>

<template>
  <Icon
    v-if="isReady && resolvedIcon"
    :icon="resolvedIcon"
    :style="sizeStyle"
    class="inline-block h-1em w-1em shrink-0 align-middle"
    aria-hidden="true"
  />
  <svg
    v-else
    :style="sizeStyle"
    viewBox="0 0 24 24"
    fill="none"
    stroke="currentColor"
    stroke-width="1.8"
    stroke-linecap="round"
    stroke-linejoin="round"
    class="inline-block h-1em w-1em shrink-0 align-middle opacity-60"
    aria-hidden="true"
  >
    <circle cx="12" cy="12" r="3" />
  </svg>
</template>
