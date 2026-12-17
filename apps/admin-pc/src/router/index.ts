import { watch } from 'vue'
import { createRouter, createWebHistory } from 'vue-router'
import { handleHotUpdate, routes } from 'vue-router/auto-routes'
import { setupLayouts } from 'virtual:generated-layouts'
import NProgress from 'nprogress'
import { isRoutePermitted, normalizePath } from '@web/common'
import { getNaiveUiBridge, registerUnauthorizedHandler } from '@/api/ui-bridge'
import { i18n } from '@/locales'
import { localizeMenuRouteTitle } from '@/router/menu'
import { useAuthStore } from '@/stores/auth'
import { useTabsStore } from '@/stores/tabs'

NProgress.configure({ showSpinner: false, trickleSpeed: 120 })

declare module 'vue-router' {
  interface RouteMeta {
    title?: string
    icon?: string
    layout?: string
    public?: boolean
    requiresAuth?: boolean
    permission?: string
    hideTab?: boolean
    keepAlive?: boolean
    menuId?: string
  }
}

export const router = createRouter({
  history: createWebHistory(import.meta.env.BASE_URL),
  routes: setupLayouts(routes),
})

if (import.meta.hot) {
  handleHotUpdate(router, (newRoutes) => {
    // Re-wrap updated file-based routes with setupLayouts so HMR preserves default/blank layouts.
    router.clearRoutes()
    setupLayouts(newRoutes).forEach(route => router.addRoute(route))
  })
}

function updateDocumentTitle(path: string, fallbackTitle?: string): void {
  if (typeof document === 'undefined')
    return
  const appName = String(i18n.global.t('common.appName'))
  const normalized = normalizePath(path)
  if (normalized === '/login') {
    document.title = `${String(i18n.global.t('auth.title'))} · ${appName}`
    return
  }
  if (normalized === '/403') {
    document.title = `${String(i18n.global.t('layout.forbiddenTitle'))} · ${appName}`
    return
  }
  if (normalized === '/404') {
    document.title = `${String(i18n.global.t('layout.notFoundTitle'))} · ${appName}`
    return
  }
  const pageTitle = localizeMenuRouteTitle(normalized, fallbackTitle || '')
  document.title = pageTitle
    ? `${pageTitle} · ${appName}`
    : appName
}

let guardInstalled = false

export function setupRouterGuards(): void {
  if (guardInstalled)
    return
  guardInstalled = true

  watch(
    () => i18n.global.locale.value,
    () => {
      const current = router.currentRoute.value
      const fallback = typeof current.meta.title === 'string'
        ? current.meta.title
        : undefined
      updateDocumentTitle(current.path, fallback)
    },
  )

  registerUnauthorizedHandler(async () => {
    const authStore = useAuthStore()
    const tabsStore = useTabsStore()
    authStore.resetSession()
    tabsStore.resetTabs()
    const currentPath = router.currentRoute.value.fullPath
    if (normalizePath(router.currentRoute.value.path) !== '/login') {
      await router.replace({
        path: '/login',
        query:
          currentPath && currentPath !== '/' && currentPath !== '/home'
            ? { redirect: currentPath }
            : undefined,
      })
    }
  })

  router.beforeEach(async (to) => {
    NProgress.start()
    getNaiveUiBridge()?.loadingBar.start()
    const authStore = useAuthStore()
    const targetPath = normalizePath(to.path)

    if (targetPath === '/login') {
      if (authStore.isLoggedIn) {
        const ok = await authStore.initUserInfo()
        if (ok) {
          const redirect
            = typeof to.query.redirect === 'string' && to.query.redirect.startsWith('/')
              ? to.query.redirect
              : '/home'
          return redirect
        }
      }
      return true
    }

    if (to.meta.public === true || to.meta.requiresAuth === false) {
      return true
    }

    if (!authStore.isLoggedIn) {
      return {
        path: '/login',
        query: to.fullPath && to.fullPath !== '/home'
          ? { redirect: to.fullPath }
          : undefined,
      }
    }

    if (!authStore.initialized) {
      const ok = await authStore.initUserInfo()
      if (!ok) {
        return {
          path: '/login',
          query: to.fullPath && to.fullPath !== '/home'
            ? { redirect: to.fullPath }
            : undefined,
        }
      }
    }

    if (targetPath !== '/home') {
      const permitted = isRoutePermitted({
        path: targetPath,
        query: to.query,
        requiredPermissions: to.meta.permission,
        grantedPermissions: authStore.permissions,
        navMenus: authStore.navMenus,
        isSuperAdmin: authStore.isSuperAdmin,
      })
      if (!permitted) {
        return '/403'
      }
    }

    return true
  })

  router.afterEach((to) => {
    NProgress.done()
    getNaiveUiBridge()?.loadingBar.finish()
    const fallbackTitle = typeof to.meta.title === 'string'
      ? to.meta.title
      : ''
    updateDocumentTitle(to.path, fallbackTitle)

    const tabsStore = useTabsStore()
    tabsStore.addTab(to)

    const authStore = useAuthStore()
    if (authStore.isLoggedIn && to.meta.public !== true && to.meta.requiresAuth !== false) {
      authStore.trackAction({
        eventType: 'PAGE_VIEW',
        actionCode: `route:${to.path}`,
        actionName: localizeMenuRouteTitle(to.path, fallbackTitle || to.path),
        pagePath: to.path,
        pageName: localizeMenuRouteTitle(to.path, fallbackTitle || to.path),
        result: 'SUCCESS',
      })
    }
  })

  router.onError(() => {
    NProgress.done()
    getNaiveUiBridge()?.loadingBar.error()
  })
}

export default router
