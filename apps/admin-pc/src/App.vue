<script setup lang="ts">
import { computed } from 'vue'
import {
  darkTheme,
  NConfigProvider,
  NDialogProvider,
  NLoadingBarProvider,
  NMessageProvider,
  NNotificationProvider,
  NWatermark,
} from 'naive-ui'
import NaiveBridgeHost from '@/components/NaiveBridgeHost.vue'
import SafeAuthModal from '@/components/SafeAuthModal.vue'
import { getNaiveLocale } from '@/locales'
import { useThemeStore } from '@/stores/theme'

const themeStore = useThemeStore()

const naiveTheme = computed(() => (themeStore.darkMode ? darkTheme : null))
const naiveLocaleBundle = computed(() => getNaiveLocale(themeStore.locale))
</script>

<template>
  <NConfigProvider
    :theme="naiveTheme"
    :theme-overrides="themeStore.naiveTheme"
    :locale="naiveLocaleBundle.locale"
    :date-locale="naiveLocaleBundle.dateLocale"
    class="wh-full"
  >
    <NLoadingBarProvider>
      <NDialogProvider>
        <NNotificationProvider>
          <NMessageProvider>
            <NaiveBridgeHost>
              <RouterView />
              <SafeAuthModal />
              <NWatermark
                v-if="themeStore.watermark.visible"
                :content="themeStore.watermarkContent"
                cross
                fullscreen
                :font-size="14"
                :line-height="16"
                :width="320"
                :height="240"
                :x-offset="12"
                :y-offset="60"
                :rotate="-18"
                :z-index="9999"
              />
            </NaiveBridgeHost>
          </NMessageProvider>
        </NNotificationProvider>
      </NDialogProvider>
    </NLoadingBarProvider>
  </NConfigProvider>
</template>
