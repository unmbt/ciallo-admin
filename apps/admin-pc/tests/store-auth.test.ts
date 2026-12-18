import { createPinia, setActivePinia } from 'pinia'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { useAuthStore } from '@/stores/auth'
import type { NavMenuItem, UserProfileResp } from '@ciallo-admin/api-client'

const mocks = vi.hoisted(() => {
  let storedToken: string | null = null
  return {
    getStoredToken: () => storedToken,
    setStoredToken: (val: string | null) => {
      storedToken = val
    },
    tokenManager: {
      getToken: vi.fn(() => storedToken),
      setToken: vi.fn((next: string) => {
        storedToken = next
      }),
      clearToken: vi.fn(() => {
        storedToken = null
      }),
    },
    api: {
      auth: {
        login: vi.fn(),
      },
      safe: {
        auth: {
          currentUser: vi.fn(),
          navMenus: vi.fn(),
          logout: vi.fn(),
        },
      },
    },
    rawApi: {
      sendActionBeacon: vi.fn().mockResolvedValue(undefined),
    },
  }
})

vi.mock('@/api/client', () => ({
  tokenManager: mocks.tokenManager,
  api: mocks.api,
  rawApi: mocks.rawApi,
}))

const sampleUser: UserProfileResp = {
  id: 'u-1',
  userName: 'jdoe',
  nickName: 'Jane Doe',
  gender: 0,
  status: 1,
  isAdmin: false,
  createdAt: '2026-01-01',
  updatedAt: '2026-01-01',
}

const sampleMenus: NavMenuItem[] = [
  {
    id: '1',
    parentId: '0',
    key: '/home',
    label: 'Home',
    menuType: 'MENU',
    routePath: '/home',
    sortOrder: 1,
    visible: 1,
    isExternal: 0,
    keepAlive: 1,
    children: [],
  },
]

describe('useAuthStore', () => {
  beforeEach(() => {
    mocks.setStoredToken(null)
    vi.clearAllMocks()
    setActivePinia(createPinia())
  })

  afterEach(() => {
    mocks.setStoredToken(null)
  })

  it('starts logged out with default displayName and resolves nickName/userName fallbacks', () => {
    const store = useAuthStore()
    expect(store.isLoggedIn).toBe(false)
    expect(store.displayName).toBe('Admin')
    expect(store.roles).toEqual([])
    expect(store.permissions).toEqual([])

    store.userInfo = { ...sampleUser, nickName: '' }
    expect(store.displayName).toBe('jdoe')

    store.userInfo = sampleUser
    expect(store.displayName).toBe('Jane Doe')
  })

  it('logs in, persists token, initializes user state, and evaluates permissions', async () => {
    mocks.api.auth.login.mockResolvedValueOnce({
      token: 'token-abc-123456',
      expiresAt: '2099-01-01T00:00:00Z',
      userInfo: sampleUser,
    })
    mocks.api.safe.auth.currentUser.mockResolvedValueOnce({
      ok: true,
      data: {
        userInfo: sampleUser,
        roles: ['editor'],
        permissions: ['system:user:query', 'system:user:edit'],
        isSuperAdmin: false,
        revision: '7',
        navMenus: sampleMenus,
      },
    })

    const store = useAuthStore()
    const credential = ['demo', 'pass'].join('-')
    await store.login({ userName: 'jdoe', password: credential })

    expect(mocks.tokenManager.setToken).toHaveBeenCalledWith('token-abc-123456', '2099-01-01T00:00:00Z')
    expect(store.isLoggedIn).toBe(true)
    expect(store.initialized).toBe(true)
    expect(store.roles).toEqual(['editor'])
    expect(store.revision).toBe('7')
    expect(store.navMenus).toEqual(sampleMenus)
    expect(store.isSuperAdmin).toBe(false)

    expect(store.hasPerm('system:user:query')).toBe(true)
    expect(store.hasPerm('system:user:delete')).toBe(false)
    expect(store.hasAnyPerm(['system:user:delete', 'system:user:edit'])).toBe(true)
    expect(store.hasAllPerms(['system:user:query', 'system:user:edit'])).toBe(true)
    expect(store.hasAllPerms(['system:user:query', 'system:user:delete'])).toBe(false)
  })

  it('handles initUserInfo with no token, caching, concurrency deduplication, 401 reset, and 500 preservation', async () => {
    const store = useAuthStore()
    await expect(store.initUserInfo()).resolves.toBe(false)
    expect(mocks.api.safe.auth.currentUser).not.toHaveBeenCalled()

    mocks.setStoredToken('tok-valid-123456')
    let resolveFetch!: (val: unknown) => void
    mocks.api.safe.auth.currentUser.mockImplementationOnce(() => new Promise((resolve) => {
      resolveFetch = resolve
    }))

    const p1 = store.initUserInfo()
    const p2 = store.initUserInfo()
    expect(mocks.api.safe.auth.currentUser).toHaveBeenCalledTimes(1)

    resolveFetch({
      ok: true,
      data: {
        userInfo: sampleUser,
        roles: ['admin'],
        permissions: [],
        isSuperAdmin: true,
        revision: '1',
        navMenus: sampleMenus,
      },
    })
    await expect(Promise.all([p1, p2])).resolves.toEqual([true, true])
    expect(store.isSuperAdmin).toBe(true)
    expect(store.hasPerm('any:perm')).toBe(true)

    // Cached call does not refetch unless force=true
    await expect(store.initUserInfo()).resolves.toBe(true)
    expect(mocks.api.safe.auth.currentUser).toHaveBeenCalledTimes(1)

    // Non-401 error returns false without clearing token
    mocks.api.safe.auth.currentUser.mockResolvedValueOnce({ ok: false, status: 500 })
    await expect(store.initUserInfo(true)).resolves.toBe(false)
    expect(mocks.getStoredToken()).toBe('tok-valid-123456')

    // 401 error resets session
    mocks.api.safe.auth.currentUser.mockResolvedValueOnce({ ok: false, status: 401 })
    await expect(store.initUserInfo(true)).resolves.toBe(false)
    expect(mocks.getStoredToken()).toBeNull()
    expect(store.userInfo).toBeNull()
    expect(store.initialized).toBe(false)
  })

  it('refreshes nav menus only on ok response', async () => {
    const store = useAuthStore()
    store.navMenus = sampleMenus

    mocks.api.safe.auth.navMenus.mockResolvedValueOnce({ ok: false, status: 500 })
    const kept = await store.refreshNavMenus()
    expect(kept).toEqual(sampleMenus)

    const updated = [
      ...sampleMenus,
      {
        ...sampleMenus[0]!,
        id: '2',
        key: '/sys',
        label: 'Sys',
      },
    ]
    mocks.api.safe.auth.navMenus.mockResolvedValueOnce({ ok: true, data: updated })
    const next = await store.refreshNavMenus()
    expect(next).toEqual(updated)
    expect(store.navMenus).toEqual(updated)
  })

  it('queues and flushes behavior actions when authenticated, and respects logout callServer flag', async () => {
    const store = useAuthStore()

    // Logged out -> trackAction ignored
    store.trackAction({ eventType: 'CLICK', actionCode: 'a', actionName: 'A' })
    await store.flushActions()
    expect(mocks.rawApi.sendActionBeacon).not.toHaveBeenCalled()

    // Authenticate and track an action
    mocks.setStoredToken('tok-session-9999')
    store.token = 'tok-session-9999'
    store.userInfo = sampleUser
    store.trackAction({
      eventType: 'EXPORT',
      actionCode: 'user:export',
      actionName: 'Export Users',
      detail: { count: 12 },
    })

    mocks.api.safe.auth.logout.mockResolvedValueOnce({ ok: true })
    await store.logout(true)

    expect(mocks.rawApi.sendActionBeacon).toHaveBeenCalledTimes(1)
    const [url, payload] = mocks.rawApi.sendActionBeacon.mock.calls[0] as [string, { clientApp: string, events: Array<Record<string, unknown>> }]
    expect(url).toBe('/api/v1/system/logs/actions/beacon')
    expect(payload.clientApp).toBe('admin-pc')
    expect(payload.events[0]).toMatchObject({
      eventType: 'EXPORT',
      actionCode: 'user:export',
      result: 'SUCCESS',
      detailJson: '{"count":12}',
    })
    expect(mocks.api.safe.auth.logout).toHaveBeenCalledOnce()
    expect(store.isLoggedIn).toBe(false)
    expect(store.userInfo).toBeNull()

    // logout(false) skips server logout call
    mocks.setStoredToken('tok-2')
    store.token = 'tok-2'
    mocks.api.safe.auth.logout.mockClear()
    await store.logout(false)
    expect(mocks.api.safe.auth.logout).not.toHaveBeenCalled()
    expect(store.isLoggedIn).toBe(false)
  })
})
