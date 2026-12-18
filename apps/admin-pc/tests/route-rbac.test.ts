import { describe, expect, it } from 'vitest'
import {
  collectMenuRouteKeys,
  isRoutePermitted,
  normalizePath,
  permits,
} from '@web/common'
import type { NavMenuItem } from '@ciallo-admin/api-client'

const pageModules = import.meta.glob('../src/pages/**/*.vue')

const SEEDED_MENU_ROUTE_PATHS = [
  '/home',
  '/system/user',
  '/system/role',
  '/system/menu',
  '/system/dict',
  '/system/region',
  '/system/file',
  '/system/log-center/login',
  '/system/log-center/operation',
  '/system/log-center/action',
  '/system/job',
  '/service-center/services',
  '/service-center/endpoints',
  '/service-center/structures',
] as const

const sampleNavTree: NavMenuItem[] = [
  {
    id: '1',
    parentId: '0',
    key: '/home',
    label: 'Dashboard',
    menuType: 'MENU',
    routePath: '/home',
    sortOrder: 1,
    visible: 1,
    isExternal: 0,
    keepAlive: 1,
    children: [],
  },
  {
    id: '2',
    parentId: '0',
    key: 'menu-2',
    label: 'System',
    menuType: 'DIR',
    routePath: '/system',
    sortOrder: 2,
    visible: 1,
    isExternal: 0,
    keepAlive: 0,
    children: [
      {
        id: '21',
        parentId: '2',
        key: '/system/job',
        label: 'Scheduled Jobs',
        menuType: 'MENU',
        routePath: '/system/job',
        sortOrder: 1,
        visible: 1,
        isExternal: 0,
        keepAlive: 1,
        children: [],
      },
      {
        id: '22',
        parentId: '2',
        key: '/system/file',
        label: 'Files',
        menuType: 'MENU',
        routePath: '/system/file',
        sortOrder: 2,
        visible: 1,
        isExternal: 0,
        keepAlive: 1,
        children: [],
      },
    ],
  },
  {
    id: '3',
    parentId: '0',
    key: 'menu-3',
    label: 'Service Center',
    menuType: 'DIR',
    routePath: '/service-center',
    sortOrder: 3,
    visible: 1,
    isExternal: 0,
    keepAlive: 0,
    children: [
      {
        id: '31',
        parentId: '3',
        key: '/service-center/services',
        label: 'Proxy Services',
        menuType: 'MENU',
        routePath: '/service-center/services',
        sortOrder: 1,
        visible: 1,
        isExternal: 0,
        keepAlive: 1,
        children: [],
      },
      {
        id: '32',
        parentId: '3',
        key: '/service-center/endpoints',
        label: 'Proxy Endpoints',
        menuType: 'MENU',
        routePath: '/service-center/endpoints',
        sortOrder: 2,
        visible: 1,
        isExternal: 0,
        keepAlive: 1,
        children: [],
      },
      {
        id: '33',
        parentId: '3',
        key: '/service-center/structures',
        label: 'Response Structures',
        menuType: 'MENU',
        routePath: '/service-center/structures',
        sortOrder: 3,
        visible: 1,
        isExternal: 0,
        keepAlive: 1,
        children: [],
      },
    ],
  },
]

describe('file-based auto-routing (src/pages/**) & RBAC checks', () => {
  it('maps all 14 seeded sys_menu route paths 1-to-1 to src/pages/**/index.vue files', () => {
    expect(SEEDED_MENU_ROUTE_PATHS).toHaveLength(14)

    for (const routePath of SEEDED_MENU_ROUTE_PATHS) {
      const moduleKey = `../src/pages${routePath}/index.vue`
      expect(typeof pageModules[moduleKey], `Missing page module for ${routePath}: ${moduleKey}`).toBe('function')
    }

    // Core shell/auth/error auto-routes
    expect(typeof pageModules['../src/pages/index.vue']).toBe('function')
    expect(typeof pageModules['../src/pages/login/index.vue']).toBe('function')
    expect(typeof pageModules['../src/pages/403.vue']).toBe('function')
    expect(typeof pageModules['../src/pages/[...path].vue']).toBe('function')
  })

  it('collects normalized route keys from nested NavMenuItem trees', () => {
    const keys = collectMenuRouteKeys(sampleNavTree)
    expect(keys.has('/home')).toBe(true)
    expect(keys.has('/system/job')).toBe(true)
    expect(keys.has('/system/file')).toBe(true)
    expect(keys.has('/service-center/services')).toBe(true)
    expect(keys.has('/service-center/endpoints')).toBe(true)
    expect(keys.has('/service-center/structures')).toBe(true)
    expect(keys.has('/system/user')).toBe(false)
    expect(normalizePath('service-center/services/')).toBe(
      '/service-center/services',
    )
  })

  it('enforces route permission checks for regular users and super-admin wildcard', () => {
    expect(
      isRoutePermitted({
        path: '/system/job',
        navMenus: sampleNavTree,
        requiredPermissions: 'system:job:query',
        grantedPermissions: ['system:job:query', 'system:job:trigger'],
      }),
    ).toBe(true)

    expect(
      isRoutePermitted({
        path: '/system/user',
        navMenus: sampleNavTree,
      }),
    ).toBe(false)

    expect(
      isRoutePermitted({
        path: '/system/job',
        navMenus: sampleNavTree,
        requiredPermissions: 'system:job:delete',
        grantedPermissions: ['system:job:query'],
      }),
    ).toBe(false)

    expect(
      isRoutePermitted({
        path: '/system/user',
        navMenus: sampleNavTree,
        isSuperAdmin: true,
      }),
    ).toBe(true)

    expect(
      permits(['system:job:query', 'system:job:trigger'], 'system:job:query'),
    ).toBe(true)
    expect(permits(['system:job:query'], 'system:job:delete')).toBe(false)
    expect(permits(['*:*:*'], 'service-center:proxy:debug')).toBe(true)
  })
})
