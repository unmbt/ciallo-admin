<script setup lang="ts">
import { useAuthStore } from '@/stores/auth'

defineOptions({
  name: 'ProfileModal',
})

const emit = defineEmits<{
  close: []
}>()

const { t } = useI18n()
const authStore = useAuthStore()
</script>

<template>
  <div class="flex flex-col gap-4">
    <NDescriptions
      v-if="authStore.userInfo"
      bordered
      :column="1"
      label-placement="left"
    >
      <NDescriptionsItem :label="t('layout.username')">
        {{ authStore.userInfo.userName }}
      </NDescriptionsItem>
      <NDescriptionsItem :label="t('layout.displayName')">
        {{ authStore.userInfo.nickName }}
      </NDescriptionsItem>
      <NDescriptionsItem :label="t('layout.email')">
        {{ authStore.userInfo.email || '-' }}
      </NDescriptionsItem>
      <NDescriptionsItem :label="t('layout.phone')">
        {{ authStore.userInfo.phone || '-' }}
      </NDescriptionsItem>
      <NDescriptionsItem :label="t('layout.superAdmin')">
        <span class="font-medium" :class="authStore.isSuperAdmin ? 'text-success' : 'text-text-3'">
          {{ authStore.isSuperAdmin ? t('common.yes') : t('common.no') }}
        </span>
      </NDescriptionsItem>
      <NDescriptionsItem :label="t('layout.roles')">
        <NSpace :size="6">
          <span v-for="r in authStore.roles" :key="r" class="font-medium text-info">
            {{ r }}
          </span>
          <span v-if="authStore.roles.length === 0">-</span>
        </NSpace>
      </NDescriptionsItem>
      <NDescriptionsItem :label="t('layout.permissions')">
        {{ t('layout.permissionsCount', { count: authStore.permissions.length }) }}
      </NDescriptionsItem>
    </NDescriptions>
    <ModalFooter mode="close" @cancel="emit('close')" />
  </div>
</template>
