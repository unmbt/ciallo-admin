<script setup lang="ts">
import SafeAuthDialog from './components/SafeAuthDialog.vue'
</script>

<template>
  <van-config-provider>
    <router-view />
    <SafeAuthDialog />
  </van-config-provider>
</template>
