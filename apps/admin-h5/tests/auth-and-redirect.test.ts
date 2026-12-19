import { createPinia, setActivePinia } from 'pinia'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { sanitizeRedirect } from '@web/common'

const mockCurrentUser = vi.fn()
const mockLogin = vi.fn()
const mockLogout = vi.fn()

vi.mock('../src/api/client', async () => {
  const { createAuthTokenManager } = await import('@web/common')
  const tokenManager = createAuthTokenManager({ prefix: 'ciallo_h5_test_' })
  return {
    tokenManager,
    api: {
      auth: {
        login: mockLogin,
        logout: mockLogout,
      },
      safe: {
        auth: {
          currentUser: mockCurrentUser,
        },
      },
    },
  }
})

describe('admin-h5 security & auth store resilience (CA-09 & CA-10)', () => {
  beforeEach(() => {
    window.localStorage.clear()
    window.sessionStorage.clear()
    setActivePinia(createPinia())
    vi.clearAllMocks()
  })

  afterEach(() => {
    window.localStorage.clear()
    window.sessionStorage.clear()
  })

  it('sanitizeRedirect blocks protocol-relative, backslash, external, and /login redirects', () => {
    expect(sanitizeRedirect('/directory?tab=users')).toBe('/directory?tab=users')
    expect(sanitizeRedirect('/files')).toBe('/files')
    expect(sanitizeRedirect('//evil.com/phish')).toBe('/home')
    expect(sanitizeRedirect('/\\evil.com')).toBe('/home')
    expect(sanitizeRedirect('https://evil.com/path')).toBe('/home')
    expect(sanitizeRedirect('javascript:alert(1)')).toBe('/home')
    expect(sanitizeRedirect('/login')).toBe('/home')
    expect(sanitizeRedirect('/login?redirect=/home')).toBe('/home')
    expect(sanitizeRedirect('/foo\r\nbar')).toBe('/home')
    expect(sanitizeRedirect(undefined)).toBe('/home')
  })

  it('fetchCurrentUser clears session on 401 but preserves session on 500 or network error', async () => {
    const { useAuthStore } = await import('../src/store/auth')
    const store = useAuthStore()

    store.setToken('valid-token-abc')
    expect(store.isAuthenticated).toBe(true)

    // 503 server error must NOT kick the user out
    mockCurrentUser.mockResolvedValueOnce({
      ok: false,
      status: 503,
      problem: null,
      error: new Error('Service Unavailable'),
    })
    const res503 = await store.fetchCurrentUser()
    expect(res503).toBeNull()
    expect(store.isAuthenticated).toBe(true)
    expect(store.token).toBe('valid-token-abc')
    expect(store.lastAuthError).toContain('unavailable')

    // Network rejection must NOT kick the user out
    mockCurrentUser.mockRejectedValueOnce(new TypeError('Failed to fetch'))
    const resNet = await store.fetchCurrentUser()
    expect(resNet).toBeNull()
    expect(store.isAuthenticated).toBe(true)
    expect(store.token).toBe('valid-token-abc')
    expect(store.lastAuthError).toContain('Network')

    // Confirmed 401 MUST clear session
    mockCurrentUser.mockResolvedValueOnce({
      ok: false,
      status: 401,
      problem: { title: 'Unauthorized', status: 401, code: 'UNAUTHORIZED' },
      error: new Error('Unauthorized'),
    })
    const res401 = await store.fetchCurrentUser()
    expect(res401).toBeNull()
    expect(store.isAuthenticated).toBe(false)
    expect(store.token).toBe('')
  })

  it('fetchCurrentUser applies user profile, roles, and permissions on 200', async () => {
    const { useAuthStore } = await import('../src/store/auth')
    const store = useAuthStore()
    store.setToken('tok-ok')
    mockCurrentUser.mockResolvedValueOnce({
      ok: true,
      status: 200,
      data: {
        userInfo: {
          id: '1',
          userName: 'alice',
          nickName: 'Alice',
          gender: 0,
          status: 1,
          isAdmin: false,
          createdAt: '1',
          updatedAt: '1',
        },
        roles: ['ROLE_OPS'],
        permissions: ['system:file:query'],
        isSuperAdmin: false,
        revision: '1',
        navMenus: [],
      },
    })
    const user = await store.fetchCurrentUser()
    expect(user).not.toBeNull()
    expect(store.initialized).toBe(true)
    expect(store.displayName).toBe('Alice')
    expect(store.hasPerm('system:file:query')).toBe(true)
    expect(store.hasPerm('system:file:delete')).toBe(false)
  })
})
