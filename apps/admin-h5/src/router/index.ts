import { createRouter, createWebHistory } from 'vue-router'
import { sanitizeRedirect } from '@web/common'
import { useAuthStore } from '../store/auth'
import MobileLayout from '../layouts/MobileLayout.vue'
import type { RouteRecordRaw } from 'vue-router'

declare module 'vue-router' {
  interface RouteMeta {
    title?: string
    public?: boolean
  }
}

const routes: RouteRecordRaw[] = [
  {
    path: '/login',
    name: 'login',
    component: () => import('../pages/LoginView.vue'),
    meta: { title: 'Sign In', public: true },
  },
  {
    path: '/',
    component: MobileLayout,
    redirect: '/home',
    children: [
      {
        path: 'home',
        name: 'home',
        component: () => import('../pages/HomeView.vue'),
        meta: { title: 'Workbench' },
      },
      {
        path: 'directory',
        name: 'directory',
        component: () => import('../pages/DirectoryView.vue'),
        meta: { title: 'Directory' },
      },
      {
        path: 'files',
        name: 'files',
        component: () => import('../pages/FilesView.vue'),
        meta: { title: 'Files' },
      },
      {
        path: 'monitor',
        name: 'monitor',
        component: () => import('../pages/MonitorView.vue'),
        meta: { title: 'Monitor' },
      },
      {
        path: 'profile',
        name: 'profile',
        component: () => import('../pages/ProfileView.vue'),
        meta: { title: 'Profile' },
      },
    ],
  },
  {
    path: '/:pathMatch(.*)*',
    redirect: '/home',
  },
]

export const router = createRouter({
  history: createWebHistory(),
  routes,
})

router.beforeEach(async (to) => {
  const authStore = useAuthStore()
  if (to.meta.public) {
    if (authStore.isAuthenticated) {
      if (!authStore.initialized) {
        const user = await authStore.fetchCurrentUser()
        if (user) {
          return sanitizeRedirect(to.query.redirect, '/home')
        }
        return true
      }
      return sanitizeRedirect(to.query.redirect, '/home')
    }
    return true
  }

  if (!authStore.isAuthenticated) {
    return {
      path: '/login',
      query: { redirect: to.fullPath },
    }
  }

  if (!authStore.initialized) {
    const user = await authStore.fetchCurrentUser()
    if (!user && !authStore.isAuthenticated) {
      return {
        path: '/login',
        query: { redirect: to.fullPath },
      }
    }
  }

  return true
})
