import { createPinia, setActivePinia } from 'pinia'
import { beforeEach, describe, expect, it } from 'vitest'
import { useTabsStore } from '@/stores/tabs'
import type { RouteLocationNormalizedLoaded } from 'vue-router'

function makeRoute(
  path: string,
  meta: Record<string, unknown> = {},
  fullPath = path,
): RouteLocationNormalizedLoaded {
  return {
    path,
    fullPath,
    meta,
  } as unknown as RouteLocationNormalizedLoaded
}

describe('useTabsStore', () => {
  beforeEach(() => {
    setActivePinia(createPinia())
  })

  it('starts with the non-closable home tab active', () => {
    const store = useTabsStore()
    expect(store.tabs).toHaveLength(1)
    expect(store.tabs[0]).toMatchObject({
      key: '/home',
      path: '/home',
      closable: false,
    })
    expect(store.activeKey).toBe('/home')
  })

  it('adds tabs, ignores /login and hideTab routes, and updates existing tabs in place', () => {
    const store = useTabsStore()

    store.addTab(makeRoute('/login', { title: 'Login' }))
    store.addTab(makeRoute('/403', { title: 'Forbidden', hideTab: true }))
    expect(store.tabs).toHaveLength(1)

    store.addTab(makeRoute('/users', { title: 'Users', icon: 'i-tabler-user' }, '/users?page=1'))
    expect(store.tabs).toHaveLength(2)
    expect(store.activeKey).toBe('/users')
    expect(store.tabs[1]).toEqual({
      key: '/users',
      path: '/users',
      fullPath: '/users?page=1',
      title: 'Users',
      icon: 'i-tabler-user',
      closable: true,
    })

    // Updating an existing tab updates fullPath/title and retains existing icon when omitted
    store.addTab(makeRoute('/users', { title: 'All Users' }, '/users?page=2'))
    expect(store.tabs).toHaveLength(2)
    expect(store.tabs[1]).toMatchObject({
      fullPath: '/users?page=2',
      title: 'All Users',
      icon: 'i-tabler-user',
    })

    // Missing title falls back to route.path
    store.addTab(makeRoute('/roles'))
    expect(store.tabs[2]?.title).toBe('/roles')
  })

  it('closes tabs and selects right neighbor (or left when closing last)', () => {
    const store = useTabsStore()
    store.addTab(makeRoute('/a', { title: 'A' }))
    store.addTab(makeRoute('/b', { title: 'B' }, '/b?tab=1'))
    store.addTab(makeRoute('/c', { title: 'C' }))

    // Cannot close home or unknown tab
    expect(store.closeTab('/home')).toBeNull()
    expect(store.closeTab('/missing')).toBeNull()

    // Closing inactive tab returns null and keeps activeKey
    store.activeKey = '/c'
    expect(store.closeTab('/a')).toBeNull()
    expect(store.activeKey).toBe('/c')
    expect(store.tabs.map(t => t.key)).toEqual(['/home', '/b', '/c'])

    // Closing active last tab shifts to left neighbor
    expect(store.closeTab('/c')).toBe('/b?tab=1')
    expect(store.activeKey).toBe('/b')

    // Add /d, close active /b -> shifts to right neighbor /d
    store.addTab(makeRoute('/d', { title: 'D' }))
    store.activeKey = '/b'
    expect(store.closeTab('/b')).toBe('/d')
    expect(store.activeKey).toBe('/d')
  })

  it('supports closeLeftTabs, closeRightTabs, closeOtherTabs, closeAllTabs, and resetTabs', () => {
    const store = useTabsStore()
    const seed = () => {
      store.resetTabs()
      store.addTab(makeRoute('/a', { title: 'A' }))
      store.addTab(makeRoute('/b', { title: 'B' }))
      store.addTab(makeRoute('/c', { title: 'C' }))
      store.addTab(makeRoute('/d', { title: 'D' }))
    }

    seed()
    expect(store.closeLeftTabs('/home')).toBeNull()
    expect(store.closeLeftTabs('/missing')).toBeNull()
    store.activeKey = '/a'
    expect(store.closeLeftTabs('/c')).toBe('/c')
    expect(store.tabs.map(t => t.key)).toEqual(['/home', '/c', '/d'])
    expect(store.activeKey).toBe('/c')

    seed()
    expect(store.closeRightTabs('/d')).toBeNull()
    expect(store.closeRightTabs('/missing')).toBeNull()
    store.activeKey = '/d'
    expect(store.closeRightTabs('/b')).toBe('/b')
    expect(store.tabs.map(t => t.key)).toEqual(['/home', '/a', '/b'])
    expect(store.activeKey).toBe('/b')

    seed()
    store.activeKey = '/b'
    expect(store.closeRightTabs('/c')).toBeNull()
    expect(store.activeKey).toBe('/b')

    seed()
    store.activeKey = '/a'
    expect(store.closeOtherTabs('/c')).toBe('/c')
    expect(store.tabs.map(t => t.key)).toEqual(['/home', '/c'])
    expect(store.activeKey).toBe('/c')

    expect(store.closeAllTabs()).toBe('/home')
    expect(store.tabs.map(t => t.key)).toEqual(['/home'])
    expect(store.activeKey).toBe('/home')

    seed()
    store.resetTabs()
    expect(store.tabs.map(t => t.key)).toEqual(['/home'])
    expect(store.activeKey).toBe('/home')
  })
})
