import { computed, effectScope, onScopeDispose, ref, watch } from 'vue'
import { defineStore } from 'pinia'
import { useDateFormat, useNow, usePreferredColorScheme } from '@vueuse/core'
import type { GlobalThemeOverrides } from 'naive-ui'
import {

  DEFAULT_LOCALE,
  isSupportedLocale,
  readStoredLocale,
  setAppLocale,
} from '@/locales'
import type { AppLocale } from '@/locales'
import { themeSettings } from '@/theme/settings'
import type {
  PageAnimateMode,
  TabMode,
  ThemeColor,
  ThemeColorKey,
  ThemeScheme,
  ThemeSetting,
} from '@/theme/vars'
import { useAuthStore } from './auth'
import {
  addThemeVarsToGlobal,
  createThemeToken,
  getNaiveTheme,
  toggleAuxiliaryColorModes,
  toggleCssDarkMode,
} from './themeShared'

function cloneDefaultSettings(): ThemeSetting {
  return {
    ...themeSettings,
    otherColor: { ...themeSettings.otherColor },
    page: { ...themeSettings.page },
    watermark: { ...themeSettings.watermark },
    tokens: {
      light: {
        colors: { ...themeSettings.tokens.light.colors },
        boxShadow: { ...themeSettings.tokens.light.boxShadow },
      },
      dark: {
        colors: { ...themeSettings.tokens.dark.colors },
        boxShadow: themeSettings.tokens.dark.boxShadow
          ? { ...themeSettings.tokens.dark.boxShadow }
          : undefined,
      },
    },
  }
}

export const useThemeStore = defineStore(
  'theme',
  () => {
    const scope = effectScope()
    const osTheme = usePreferredColorScheme()
    const authStore = useAuthStore()

    const themeScheme = ref<ThemeScheme>(themeSettings.themeScheme)
    const themeColor = ref<string>(themeSettings.themeColor)
    const themeRadius = ref<number>(themeSettings.themeRadius)
    const grayscale = ref<boolean>(themeSettings.grayscale)
    const colorWeakness = ref<boolean>(themeSettings.colorWeakness)
    const recommendColor = ref<boolean>(themeSettings.recommendColor)
    const isInfoFollowPrimary = ref<boolean>(themeSettings.isInfoFollowPrimary)
    const otherColor = ref<Omit<ThemeColor, 'primary'>>({ ...themeSettings.otherColor })
    const pageAnimate = ref<boolean>(themeSettings.page.animate)
    const pageAnimateMode = ref<PageAnimateMode>(themeSettings.page.animateMode)
    const watermark = ref({ ...themeSettings.watermark })
    const showTabs = ref<boolean>(true)
    const showBreadcrumb = ref<boolean>(true)
    const tabMode = ref<TabMode>('chrome')
    const locale = ref<AppLocale>(readStoredLocale())

    const customOverrides = ref<GlobalThemeOverrides | undefined>(undefined)

    const { now: watermarkTime, pause: pauseWatermarkTime, resume: resumeWatermarkTime } = useNow({
      controls: true,
    })

    const darkMode = computed<boolean>(() => {
      if (themeScheme.value === 'auto') {
        return osTheme.value === 'dark'
      }
      return themeScheme.value === 'dark'
    })

    const themeColors = computed<ThemeColor>(() => ({
      primary: themeColor.value,
      ...otherColor.value,
      info: isInfoFollowPrimary.value ? themeColor.value : otherColor.value.info,
    }))

    const currentSettings = computed<ThemeSetting>(() => ({
      themeScheme: themeScheme.value,
      grayscale: grayscale.value,
      colorWeakness: colorWeakness.value,
      recommendColor: recommendColor.value,
      themeColor: themeColor.value,
      themeRadius: themeRadius.value,
      otherColor: otherColor.value,
      isInfoFollowPrimary: isInfoFollowPrimary.value,
      page: {
        animate: pageAnimate.value,
        animateMode: pageAnimateMode.value,
      },
      watermark: watermark.value,
      tokens: themeSettings.tokens,
    }))

    const naiveTheme = computed<GlobalThemeOverrides>(() =>
      getNaiveTheme(themeColors.value, currentSettings.value, darkMode.value, customOverrides.value),
    )

    const formattedWatermarkTime = computed(() =>
      useDateFormat(watermarkTime, watermark.value.timeFormat).value,
    )

    const watermarkContent = computed<string>(() => {
      const wm = watermark.value
      const parts: string[] = []
      if (wm.enableUserName && authStore.userInfo?.userName) {
        parts.push(authStore.userInfo.userName)
      }
      else if (wm.text.trim()) {
        parts.push(wm.text.trim())
      }
      if (wm.enableTime) {
        parts.push(formattedWatermarkTime.value)
      }
      return parts.join(' · ') || 'Ciallo Admin'
    })

    function setThemeScheme(scheme: ThemeScheme): void {
      themeScheme.value = scheme
    }

    function toggleThemeScheme(): void {
      const order: ThemeScheme[] = ['light', 'dark', 'auto']
      const idx = order.indexOf(themeScheme.value)
      themeScheme.value = order[(idx + 1) % order.length] ?? 'light'
    }

    function updateThemeColors(key: ThemeColorKey, color: string): void {
      if (key === 'primary') {
        themeColor.value = color
      }
      else {
        otherColor.value = { ...otherColor.value, [key]: color }
      }
    }

    function setLocale(next: AppLocale): void {
      locale.value = isSupportedLocale(next)
        ? next
        : DEFAULT_LOCALE
    }

    function toggleLocale(): void {
      locale.value = locale.value === 'zh-CN'
        ? 'en-US'
        : 'zh-CN'
    }

    function setWatermarkEnableUserName(enable: boolean): void {
      watermark.value.enableUserName = enable
    }

    function setWatermarkEnableTime(enable: boolean): void {
      watermark.value.enableTime = enable
    }

    function setNaiveThemeOverrides(overrides?: GlobalThemeOverrides): void {
      customOverrides.value = overrides
    }

    function resetTheme(): void {
      const defaults = cloneDefaultSettings()
      themeScheme.value = defaults.themeScheme
      themeColor.value = defaults.themeColor
      themeRadius.value = defaults.themeRadius
      grayscale.value = defaults.grayscale
      colorWeakness.value = defaults.colorWeakness
      recommendColor.value = defaults.recommendColor
      isInfoFollowPrimary.value = defaults.isInfoFollowPrimary
      otherColor.value = { ...defaults.otherColor }
      pageAnimate.value = defaults.page.animate
      pageAnimateMode.value = defaults.page.animateMode
      watermark.value = { ...defaults.watermark }
      showTabs.value = true
      showBreadcrumb.value = true
      tabMode.value = 'chrome'
      customOverrides.value = undefined
    }

    scope.run(() => {
      watch(
        darkMode,
        (isDark) => {
          toggleCssDarkMode(isDark)
        },
        { immediate: true },
      )

      watch(
        [grayscale, colorWeakness],
        ([gray, weak]) => {
          toggleAuxiliaryColorModes(gray, weak)
        },
        { immediate: true },
      )

      watch(
        themeColors,
        (colors) => {
          const { themeTokens, darkThemeTokens } = createThemeToken(
            colors,
            themeSettings.tokens,
          )
          addThemeVarsToGlobal(themeTokens, darkThemeTokens)
        },
        { immediate: true },
      )

      watch(
        locale,
        (next) => {
          const safeLocale = isSupportedLocale(next)
            ? next
            : DEFAULT_LOCALE
          if (safeLocale !== next) {
            locale.value = safeLocale
            return
          }
          setAppLocale(safeLocale)
        },
        { immediate: true },
      )

      watch(
        () => [watermark.value.visible, watermark.value.enableTime],
        ([vis, showTime]) => {
          if (vis && showTime) {
            resumeWatermarkTime()
          }
          else {
            pauseWatermarkTime()
          }
        },
        { immediate: true },
      )
    })

    onScopeDispose(() => {
      scope.stop()
    })

    return {
      themeScheme,
      themeColor,
      themeRadius,
      grayscale,
      colorWeakness,
      recommendColor,
      isInfoFollowPrimary,
      otherColor,
      pageAnimate,
      pageAnimateMode,
      watermark,
      showTabs,
      showBreadcrumb,
      tabMode,
      locale,
      darkMode,
      themeColors,
      naiveTheme,
      watermarkContent,
      setThemeScheme,
      toggleThemeScheme,
      updateThemeColors,
      setLocale,
      toggleLocale,
      setWatermarkEnableUserName,
      setWatermarkEnableTime,
      setNaiveThemeOverrides,
      resetTheme,
    }
  },
  {
    persist: {
      key: 'ciallo_pc_theme',
      pick: [
        'themeScheme',
        'themeColor',
        'themeRadius',
        'grayscale',
        'colorWeakness',
        'isInfoFollowPrimary',
        'otherColor',
        'pageAnimate',
        'pageAnimateMode',
        'watermark',
        'showTabs',
        'showBreadcrumb',
        'tabMode',
        'locale',
      ],
    },
  },
)
