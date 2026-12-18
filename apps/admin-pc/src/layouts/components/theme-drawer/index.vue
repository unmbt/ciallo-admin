<script setup lang="ts">
import type { SelectOption } from 'naive-ui'
import { showSuccessMessage } from '@/api/ui-bridge'
import { SUPPORTED_LOCALES } from '@/locales'
import type { AppLocale } from '@/locales'
import { useThemeStore } from '@/stores/theme'
import { THEME_COLOR_PRESETS } from '@/theme/settings'
import type { PageAnimateMode, TabMode, ThemeScheme } from '@/theme/vars'

defineProps<{
  show: boolean
}>()

const emit = defineEmits<{
  (e: 'update:show', value: boolean): void
}>()

const { t } = useI18n()
const themeStore = useThemeStore()

const animateModeOptions = computed<SelectOption[]>(() => [
  { label: 'Fade Slide', value: 'fade-slide' },
  { label: 'Fade', value: 'fade' },
  { label: 'Fade Bottom', value: 'fade-bottom' },
  { label: 'Fade Scale', value: 'fade-scale' },
  { label: 'None', value: 'none' },
])

const schemeOptions = computed<{ label: string, value: ThemeScheme }[]>(() => [
  {
    label: t('settings.schemeLight'),
    value: 'light',
  },
  {
    label: t('settings.schemeDark'),
    value: 'dark',
  },
  {
    label: t('settings.schemeAuto'),
    value: 'auto',
  },
])

const tabModeOptions = computed<{ label: string, value: TabMode }[]>(() => [
  {
    label: t('settings.tabStyleCard'),
    value: 'card',
  },
  {
    label: t('settings.tabStyleChrome'),
    value: 'chrome',
  },
])

function handleReset(): void {
  themeStore.resetTheme()
  showSuccessMessage(t('settings.resetSuccess'))
}
</script>

<template>
  <NDrawer
    :show="show"
    :width="360"
    @update:show="(v: boolean) => emit('update:show', v)"
  >
    <NDrawerContent :title="t('settings.title')" closable>
      <div class="flex flex-col gap-4">
        <!-- Theme Scheme -->
        <section class="flex flex-col gap-2">
          <div class="text-sm font-medium text-text-1">
            {{ t('settings.themeScheme') }}
          </div>
          <div class="segmented">
            <button
              v-for="item in schemeOptions"
              :key="item.value"
              type="button"
              class="segmented__item"
              :class="{ 'is-active': themeStore.themeScheme === item.value }"
              @click="themeStore.setThemeScheme(item.value)"
            >
              {{ item.label }}
            </button>
          </div>
        </section>

        <!-- Language -->
        <section class="flex flex-col gap-2">
          <div class="text-sm font-medium text-text-1">
            {{ t('layout.switchLanguage') }}
          </div>
          <div class="segmented">
            <button
              v-for="item in SUPPORTED_LOCALES"
              :key="item.value"
              type="button"
              class="segmented__item"
              :class="{ 'is-active': themeStore.locale === item.value }"
              @click="themeStore.setLocale(item.value as AppLocale)"
            >
              {{ item.label }}
            </button>
          </div>
        </section>

        <NDivider class="!my-1" />

        <!-- Primary Color Presets -->
        <section class="flex flex-col gap-2.5">
          <div class="text-sm font-medium text-text-1">
            {{ t('settings.themeColor') }}
          </div>
          <div class="grid grid-cols-4 gap-2">
            <button
              v-for="preset in THEME_COLOR_PRESETS"
              :key="preset.name"
              type="button"
              class="h-8 rounded-md flex-center border-2 transition-transform hover:scale-105 cursor-pointer"
              :style="{
                backgroundColor: preset.color,
                borderColor:
                  themeStore.themeColor.toLowerCase() === preset.color.toLowerCase()
                    ? 'rgb(var(--text-1-color))'
                    : 'transparent',
              }"
              :title="preset.name"
              @click="themeStore.updateThemeColors('primary', preset.color)"
            >
              <div
                v-if="themeStore.themeColor.toLowerCase() === preset.color.toLowerCase()"
                class="i-tabler-check text-white text-sm"
              />
            </button>
          </div>
          <div class="flex items-center justify-between gap-3">
            <span class="shrink-0 whitespace-nowrap text-sm text-text-2">{{ t('settings.customColor') }}</span>
            <NColorPicker
              :value="themeStore.themeColor"
              :show-alpha="false"
              class="!w-40"
              size="small"
              @update:value="(c: string) => themeStore.updateThemeColors('primary', c)"
            />
          </div>
        </section>

        <!-- Border Radius -->
        <section class="flex flex-col gap-1.5">
          <div class="flex-between text-sm">
            <span class="text-text-2">{{ t('settings.borderRadius') }}</span>
            <span class="font-mono text-text-3">{{ themeStore.themeRadius }}px</span>
          </div>
          <NSlider v-model:value="themeStore.themeRadius" :min="0" :max="16" :step="1" />
        </section>

        <NDivider class="!my-1" />

        <!-- Layout & Animation -->
        <section class="flex flex-col gap-3">
          <div class="flex-between">
            <span class="text-sm text-text-2">{{ t('settings.showTabs') }}</span>
            <NSwitch v-model:value="themeStore.showTabs" />
          </div>
          <div v-if="themeStore.showTabs" class="flex flex-col gap-2">
            <span class="text-sm text-text-2">{{ t('settings.tabStyle') }}</span>
            <div class="segmented">
              <button
                v-for="item in tabModeOptions"
                :key="item.value"
                type="button"
                class="segmented__item"
                :class="{ 'is-active': themeStore.tabMode === item.value }"
                @click="themeStore.tabMode = item.value"
              >
                {{ item.label }}
              </button>
            </div>
          </div>
          <div class="flex-between">
            <span class="text-sm text-text-2">Breadcrumb</span>
            <NSwitch v-model:value="themeStore.showBreadcrumb" />
          </div>
          <div class="flex-between">
            <span class="text-sm text-text-2">{{ t('settings.animateEnabled') }}</span>
            <NSwitch v-model:value="themeStore.pageAnimate" />
          </div>
          <div v-if="themeStore.pageAnimate" class="flex-between gap-3">
            <span class="text-sm text-text-2">{{ t('settings.animateMode') }}</span>
            <NSelect
              :value="themeStore.pageAnimateMode"
              :options="animateModeOptions"
              size="small"
              class="w-36"
              @update:value="(v: PageAnimateMode) => { themeStore.pageAnimateMode = v }"
            />
          </div>
        </section>

        <NDivider class="!my-1" />

        <!-- Auxiliary Modes -->
        <section class="flex flex-col gap-3">
          <div class="text-sm font-medium text-text-1">
            {{ t('settings.auxiliaryMode') }}
          </div>
          <div class="flex-between">
            <span class="text-sm text-text-2">{{ t('settings.grayscale') }}</span>
            <NSwitch v-model:value="themeStore.grayscale" />
          </div>
          <div class="flex-between">
            <span class="text-sm text-text-2">{{ t('settings.colorWeakness') }}</span>
            <NSwitch v-model:value="themeStore.colorWeakness" />
          </div>
        </section>

        <NDivider class="!my-1" />

        <!-- Watermark -->
        <section class="flex flex-col gap-3">
          <div class="text-sm font-medium text-text-1">
            {{ t('settings.watermark') }}
          </div>
          <div class="flex-between">
            <span class="text-sm text-text-2">{{ t('settings.watermarkVisible') }}</span>
            <NSwitch v-model:value="themeStore.watermark.visible" />
          </div>
          <template v-if="themeStore.watermark.visible">
            <div class="flex-between">
              <span class="text-sm text-text-2">{{ t('settings.watermarkUserName') }}</span>
              <NSwitch
                :value="themeStore.watermark.enableUserName"
                @update:value="themeStore.setWatermarkEnableUserName"
              />
            </div>
            <div class="flex-between">
              <span class="text-sm text-text-2">{{ t('settings.watermarkTime') }}</span>
              <NSwitch
                :value="themeStore.watermark.enableTime"
                @update:value="themeStore.setWatermarkEnableTime"
              />
            </div>
            <NInput
              v-model:value="themeStore.watermark.text"
              size="small"
              :placeholder="t('settings.watermarkText')"
            />
          </template>
        </section>
      </div>

      <template #footer>
        <NButton block secondary @click="handleReset">
          {{ t('settings.resetDefaults') }}
        </NButton>
      </template>
    </NDrawerContent>
  </NDrawer>
</template>

<style scoped>
.segmented {
  display: flex;
  width: 100%;
  padding: 3px;
  gap: 2px;
  border-radius: 8px;
  background: rgb(var(--fill-color));
  border: 1px solid rgb(var(--line-color));
}
.segmented__item {
  flex: 1;
  height: 30px;
  border: 0;
  border-radius: 6px;
  background: transparent;
  color: rgb(var(--text-2-color));
  font-size: 13px;
  cursor: pointer;
  transition: all 0.2s;
}
.segmented__item:hover {
  color: rgb(var(--primary-color));
}
.segmented__item.is-active {
  background: rgb(var(--container-bg-color));
  color: rgb(var(--primary-color));
  font-weight: 600;
  box-shadow: 0 1px 3px rgb(0 0 0 / 0.12);
}
</style>
