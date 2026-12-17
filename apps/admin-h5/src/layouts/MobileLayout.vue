<script setup lang="ts">
import { computed } from 'vue'
import { useRoute } from 'vue-router'

const route = useRoute()

const title = computed<string>(() => route.meta.title ?? 'Ciallo Admin')
</script>

<template>
  <div class="min-h-screen flex flex-col bg-[#f5f7fb]">
    <van-nav-bar :title="title" fixed placeholder safe-area-inset-top />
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
