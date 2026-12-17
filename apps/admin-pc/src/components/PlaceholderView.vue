<script setup lang="ts">
import { NButton, NCard, NResult, NTag } from 'naive-ui'
import { computed } from 'vue'
import { useI18n } from 'vue-i18n'
import { useRoute, useRouter } from 'vue-router'
import { resolveMenuLabel } from '@/locales'

defineOptions({
  name: 'PlaceholderView',
})

const route = useRoute()
const router = useRouter()
const { t, locale } = useI18n()

const pageTitle = computed(() => {
  const fallback = typeof route.meta.title === 'string'
    ? route.meta.title
    : route.path
  return resolveMenuLabel(route.path, fallback, key => t(key))
})

const description = computed(() =>
  locale.value === 'zh-CN'
    ? '该功能模块已在 RBAC 动态路由中注册，可直接扩展业务视图。'
    : 'This feature module is registered in the RBAC router and ready for implementation.',
)
</script>

<template>
  <NCard :bordered="false" class="shadow-sm">
    <NResult status="info" :title="pageTitle" :description="description">
      <template #footer>
        <div class="flex flex-col items-center justify-center gap-3">
          <NTag :bordered="false" type="info">
            {{ route.path }}
          </NTag>
          <NButton type="primary" secondary @click="router.push('/home')">
            {{ t('layout.backHome') }}
          </NButton>
        </div>
      </template>
    </NResult>
  </NCard>
</template>
