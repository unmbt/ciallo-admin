<script setup lang="ts">
import { NButton, NSpace } from 'naive-ui'
import { computed } from 'vue'
import { useI18n } from 'vue-i18n'
import { useRouter } from 'vue-router'
import DynamicIcon from './DynamicIcon.vue'

defineOptions({
  name: 'ExceptionBase',
})

const props = withDefaults(
  defineProps<{
    type: ExceptionType
    title?: string
    subtitle?: string
    homePath?: string
  }>(),
  {
    title: '',
    subtitle: '',
    homePath: '/home',
  },
)

export type ExceptionType = '403' | '404' | '500'

const router = useRouter()
const { t, locale } = useI18n()

const iconName = computed(() => {
  if (props.type === '403')
    return 'i-tabler-shield-off'
  if (props.type === '500')
    return 'i-tabler-server-off'
  return 'i-tabler-file-unknown'
})

const resolvedTitle = computed(() => {
  if (props.title)
    return props.title
  if (props.type === '403')
    return t('layout.forbiddenTitle')
  if (props.type === '404')
    return t('layout.notFoundTitle')
  return locale.value === 'zh-CN'
    ? '500 服务异常'
    : '500 Internal Server Error'
})

const resolvedSubtitle = computed(() => {
  if (props.subtitle)
    return props.subtitle
  if (props.type === '403')
    return t('layout.forbiddenSubtitle')
  if (props.type === '404')
    return t('layout.notFoundSubtitle')
  return locale.value === 'zh-CN'
    ? '服务器暂时无法处理您的请求，请稍后重试。'
    : 'The server encountered an unexpected error. Please try again later.'
})
</script>

<template>
  <div class="min-h-420px w-full flex flex-col items-center justify-center gap-5 px-6 py-12 text-center">
    <div class="h-24 w-24 flex items-center justify-center rounded-2xl bg-primary/10 text-primary">
      <DynamicIcon :name="iconName" :size="52" />
    </div>
    <div class="text-5xl font-bold tracking-tight text-text-1 font-mono">
      {{ type }}
    </div>
    <div class="text-lg font-semibold text-text-1">
      {{ resolvedTitle }}
    </div>
    <p class="m-0 max-w-420px text-sm text-text-3 leading-relaxed">
      {{ resolvedSubtitle }}
    </p>
    <NSpace :size="12" class="mt-2">
      <NButton @click="router.back()">
        {{ t('layout.backPrev') }}
      </NButton>
      <NButton type="primary" @click="router.push(homePath)">
        {{ t('layout.backHome') }}
      </NButton>
    </NSpace>
  </div>
</template>
