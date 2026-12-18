import { describe, expect, it, vi } from 'vitest'
import {
  convertNavMenus,
  findFirstLeafPath,
  findLeafPathByKey,
  findMenuAncestors,
  flattenNavMenus,
  getActiveKey,
  getBreadcrumbEntries,
  getExpandedKeys,
  localizeMenuRouteTitle,
  renderMenuIcon,
  transformToMenuOptions,
  visibleNavMenus,
} from '@/router/menu'
import type { AppMenuItem } from '@/router/menu'
import type { NavMenuItem } from '@ciallo-admin/api-client'

function makeNav(overrides: Partial<NavMenuItem> & { id: string, key: string, label: string }): NavMenuItem {
  return {
    parentId: '0',
    menuType: 'MENU',
    sortOrder: 0,
    visible: 1,
    isExternal: 0,
    keepAlive: 0,
    children: [],
    ...overrides,
  }
}

const rawMenus: NavMenuItem[] = [
  makeNav({
    id: '1',
    key: '/home',
    label: 'Home',
    routePath: '/home',
    icon: 'i-tabler-home',
    keepAlive: 1,
  }),
  makeNav({
    id: '2',
    key: 'dir-system',
    label: 'System',
    menuType: 'DIR',
    routePath: '/system-group',
    children: [
      makeNav({
        id: '21',
        parentId: '2',
        key: '/system/user',
        label: 'Users',
        routePath: '/system/user',
        icon: 'i-tabler-user',
        keepAlive: 1,
      }),
      makeNav({
        id: '22',
        parentId: '2',
        key: '/system/hidden',
        label: 'Hidden',
        routePath: '/system/hidden',
        visible: 0,
      }),
      makeNav({
        id: '23',
        parentId: '2',
        key: 'btn-add',
        label: 'Add',
        menuType: 'BUTTON',
      }),
    ],
  }),
  makeNav({
    id: '3',
    key: 'dir-empty-no-path',
    label: 'Empty Dir',
    menuType: 'DIR',
    children: [
      makeNav({
        id: '31',
        parentId: '3',
        key: 'btn-only',
        label: 'Btn',
        menuType: 'BUTTON',
      }),
    ],
  }),
  makeNav({
    id: '4',
    key: 'dir-empty-with-path',
    label: 'Dir With Path',
    menuType: 'DIR',
    routePath: '/reports',
    children: [],
  }),
  makeNav({
    id: '5',
    key: 'ext-docs',
    label: 'Docs',
    routePath: '/docs',
    isExternal: 1,
    externalUrl: 'https://example.com',
  }),
]

describe('router/menu utilities', () => {
  it('localizeMenuRouteTitle maps /system-group to /system and preserves custom fallback', () => {
    const t = vi.fn((key: string) => `t:${key}`)
    expect(localizeMenuRouteTitle('/system-group', 'Sys', t)).toBe('t:menu.system')
    expect(localizeMenuRouteTitle('/home/', 'Home', t)).toBe('t:menu.home')
    expect(localizeMenuRouteTitle('/custom/page', 'Custom', t)).toBe('Custom')
    expect(localizeMenuRouteTitle(null, 'Fallback', t)).toBe('Fallback')
  })

  it('renderMenuIcon returns undefined for empty icon and a render function otherwise', () => {
    expect(renderMenuIcon()).toBeUndefined()
    expect(renderMenuIcon(null)).toBeUndefined()
    expect(renderMenuIcon('')).toBeUndefined()
    const renderer = renderMenuIcon('i-tabler-user')
    expect(renderer).toBeTypeOf('function')
  })

  it('visibleNavMenus filters hidden items, BUTTONs, and empty DIRs without routePath', () => {
    const visible = visibleNavMenus(rawMenus)
    expect(visible.map(m => m.id)).toEqual(['1', '2', '4', '5'])
    expect(visible[1]?.children?.map(c => c.id)).toEqual(['21'])
  })

  it('flattenNavMenus traverses depth-first in pre-order', () => {
    const flat = flattenNavMenus(rawMenus)
    expect(flat.map(m => m.id)).toEqual([
      '1',
      '2',
      '21',
      '22',
      '23',
      '3',
      '31',
      '4',
      '5',
    ])
  })

  it('convertNavMenus and transformToMenuOptions map visible items into AppMenuItem and MenuOption trees', () => {
    const t = (key: string) => `[${key}]`
    const appMenus = convertNavMenus(rawMenus, t)
    expect(appMenus).toHaveLength(4)

    expect(appMenus[0]).toMatchObject({
      id: '1',
      label: '[menu.home]',
      path: '/home',
      keepAlive: true,
      isExternal: false,
      children: undefined,
    })
    expect(appMenus[1]).toMatchObject({
      id: '2',
      label: '[menu.system]',
      path: '/system-group',
    })
    expect(appMenus[1]?.children).toHaveLength(1)
    expect(appMenus[1]?.children?.[0]).toMatchObject({
      id: '21',
      label: '[menu.systemUser]',
      path: '/system/user',
      keepAlive: true,
    })
    expect(appMenus[3]).toMatchObject({
      id: '5',
      isExternal: true,
      path: undefined,
      externalUrl: 'https://example.com',
    })

    const options = transformToMenuOptions(appMenus)
    expect(options[0]?.icon).toBeTypeOf('function')
    expect(options[0]?.children).toBeUndefined()
    expect(options[1]?.children).toHaveLength(1)
    expect(options[1]?.children?.[0]?.label).toBe('[menu.systemUser]')
  })

  it('findMenuAncestors, getExpandedKeys, and getActiveKey resolve nested and fallback paths', () => {
    const menus: AppMenuItem[] = [
      {
        id: '1',
        key: '/home',
        path: '/home',
        label: 'Home',
        isExternal: false,
        keepAlive: true,
      },
      {
        id: '2',
        key: 'sys',
        label: 'System',
        isExternal: false,
        keepAlive: false,
        children: [
          {
            id: '21',
            key: 'logs',
            label: 'Logs',
            isExternal: false,
            keepAlive: false,
            children: [
              {
                id: '211',
                key: '/system/log/login',
                path: '/system/log/login',
                label: 'Login Log',
                isExternal: false,
                keepAlive: false,
              },
            ],
          },
        ],
      },
      {
        id: '3',
        key: '/by-key',
        label: 'By Key',
        isExternal: false,
        keepAlive: false,
      },
    ]

    const chain = findMenuAncestors(menus, '/system/log/login/')
    expect(chain?.map(n => n.id)).toEqual(['2', '21', '211'])
    expect(findMenuAncestors(menus, '/by-key')?.map(n => n.id)).toEqual(['3'])
    expect(findMenuAncestors(menus, '/unknown')).toBeNull()

    expect(getExpandedKeys('/system/log/login', menus)).toEqual(['sys', 'logs'])
    expect(getExpandedKeys('/home', menus)).toEqual([])
    expect(getExpandedKeys('/unknown', menus)).toEqual([])

    expect(getActiveKey('/system/log/login', menus)).toBe('/system/log/login')
    expect(getActiveKey('/', menus)).toBe('/home')
    expect(getActiveKey('/unknown/', menus)).toBe('/unknown')
  })

  it('findFirstLeafPath and findLeafPathByKey locate the deepest leaf path with fallbacks', () => {
    const menus: AppMenuItem[] = [
      {
        id: '1',
        key: 'group',
        path: '/group',
        label: 'Group',
        isExternal: false,
        keepAlive: false,
        children: [
          {
            id: '11',
            key: 'ext',
            label: 'Ext',
            isExternal: true,
            keepAlive: false,
          },
          {
            id: '12',
            key: '/group/child',
            path: '/group/child',
            label: 'Child',
            isExternal: false,
            keepAlive: false,
          },
        ],
      },
      {
        id: '2',
        key: 'parent-only',
        path: '/parent-only',
        label: 'Parent Only',
        isExternal: false,
        keepAlive: false,
        children: [
          {
            id: '21',
            key: 'ext2',
            label: 'Ext2',
            isExternal: true,
            keepAlive: false,
          },
        ],
      },
      {
        id: '3',
        key: '/key-leaf',
        label: 'Key Leaf',
        isExternal: false,
        keepAlive: false,
      },
      {
        id: '4',
        key: 'no-slash',
        label: 'None',
        isExternal: false,
        keepAlive: false,
      },
    ]

    expect(findFirstLeafPath(menus[0]!)).toBe('/group/child')
    expect(findFirstLeafPath(menus[1]!)).toBe('/parent-only')
    expect(findFirstLeafPath(menus[2]!)).toBe('/key-leaf')
    expect(findFirstLeafPath(menus[3]!)).toBeUndefined()

    expect(findLeafPathByKey(menus, 'group')).toBe('/group/child')
    expect(findLeafPathByKey(menus, '/group/child')).toBe('/group/child')
    expect(findLeafPathByKey(menus, 'missing')).toBeUndefined()
  })

  it('getBreadcrumbEntries builds home-only, nested chain, and fallback breadcrumbs', () => {
    const menus: AppMenuItem[] = [
      {
        id: '1',
        key: '/home',
        path: '/home',
        label: 'Dashboard',
        iconName: 'i-tabler-home',
        isExternal: false,
        keepAlive: true,
      },
      {
        id: '2',
        key: 'sys',
        label: 'System',
        isExternal: false,
        keepAlive: false,
        children: [
          {
            id: '21',
            key: '/system/user',
            path: '/system/user',
            label: 'Users',
            isExternal: false,
            keepAlive: true,
          },
          {
            id: '22',
            key: '/system/role',
            path: '/system/role',
            label: 'Roles',
            isExternal: false,
            keepAlive: true,
          },
        ],
      },
    ]

    const homeCrumbs = getBreadcrumbEntries('/', menus)
    expect(homeCrumbs).toHaveLength(1)
    expect(homeCrumbs[0]).toMatchObject({
      key: '/home',
      path: '/home',
      label: 'Dashboard',
      hasChildren: true,
    })
    expect(homeCrumbs[0]?.dropdownOptions).toHaveLength(1)

    const userCrumbs = getBreadcrumbEntries('/system/user', menus)
    expect(userCrumbs.map(c => c.label)).toEqual(['Dashboard', 'System', 'Users'])
    expect(userCrumbs[1]?.path).toBeUndefined()
    expect(userCrumbs[1]?.hasChildren).toBe(true)
    expect(userCrumbs[1]?.dropdownOptions?.map(d => d.key)).toEqual(['/system/user', '/system/role'])
    // Render dropdown label VNode to ensure active branch runs cleanly
    const activeLabelFn = userCrumbs[1]?.dropdownOptions?.[0]?.label
    if (typeof activeLabelFn === 'function') {
      expect(activeLabelFn()).toBeTruthy()
    }
    expect(userCrumbs[2]?.path).toBe('/system/user')
    expect(userCrumbs[2]?.hasChildren).toBe(false)

    const fallbackCrumbs = getBreadcrumbEntries('/custom/detail', menus, 'Custom Detail')
    expect(fallbackCrumbs.map(c => c.label)).toEqual(['Dashboard', 'Custom Detail'])
    expect(fallbackCrumbs[1]).toMatchObject({ key: '/custom/detail', path: '/custom/detail', hasChildren: false })
  })
})
