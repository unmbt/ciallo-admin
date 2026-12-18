import { createPinia, setActivePinia } from 'pinia'
import { afterEach, beforeEach, describe, expect, it } from 'vitest'
import { nextTick } from 'vue'
import { DEFAULT_LOCALE, LOCALE_STORAGE_KEY, setAppLocale } from '@/locales'
import { useAppStore } from '@/stores/app'
import { useThemeStore } from '@/stores/theme'

describe('useAppStore', () => {
  beforeEach(() => {
    window.localStorage.clear()
    document.documentElement.className = ''
    setActivePinia(createPinia())
  })

  afterEach(() => {
    window.localStorage.removeItem(LOCALE_STORAGE_KEY)
    setAppLocale(DEFAULT_LOCALE)
    document.documentElement.className = ''
  })

  it('initializes defaults and toggles siderCollapsed', () => {
    const appStore = useAppStore()
    expect(appStore.siderCollapsed).toBe(false)
    expect(appStore.reloadFlag).toBe(true)

    appStore.setSiderCollapsed(true)
    expect(appStore.siderCollapsed).toBe(true)

    appStore.toggleSider()
    expect(appStore.siderCollapsed).toBe(false)

    appStore.toggleSider()
    expect(appStore.siderCollapsed).toBe(true)
  })

  it('bridges themeMode, setThemeMode, and toggleTheme to useThemeStore', () => {
    const appStore = useAppStore()
    const themeStore = useThemeStore()

    appStore.setThemeMode('dark')
    expect(themeStore.themeScheme).toBe('dark')
    expect(themeStore.darkMode).toBe(true)
    expect(appStore.themeMode).toBe('dark')

    appStore.toggleTheme()
    expect(themeStore.themeScheme).toBe('light')
    expect(themeStore.darkMode).toBe(false)
    expect(appStore.themeMode).toBe('light')

    appStore.themeMode = 'dark'
    expect(themeStore.themeScheme).toBe('dark')
    expect(appStore.themeMode).toBe('dark')

    appStore.setThemeMode('light')
    expect(themeStore.themeScheme).toBe('light')
  })

  it('flips reloadFlag false and restores it to true after nextTick', async () => {
    const appStore = useAppStore()
    expect(appStore.reloadFlag).toBe(true)

    const reloadPromise = appStore.reloadPage()
    expect(appStore.reloadFlag).toBe(false)

    await nextTick()
    await reloadPromise
    expect(appStore.reloadFlag).toBe(true)
  })
})
