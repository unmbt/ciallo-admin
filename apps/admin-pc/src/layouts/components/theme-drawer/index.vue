<script setup lang="ts">
import { computed } from 'vue'
import { useI18n } from 'vue-i18n'
import {
  NButton,
  NColorPicker,
  NDivider,
  NDrawer,
  NDrawerContent,
  NInput,
  NRadioButton,
  NRadioGroup,
  NSelect,
  NSlider,
  NSwitch,

} from 'naive-ui'
import type { SelectOption } from 'naive-ui'
import { showSuccessMessage } from '@/api/ui-bridge'
import { SUPPORTED_LOCALES } from '@/locales'
import type { AppLocale } from '@/locales'
import { useThemeStore } from '@/stores/theme'
import { THEME_COLOR_PRESETS } from '@/theme/settings'
import type { PageAnimateMode, ThemeScheme } from '@/theme/vars'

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
          <NRadioGroup
            :value="themeStore.themeScheme"
            class="w-full grid grid-cols-3"
            @update:value="(v: ThemeScheme) => themeStore.setThemeScheme(v)"
          >
            <NRadioButton value="light" class="text-center">
              {{ t('settings.schemeLight') }}
            </NRadioButton>
            <NRadioButton value="dark" class="text-center">
              {{ t('settings.schemeDark') }}
            </NRadioButton>
            <NRadioButton value="auto" class="text-center">
              {{ t('settings.schemeAuto') }}
            </NRadioButton>
          </NRadioGroup>
        </section>

        <!-- Language -->
        <section class="flex flex-col gap-2">
          <div class="text-sm font-medium text-text-1">
            {{ t('layout.switchLanguage') }}
          </div>
          <NRadioGroup
            :value="themeStore.locale"
            class="w-full grid grid-cols-2"
            @update:value="(v: AppLocale) => themeStore.setLocale(v)"
          >
            <NRadioButton
              v-for="item in SUPPORTED_LOCALES"
              :key="item.value"
              :value="item.value"
              class="text-center"
            >
              {{ item.label }}
            </NRadioButton>
          </NRadioGroup>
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
          <div class="flex-between gap-3">
            <span class="text-sm text-text-2">{{ t('settings.customColor') }}</span>
            <NColorPicker
              :value="themeStore.themeColor"
              :show-alpha="false"
              class="w-32"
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
            <span class="text-sm text-text-2">{{ t('layout.tabsMenu') }}</span>
            <NSwitch v-model:value="themeStore.showTabs" />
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
