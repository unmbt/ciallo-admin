<script setup lang="ts">
const router = useRouter()
const { t } = useI18n()
</script>

<template>
  <div class="min-h-screen w-full flex-center bg-layout p-6">
    <NResult
      status="403"
      :title="t('layout.forbiddenTitle')"
      :description="t('layout.forbiddenSubtitle')"
    >
      <template #footer>
        <NSpace justify="center">
          <NButton @click="router.back()">
            {{ t('layout.backPrev') }}
          </NButton>
          <NButton type="primary" @click="router.push('/home')">
            {{ t('layout.backHome') }}
          </NButton>
        </NSpace>
      </template>
    </NResult>
  </div>
</template>

<route lang="yaml">
meta:
  layout: blank
  public: true
  hideTab: true
</route>
