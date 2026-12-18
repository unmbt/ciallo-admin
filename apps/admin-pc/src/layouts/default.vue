<script setup lang="ts">
import { useFullscreen } from '@vueuse/core'
import type { DropdownOption, MenuOption } from 'naive-ui'
import { getNavMenuKey, getRouteKey, normalizePath } from '@web/common'
import { getNaiveUiBridge, requestSafeAuthVerification } from '@/api/ui-bridge'
import {
  AppBreadcrumb,
  MenuSearchModal,
  ThemeDrawer,
} from '@/layouts/components'
import { SUPPORTED_LOCALES } from '@/locales'
import type { AppLocale } from '@/locales'
import {

  convertNavMenus,
  flattenNavMenus,
  getActiveKey,
  getExpandedKeys,
  localizeMenuRouteTitle,
  transformToMenuOptions,
} from '@/router/menu'
import type { AppMenuItem } from '@/router/menu'
import { useAppStore } from '@/stores/app'
import { useAuthStore } from '@/stores/auth'
import { useTabsStore } from '@/stores/tabs'
import { useThemeStore } from '@/stores/theme'

defineOptions({
  name: 'DefaultLayout',
})

const route = useRoute()
const router = useRouter()
const { t } = useI18n()
const appStore = useAppStore()
const authStore = useAuthStore()
const tabsStore = useTabsStore()
const themeStore = useThemeStore()

const { isFullscreen, toggle: toggleFullscreen } = useFullscreen()

const searchModalVisible = ref(false)
const themeDrawerVisible = ref(false)
const profileModalVisible = ref(false)
const expandedKeys = ref<string[]>([])

const effectiveMenuList = computed<AppMenuItem[]>(() =>
  convertNavMenus(authStore.navMenus, key => t(key)),
)

const menuOptions = computed<MenuOption[]>(() =>
  transformToMenuOptions(effectiveMenuList.value),
)

const activeMenuKey = computed<string>(() =>
  getActiveKey(route.path, effectiveMenuList.value),
)

const pageKey = computed<string>(() => getRouteKey({ path: route.path, query: route.query }))

const cacheCurrentPage = computed<boolean>(() => {
  const target = normalizePath(route.path)
  return flattenNavMenus(authStore.navMenus).some(
    menu =>
      menu.menuType === 'MENU'
      && menu.isExternal !== 1
      && menu.keepAlive === 1
      && menu.routePath
      && normalizePath(menu.routePath) === target,
  )
})

const transitionName = computed<string>(() => {
  if (!themeStore.pageAnimate || themeStore.pageAnimateMode === 'none') {
    return ''
  }
  return themeStore.pageAnimateMode
})

watch(
  [
    () => route.path,
    effectiveMenuList,
  ],
  () => {
    const matched = getExpandedKeys(route.path, effectiveMenuList.value)
    if (matched.length > 0) {
      expandedKeys.value = [
        ...new Set([
          ...expandedKeys.value,
          ...matched,
        ]),
      ]
    }
  },
  { immediate: true },
)

function handleMenuSelect(key: string): void {
  const menu = flattenNavMenus(authStore.navMenus).find(
    m => getNavMenuKey(m) === key,
  )
  if (
    menu?.isExternal === 1
    && menu.externalUrl
    && /^https?:\/\//i.test(menu.externalUrl)
  ) {
    window.open(menu.externalUrl, '_blank', 'noopener,noreferrer')
    return
  }
  if (menu?.menuType === 'MENU' && menu.routePath) {
    void router.push(menu.routePath)
    return
  }
  if (key.startsWith('/')) {
    void router.push(key)
  }
}

function handleSearchSelect(path: string): void {
  if (path.startsWith('/') && path !== route.fullPath) {
    void router.push(path)
  }
}

// Global shortcuts: Ctrl+K / Cmd+K and Double-Shift (80..400ms) for Menu Search
let lastShiftTime = 0
function handleGlobalKeyDown(e: KeyboardEvent): void {
  if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'k') {
    e.preventDefault()
    searchModalVisible.value = !searchModalVisible.value
    return
  }
  if (e.key === 'Shift' && !e.ctrlKey && !e.metaKey && !e.altKey) {
    if (e.repeat)
      return
    const now = Date.now()
    if (now - lastShiftTime >= 80 && now - lastShiftTime <= 400) {
      searchModalVisible.value = true
      lastShiftTime = 0
      e.preventDefault()
    }
    else {
      lastShiftTime = now
    }
  }
  else {
    lastShiftTime = 0
  }
}

onMounted(() => {
  window.addEventListener('keydown', handleGlobalKeyDown)
})

onUnmounted(() => {
  window.removeEventListener('keydown', handleGlobalKeyDown)
})

// Language switcher (zh-CN / en-US ONLY)
const localeOptions = computed<DropdownOption[]>(() =>
  SUPPORTED_LOCALES.map(item => ({
    key: item.value,
    label: item.label,
    icon:
      themeStore.locale === item.value
        ? () => h('div', { class: 'i-tabler-check text-primary text-sm' })
        : undefined,
  })),
)

function handleLocaleSelect(key: string | number): void {
  const next = String(key) as AppLocale
  themeStore.setLocale(next)
}

// Theme scheme icon & tooltip
const themeSchemeIcon = computed(() => {
  if (themeStore.themeScheme === 'dark')
    return 'i-tabler-moon'
  if (themeStore.themeScheme === 'auto')
    return 'i-tabler-device-desktop'
  return 'i-tabler-sun'
})

const themeSchemeLabel = computed(() => {
  if (themeStore.themeScheme === 'dark')
    return t('settings.schemeDark')
  if (themeStore.themeScheme === 'auto')
    return t('settings.schemeAuto')
  return t('settings.schemeLight')
})

// User role badge
const userRoleBadge = computed(() => {
  const roleCodes = authStore.roles
  if (authStore.isSuperAdmin || roleCodes.includes('ROLE_SUPER_ADMIN')) {
    return {
      label: t('layout.roleBadgeSuperAdmin'),
      tagClass: 'bg-amber-500/12 text-amber-600 border border-amber-500/25',
      avatarClass: 'bg-amber-500/15 text-amber-600',
    }
  }
  if (roleCodes.includes('ROLE_DEPT_ADMIN')) {
    return {
      label: t('layout.roleBadgeDeptAdmin'),
      tagClass: 'bg-blue-500/12 text-blue-600 border border-blue-500/25',
      avatarClass: 'bg-blue-500/15 text-blue-600',
    }
  }
  if (roleCodes.includes('ROLE_OPERATOR')) {
    return {
      label: t('layout.roleBadgeOperator'),
      tagClass: 'bg-emerald-500/12 text-emerald-600 border border-emerald-500/25',
      avatarClass: 'bg-emerald-500/15 text-emerald-600',
    }
  }
  return {
    label: t('layout.roleBadgeUser'),
    tagClass: 'bg-indigo-500/12 text-indigo-600 border border-indigo-500/25',
    avatarClass: 'bg-indigo-500/15 text-indigo-600',
  }
})

const avatarInitial = computed(() =>
  authStore.displayName.slice(0, 1).toUpperCase(),
)

const userMenuOptions = computed<DropdownOption[]>(() => [
  {
    key: 'profile',
    label: t('layout.profile'),
    icon: () => h('div', { class: 'i-tabler-user text-base' }),
  },
  {
    key: 'safe-auth',
    label: t('layout.safeAuthVerify'),
    icon: () => h('div', { class: 'i-tabler-shield-lock text-base' }),
  },
  {
    key: 'settings',
    label: t('layout.themeSettings'),
    icon: () => h('div', { class: 'i-tabler-palette text-base' }),
  },
  { type: 'divider', key: 'd1' },
  {
    key: 'logout',
    label: t('layout.signOut'),
    icon: () => h('div', { class: 'i-tabler-logout text-base text-error' }),
  },
])

function handleUserMenuSelect(key: string | number): void {
  const action = String(key)
  if (action === 'profile') {
    profileModalVisible.value = true
    return
  }
  if (action === 'safe-auth') {
    void requestSafeAuthVerification({
      detail: t('layout.safeAuthDescription'),
    })
    return
  }
  if (action === 'settings') {
    themeDrawerVisible.value = true
    return
  }
  if (action === 'logout') {
    const dialog = getNaiveUiBridge()?.dialog
    if (dialog) {
      dialog.warning({
        title: t('layout.signOutConfirmTitle'),
        content: t('layout.signOutConfirmContent'),
        positiveText: t('common.confirm'),
        negativeText: t('common.cancel'),
        onPositiveClick: async () => {
          await performLogout()
        },
      })
    }
    else {
      void performLogout()
    }
  }
}

async function performLogout(): Promise<void> {
  await authStore.logout(true)
  tabsStore.resetTabs()
  await router.replace('/login')
}

// Multi-Tab bar & right-click context menu
const tabContextVisible = ref(false)
const tabContextX = ref(0)
const tabContextY = ref(0)
const tabContextTargetKey = ref('')

function localizedTabTitle(path: string, fallback: string): string {
  return localizeMenuRouteTitle(path, fallback, key => t(key))
}

function buildTabActionOptions(targetKey: string): DropdownOption[] {
  const idx = tabsStore.tabs.findIndex(tab => tab.key === targetKey)
  const target = tabsStore.tabs[idx]
  return [
    {
      key: 'reload',
      label: t('layout.tabReload'),
    },
    {
      key: 'close-current',
      label: t('layout.tabCloseCurrent'),
      disabled: !target?.closable,
    },
    {
      key: 'close-left',
      label: t('layout.tabCloseLeft'),
      disabled: idx <= 1,
    },
    {
      key: 'close-right',
      label: t('layout.tabCloseRight'),
      disabled: idx < 0 || idx >= tabsStore.tabs.length - 1,
    },
    {
      key: 'close-others',
      label: t('layout.tabCloseOthers'),
    },
    {
      key: 'close-all',
      label: t('layout.tabCloseAll'),
    },
  ]
}

const contextTabOptions = computed<DropdownOption[]>(() =>
  buildTabActionOptions(tabContextTargetKey.value || tabsStore.activeKey),
)

function openTabContextMenu(e: MouseEvent, key: string): void {
  e.preventDefault()
  tabContextTargetKey.value = key
  tabContextX.value = e.clientX
  tabContextY.value = e.clientY
  tabContextVisible.value = true
}

function executeTabAction(action: string, targetKey: string): void {
  tabContextVisible.value = false
  if (action === 'reload') {
    if (targetKey !== tabsStore.activeKey) {
      const target = tabsStore.tabs.find(tab => tab.key === targetKey)
      if (target)
        void router.push(target.fullPath)
    }
    void appStore.reloadPage()
    return
  }
  if (action === 'close-current') {
    const next = tabsStore.closeTab(targetKey)
    if (next)
      void router.push(next)
    return
  }
  if (action === 'close-left') {
    const next = tabsStore.closeLeftTabs(targetKey)
    if (next)
      void router.push(next)
    return
  }
  if (action === 'close-right') {
    const next = tabsStore.closeRightTabs(targetKey)
    if (next)
      void router.push(next)
    return
  }
  if (action === 'close-others') {
    const next = tabsStore.closeOtherTabs(targetKey)
    if (next)
      void router.push(next)
    return
  }
  if (action === 'close-all') {
    const home = tabsStore.closeAllTabs()
    void router.push(home)
  }
}

function handleTabClose(key: string): void {
  const next = tabsStore.closeTab(key)
  if (next) {
    void router.push(next)
  }
}
</script>

<template>
  <div class="h-screen w-screen flex overflow-hidden bg-layout">
    <!-- Left Sidebar (ported from demo-starter default.vue) -->
    <aside
      class="z-20 h-full flex shrink-0 flex-col select-none border-r border-line bg-container transition-all duration-300"
      :style="{ width: appStore.siderCollapsed ? '64px' : '248px' }"
    >
      <!-- Logo Header -->
      <div
        class="h-16 flex cursor-pointer items-center overflow-hidden border-b border-divider px-4"
        @click="router.push('/home')"
      >
        <div
          class="h-9 w-9 flex shrink-0 items-center justify-center rounded-lg bg-primary text-white font-bold text-sm shadow-sm"
        >
          CA
        </div>
        <div
          v-show="!appStore.siderCollapsed"
          class="ml-3 flex flex-col justify-center min-w-0"
        >
          <span class="truncate text-[15px] text-text-1 font-bold leading-tight tracking-tight">
            {{ t('common.appName') }}
          </span>
          <span class="truncate text-xs text-text-3 leading-tight mt-0.5">
            {{ t('common.appSubTitle') }}
          </span>
        </div>
      </div>

      <!-- Navigation Menu -->
      <div class="flex-1 overflow-y-auto px-2 py-3">
        <NMenu
          v-model:expanded-keys="expandedKeys"
          :value="activeMenuKey"
          :collapsed="appStore.siderCollapsed"
          :collapsed-width="48"
          :collapsed-icon-size="20"
          :options="menuOptions"
          accordion
          @update:value="handleMenuSelect"
        />
      </div>

      <!-- Sider Footer Collapse Trigger -->
      <div class="h-12 flex items-center justify-center border-t border-divider px-2">
        <NButton
          quaternary
          block
          class="text-text-3 hover:text-primary"
          @click="appStore.toggleSider()"
        >
          <template #icon>
            <div
              :class="
                appStore.siderCollapsed
                  ? 'i-line-md-chevron-right'
                  : 'i-line-md-chevron-left'
              "
              class="text-base"
            />
          </template>
          <span v-show="!appStore.siderCollapsed" class="ml-1 text-sm">
            {{ t('layout.collapseSider') }}
          </span>
        </NButton>
      </div>
    </aside>

    <!-- Right Full-Height Column (zero bottom whitespace bug) -->
    <div class="h-full min-w-0 flex flex-1 flex-col overflow-hidden bg-layout">
      <!-- Top Header -->
      <header
        class="z-10 h-16 flex shrink-0 items-center justify-between border-b border-line bg-container px-5 shadow-[var(--header-box-shadow)]"
      >
        <!-- Left: Collapse & Breadcrumb -->
        <div class="flex items-center gap-3 min-w-0">
          <NTooltip trigger="hover">
            <template #trigger>
              <NButton
                circle
                quaternary
                size="small"
                class="text-text-2 hover:text-primary"
                @click="appStore.toggleSider()"
              >
                <template #icon>
                  <div
                    :class="
                      appStore.siderCollapsed
                        ? 'i-line-md-menu-fold-right'
                        : 'i-line-md-menu-fold-left'
                    "
                    class="text-lg"
                  />
                </template>
              </NButton>
            </template>
            <span>
              {{
                appStore.siderCollapsed
                  ? t('layout.expandSider')
                  : t('layout.collapseSider')
              }}
            </span>
          </NTooltip>

          <AppBreadcrumb
            v-if="themeStore.showBreadcrumb"
            :menu-list="effectiveMenuList"
            class="hidden sm:flex"
          />
        </div>

        <!-- Right: Header Actions & User Dropdown -->
        <div class="flex items-center gap-1.5 shrink-0">
          <!-- Menu Search (Ctrl+K / Double-Shift) -->
          <NTooltip trigger="hover">
            <template #trigger>
              <NButton
                circle
                quaternary
                class="text-text-2 hover:text-primary"
                @click="searchModalVisible = true"
              >
                <template #icon>
                  <div class="i-tabler-search text-lg" />
                </template>
              </NButton>
            </template>
            <span>{{ t('layout.menuSearchTooltip') }}</span>
          </NTooltip>

          <!-- Reload Current Page -->
          <NTooltip trigger="hover">
            <template #trigger>
              <NButton
                circle
                quaternary
                class="text-text-2 hover:text-primary"
                @click="appStore.reloadPage()"
              >
                <template #icon>
                  <div class="i-tabler-refresh text-lg" />
                </template>
              </NButton>
            </template>
            <span>{{ t('layout.reloadPage') }}</span>
          </NTooltip>

          <!-- Language Switcher (zh-CN / en-US ONLY) -->
          <NDropdown
            trigger="click"
            :options="localeOptions"
            @select="handleLocaleSelect"
          >
            <NButton circle quaternary class="text-text-2 hover:text-primary">
              <template #icon>
                <div class="i-tabler-language text-lg" />
              </template>
            </NButton>
          </NDropdown>

          <!-- Theme Scheme Cycle (Light / Dark / Auto) -->
          <NTooltip trigger="hover">
            <template #trigger>
              <NButton
                circle
                quaternary
                class="text-text-2 hover:text-primary"
                @click="themeStore.toggleThemeScheme()"
              >
                <template #icon>
                  <div :class="themeSchemeIcon" class="text-lg" />
                </template>
              </NButton>
            </template>
            <span>{{ t('settings.themeScheme') }}: {{ themeSchemeLabel }}</span>
          </NTooltip>

          <!-- Theme Settings Drawer -->
          <NTooltip trigger="hover">
            <template #trigger>
              <NButton
                circle
                quaternary
                class="text-text-2 hover:text-primary"
                @click="themeDrawerVisible = true"
              >
                <template #icon>
                  <div class="i-tabler-palette text-lg" />
                </template>
              </NButton>
            </template>
            <span>{{ t('layout.themeSettings') }}</span>
          </NTooltip>

          <!-- Notifications Popover -->
          <NPopover trigger="click" placement="bottom-end">
            <template #trigger>
              <NButton circle quaternary class="text-text-2 hover:text-primary">
                <template #icon>
                  <NBadge :value="0" :max="99" color="rgb(var(--primary-color))">
                    <div class="i-tabler-bell text-lg" />
                  </NBadge>
                </template>
              </NButton>
            </template>
            <div class="w-72 p-2 space-y-3">
              <div class="flex items-center justify-between border-b border-divider pb-2">
                <span class="text-sm text-text-1 font-bold">
                  {{ t('layout.notifications') }}
                </span>
                <span class="text-xs text-text-3">
                  {{ t('layout.notificationsCount', { count: 0 }) }}
                </span>
              </div>
              <div class="py-6 text-center text-sm text-text-3">
                {{ t('layout.notificationsEmpty') }}
              </div>
            </div>
          </NPopover>

          <!-- Fullscreen Toggle -->
          <NTooltip trigger="hover">
            <template #trigger>
              <NButton
                circle
                quaternary
                class="text-text-2 hover:text-primary"
                @click="toggleFullscreen()"
              >
                <template #icon>
                  <div
                    :class="
                      isFullscreen ? 'i-tabler-minimize' : 'i-tabler-maximize'
                    "
                    class="text-lg"
                  />
                </template>
              </NButton>
            </template>
            <span>
              {{
                isFullscreen
                  ? t('layout.fullscreenExit')
                  : t('layout.fullscreenEnter')
              }}
            </span>
          </NTooltip>

          <div class="mx-1 h-4 w-px bg-line" />

          <!-- User Profile Dropdown -->
          <NDropdown
            trigger="click"
            :options="userMenuOptions"
            @select="handleUserMenuSelect"
          >
            <div
              class="flex cursor-pointer items-center gap-2 rounded-lg px-2 py-1 transition-colors hover:bg-primary/8"
            >
              <div
                class="h-8 w-8 flex shrink-0 items-center justify-center rounded-full text-sm font-bold"
                :class="userRoleBadge.avatarClass"
              >
                {{ avatarInitial }}
              </div>
              <div class="hidden md:flex flex-col text-left">
                <div class="flex items-center gap-1.5">
                  <span class="max-w-120px truncate text-sm text-text-1 font-semibold leading-none">
                    {{ authStore.displayName }}
                  </span>
                  <span
                    class="rounded-full px-1.5 py-0.5 text-11px font-semibold leading-none"
                    :class="userRoleBadge.tagClass"
                  >
                    {{ userRoleBadge.label }}
                  </span>
                </div>
                <span class="mt-1 text-11px text-text-3 leading-none">
                  {{ authStore.userInfo?.userName || 'admin' }}
                </span>
              </div>
              <div class="i-tabler-chevron-down text-sm text-text-3" />
            </div>
          </NDropdown>
        </div>
      </header>

      <!-- Multi-Tab Bar -->
      <div
        v-if="themeStore.showTabs && themeStore.tabMode === 'chrome'"
        class="h-11 shrink-0 flex items-end border-b border-line bg-container px-4"
      >
        <div class="chrome-tabs no-scrollbar h-full min-w-0 flex flex-1 items-end overflow-x-auto pr-[18px]">
          <div
            v-for="tab in tabsStore.tabs"
            :key="tab.key"
            class="chrome-tab"
            :class="{ 'is-active': tabsStore.activeKey === tab.key }"
            @click="router.push(tab.fullPath)"
            @contextmenu="openTabContextMenu($event, tab.key)"
          >
            <div class="chrome-tab__bg">
              <svg class="h-full w-full">
                <svg width="51%" height="100%">
                  <path d="M17 0h197v36H0v-2c4.5 0 9-3.5 9-8V8c0-4.5 3.5-8 8-8z" fill="currentColor" />
                </svg>
                <g transform="scale(-1, 1)">
                  <svg width="51%" height="100%" x="-100%" y="0">
                    <path d="M17 0h197v36H0v-2c4.5 0 9-3.5 9-8V8c0-4.5 3.5-8 8-8z" fill="currentColor" />
                  </svg>
                </g>
              </svg>
            </div>
            <DynamicIcon v-if="tab.icon" :name="tab.icon" :size="16" />
            <span class="chrome-tab__title">{{ localizedTabTitle(tab.path, tab.title) }}</span>
            <span
              v-if="tab.closable"
              class="chrome-tab__close"
              :aria-label="t('common.close')"
              @click.stop="handleTabClose(tab.key)"
            >
              <span class="i-tabler-x" />
            </span>
            <span class="chrome-tab__divider" />
          </div>
        </div>
      </div>

      <div
        v-else-if="themeStore.showTabs"
        class="h-10 shrink-0 flex items-center gap-2 border-b border-line bg-container px-4"
      >
        <div class="flex items-center gap-1.5 overflow-x-auto no-scrollbar py-1 min-w-0">
          <div
            v-for="tab in tabsStore.tabs"
            :key="tab.key"
            class="flex shrink-0 cursor-pointer select-none items-center gap-1.5 rounded border px-2.5 py-1 text-xs transition-colors"
            :class="
              tabsStore.activeKey === tab.key
                ? 'border-primary bg-primary text-white shadow-xs'
                : 'border-line bg-transparent text-text-2 hover:border-primary/60 hover:text-primary'
            "
            @click="router.push(tab.fullPath)"
            @contextmenu="openTabContextMenu($event, tab.key)"
          >
            <DynamicIcon v-if="tab.icon" :name="tab.icon" :size="13" />
            <span>{{ localizedTabTitle(tab.path, tab.title) }}</span>
            <button
              v-if="tab.closable"
              type="button"
              class="ml-0.5 flex-center border-0 bg-transparent p-0 text-current opacity-75 hover:opacity-100"
              :aria-label="t('common.close')"
              @click.stop="handleTabClose(tab.key)"
            >
              <div class="i-tabler-x text-xs" />
            </button>
          </div>
        </div>
      </div>

      <!-- Right-click Tab Context Menu -->
      <NDropdown
        placement="bottom-start"
        trigger="manual"
        :x="tabContextX"
        :y="tabContextY"
        :options="contextTabOptions"
        :show="tabContextVisible"
        :on-clickoutside="() => { tabContextVisible = false }"
        @select="(key: string | number) => executeTabAction(String(key), tabContextTargetKey)"
      />

      <!-- Main Scrollable Viewport: direct flex-1 child with bg-layout eliminates bottom whitespace -->
      <main class="min-h-0 flex-1 overflow-y-auto bg-layout p-5">
        <RouterView v-if="appStore.reloadFlag" v-slot="{ Component }">
          <Transition :name="transitionName" mode="out-in">
            <KeepAlive v-if="cacheCurrentPage" :key="authStore.revision">
              <component :is="Component" :key="pageKey" />
            </KeepAlive>
            <component :is="Component" v-else :key="pageKey" />
          </Transition>
        </RouterView>
      </main>
    </div>

    <!-- Menu Search Modal -->
    <MenuSearchModal
      v-model:show="searchModalVisible"
      :menus="effectiveMenuList"
      @select="handleSearchSelect"
    />

    <!-- Theme Settings Drawer -->
    <ThemeDrawer v-model:show="themeDrawerVisible" />

    <!-- Current User Profile Modal -->
    <NModal
      v-model:show="profileModalVisible"
      preset="card"
      :title="t('layout.profileModalTitle')"
      style="width: 480px; max-width: calc(100vw - 32px)"
    >
      <NDescriptions
        v-if="authStore.userInfo"
        bordered
        :column="1"
        label-placement="left"
      >
        <NDescriptionsItem :label="t('layout.username')">
          {{ authStore.userInfo.userName }}
        </NDescriptionsItem>
        <NDescriptionsItem :label="t('layout.displayName')">
          {{ authStore.userInfo.nickName }}
        </NDescriptionsItem>
        <NDescriptionsItem :label="t('layout.email')">
          {{ authStore.userInfo.email || '-' }}
        </NDescriptionsItem>
        <NDescriptionsItem :label="t('layout.phone')">
          {{ authStore.userInfo.phone || '-' }}
        </NDescriptionsItem>
        <NDescriptionsItem :label="t('layout.superAdmin')">
          <NTag :type="authStore.isSuperAdmin ? 'success' : 'default'" size="small">
            {{ authStore.isSuperAdmin ? t('common.yes') : t('common.no') }}
          </NTag>
        </NDescriptionsItem>
        <NDescriptionsItem :label="t('layout.roles')">
          <NSpace :size="6">
            <NTag v-for="r in authStore.roles" :key="r" size="small" type="info">
              {{ r }}
            </NTag>
            <span v-if="authStore.roles.length === 0">-</span>
          </NSpace>
        </NDescriptionsItem>
        <NDescriptionsItem :label="t('layout.permissions')">
          {{ t('layout.permissionsCount', { count: authStore.permissions.length }) }}
        </NDescriptionsItem>
      </NDescriptions>
    </NModal>
  </div>
</template>

<style scoped>
.chrome-tab {
  position: relative;
  display: inline-flex;
  flex-shrink: 0;
  align-items: center;
  justify-content: center;
  gap: 16px;
  height: 36px;
  margin-right: -18px;
  padding: 6px 24px;
  font-size: 14px;
  white-space: nowrap;
  cursor: pointer;
  user-select: none;
  color: rgb(var(--text-2-color));
  transition: color 0.3s;
}
.chrome-tab:hover {
  z-index: 9;
}
.chrome-tab.is-active {
  z-index: 10;
  color: rgb(var(--primary-color));
}
.chrome-tab__bg {
  position: absolute;
  inset: 0;
  z-index: -1;
  pointer-events: none;
  color: transparent;
  transition: color 0.3s;
}
.chrome-tab:hover .chrome-tab__bg {
  color: rgb(var(--fill-hover-color));
}
.chrome-tab.is-active .chrome-tab__bg,
.chrome-tab.is-active:hover .chrome-tab__bg {
  color: color-mix(in srgb, rgb(var(--primary-color)) 12%, rgb(var(--container-bg-color)));
}
.chrome-tab__title {
  max-width: 240px;
  overflow: hidden;
  text-overflow: ellipsis;
}
.chrome-tab__close {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  width: 16px;
  height: 16px;
  border-radius: 50%;
  font-size: 14px;
  transition: all 0.2s;
}
.chrome-tab__close:hover {
  font-size: 12px;
  color: #fff;
  background-color: #9ca3af;
}
.chrome-tab.is-active .chrome-tab__close:hover {
  background-color: rgb(var(--primary-color));
}
.chrome-tab__divider {
  position: absolute;
  right: 7px;
  width: 1px;
  height: 16px;
  background-color: rgb(var(--text-4-color));
}
.chrome-tab.is-active .chrome-tab__divider,
.chrome-tab:hover .chrome-tab__divider {
  opacity: 0;
}
</style>
