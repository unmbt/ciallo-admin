<script setup lang="ts">
import { computed } from 'vue'
import { useRoute } from 'vue-router'
import { useAuthStore } from '../store/auth'

const route = useRoute()
const authStore = useAuthStore()

const title = computed<string>(() => route.meta.title ?? 'Ciallo Admin')

async function handleRetryAuth(): Promise<void> {
  await authStore.fetchCurrentUser()
}
</script>

<template>
  <div class="min-h-screen flex flex-col bg-[#f5f7fb]">
    <van-nav-bar :title="title" fixed placeholder safe-area-inset-top />
    <div
      v-if="authStore.lastAuthError"
      class="flex items-center justify-between gap-2 bg-[#fff7e6] px-3 py-2 text-xs text-[#d46b08]"
      role="alert"
    >
      <span class="flex-1 leading-snug">{{ authStore.lastAuthError }}</span>
      <van-button
        size="mini"
        type="warning"
        plain
        :loading="authStore.loading"
        @click="handleRetryAuth"
      >
        Retry
      </van-button>
    </div>
    <main class="flex-1 pb-[56px]">
      <router-view />
    </main>
    <van-tabbar route fixed placeholder safe-area-inset-bottom>
      <van-tabbar-item replace to="/home" icon="home-o">
        Home
      </van-tabbar-item>
      <van-tabbar-item replace to="/directory" icon="apps-o">
        Directory
      </van-tabbar-item>
      <van-tabbar-item replace to="/files" icon="photo-o">
        Files
      </van-tabbar-item>
      <van-tabbar-item replace to="/monitor" icon="chart-trending-o">
        Monitor
      </van-tabbar-item>
      <van-tabbar-item replace to="/profile" icon="user-o">
        Profile
      </van-tabbar-item>
    </van-tabbar>
  </div>
</template>
