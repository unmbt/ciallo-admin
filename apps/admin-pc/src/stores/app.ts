import { computed, nextTick, ref } from 'vue'
import { defineStore } from 'pinia'
import { useThemeStore } from './theme'

export type ThemeMode = 'light' | 'dark'

/**
 * Backward-compatible App store bridged cleanly to `useThemeStore`
 * and persisted via `pinia-plugin-persistedstate`.
 */
export const useAppStore = defineStore(
  'app',
  () => {
    const themeStore = useThemeStore()
    const siderCollapsed = ref<boolean>(false)
    const reloadFlag = ref<boolean>(true)

    const themeMode = computed<ThemeMode>({
      get: () => (themeStore.darkMode ? 'dark' : 'light'),
      set: (mode) => {
        themeStore.setThemeScheme(mode)
      },
    })

    function setThemeMode(mode: ThemeMode): void {
      themeStore.setThemeScheme(mode)
    }

    function toggleTheme(): void {
      themeStore.setThemeScheme(themeStore.darkMode ? 'light' : 'dark')
    }

    function setSiderCollapsed(collapsed: boolean): void {
      siderCollapsed.value = collapsed
    }

    function toggleSider(): void {
      siderCollapsed.value = !siderCollapsed.value
    }

    async function reloadPage(): Promise<void> {
      reloadFlag.value = false
      await nextTick()
      reloadFlag.value = true
    }

    return {
      themeMode,
      siderCollapsed,
      reloadFlag,
      setThemeMode,
      toggleTheme,
      setSiderCollapsed,
      toggleSider,
      reloadPage,
    }
  },
  {
    persist: {
      key: 'ciallo_pc_app',
      pick: ['siderCollapsed'],
    },
  },
)
