import { ref } from 'vue'
import { defineStore } from 'pinia'
import type { RouteLocationNormalizedLoaded } from 'vue-router'

export interface TabItem {
  key: string
  path: string
  fullPath: string
  title: string
  icon?: string
  closable: boolean
}

const HOME_TAB: TabItem = {
  key: '/home',
  path: '/home',
  fullPath: '/home',
  title: 'Dashboard',
  icon: 'i-tabler-layout-dashboard',
  closable: false,
}

export const useTabsStore = defineStore('tabs', () => {
  const tabs = ref<TabItem[]>([
    { ...HOME_TAB },
  ])
  const activeKey = ref<string>(HOME_TAB.key)

  function addTab(route: RouteLocationNormalizedLoaded): void {
    if (route.meta.hideTab === true || route.path === '/login') {
      return
    }
    const key = route.path
    activeKey.value = key
    const title
      = typeof route.meta.title === 'string' && route.meta.title.length > 0
        ? route.meta.title
        : route.path
    const icon = typeof route.meta.icon === 'string'
      ? route.meta.icon
      : undefined
    const existing = tabs.value.find(tab => tab.key === key)
    if (existing) {
      existing.fullPath = route.fullPath
      existing.title = title
      if (icon)
        existing.icon = icon
      return
    }
    tabs.value.push({
      key,
      path: route.path,
      fullPath: route.fullPath,
      title,
      icon,
      closable: key !== HOME_TAB.key,
    })
  }

  function closeTab(key: string): string | null {
    const idx = tabs.value.findIndex(tab => tab.key === key)
    if (idx < 0 || !tabs.value[idx]?.closable) {
      return null
    }
    tabs.value.splice(idx, 1)
    if (activeKey.value === key) {
      const next = tabs.value[idx] ?? tabs.value[idx - 1] ?? HOME_TAB
      activeKey.value = next.key
      return next.fullPath
    }
    return null
  }

  function closeLeftTabs(anchorKey: string): string | null {
    const anchorIdx = tabs.value.findIndex(tab => tab.key === anchorKey)
    if (anchorIdx <= 0)
      return null
    tabs.value = tabs.value.filter(
      (tab, idx) => !tab.closable || idx >= anchorIdx,
    )
    if (!tabs.value.some(tab => tab.key === activeKey.value)) {
      const next = tabs.value.find(tab => tab.key === anchorKey) ?? HOME_TAB
      activeKey.value = next.key
      return next.fullPath
    }
    return null
  }

  function closeRightTabs(anchorKey: string): string | null {
    const anchorIdx = tabs.value.findIndex(tab => tab.key === anchorKey)
    if (anchorIdx < 0 || anchorIdx >= tabs.value.length - 1)
      return null
    tabs.value = tabs.value.filter(
      (tab, idx) => !tab.closable || idx <= anchorIdx,
    )
    if (!tabs.value.some(tab => tab.key === activeKey.value)) {
      const next = tabs.value.find(tab => tab.key === anchorKey) ?? HOME_TAB
      activeKey.value = next.key
      return next.fullPath
    }
    return null
  }

  function closeOtherTabs(keepKey: string): string | null {
    tabs.value = tabs.value.filter(
      tab => !tab.closable || tab.key === keepKey,
    )
    if (!tabs.value.some(tab => tab.key === activeKey.value)) {
      const next = tabs.value.find(tab => tab.key === keepKey) ?? HOME_TAB
      activeKey.value = next.key
      return next.fullPath
    }
    return null
  }

  function closeAllTabs(): string {
    tabs.value = [
      { ...HOME_TAB },
    ]
    activeKey.value = HOME_TAB.key
    return HOME_TAB.fullPath
  }

  function resetTabs(): void {
    tabs.value = [
      { ...HOME_TAB },
    ]
    activeKey.value = HOME_TAB.key
  }

  return {
    tabs,
    activeKey,
    addTab,
    closeTab,
    closeLeftTabs,
    closeRightTabs,
    closeOtherTabs,
    closeAllTabs,
    resetTabs,
  }
})
