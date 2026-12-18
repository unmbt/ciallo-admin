<script setup lang="ts">
import { resolveMenuLabel } from '@/locales'

defineOptions({
  name: 'PlaceholderView',
})

const route = useRoute()
const router = useRouter()
const { t } = useI18n()

const pageTitle = computed(() => {
  const fallback = typeof route.meta.title === 'string'
    ? route.meta.title
    : route.path
  return resolveMenuLabel(route.path, fallback, key => t(key))
})

const description = computed(() => t('components.placeholderView.description'))
</script>

<template>
  <NCard :bordered="false" class="shadow-sm">
    <NResult status="info" :title="pageTitle" :description="description">
      <template #footer>
        <div class="flex flex-col items-center justify-center gap-3">
          <span class="font-medium text-info">
            {{ route.path }}
          </span>
          <NButton type="primary" secondary @click="router.push('/home')">
            {{ t('layout.backHome') }}
          </NButton>
        </div>
      </template>
    </NResult>
  </NCard>
</template>
