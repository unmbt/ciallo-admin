import { createStorage } from './storage'
import type { StorageLike, StorageType } from './storage'

interface StoredAuthToken {
  token: string
  expiresAtMs?: number | null
}

interface AuthStorageSchema extends Record<string, unknown> {
  authToken: StoredAuthToken
}

export interface AuthTokenManagerOptions {
  /** Storage key prefix (e.g. `ciallo_pc_`). Default: `"ciallo_admin_"`. */
  prefix?: string
  /** Underlying storage kind when `storage` is omitted. Default: `"local"`. */
  storageType?: StorageType
  /** Optional custom storage backend (e.g. `createMemoryStorage()` for tests/SSR). */
  storage?: StorageLike
}

export type AuthTokenListener = (token: string | null) => void

export interface AuthTokenManager {
  getToken: () => string | null
  getExpiresAtMs: () => number | null
  setToken: (token: string, expiresAtMs?: number | string | null) => void
  clearToken: () => void
  isTokenExpired: (nowMs?: number) => boolean
  hasValidToken: (nowMs?: number) => boolean
  getAuthorizationHeader: (scheme?: string) => string | null
  subscribe: (listener: AuthTokenListener) => () => void
}

function parseExpiresAt(value: number | string | null | undefined): number | null {
  if (value === null || value === undefined || value === '')
    return null
  const num = typeof value === 'string'
    ? Number(value.trim())
    : value
  return Number.isFinite(num) && num > 0
    ? num
    : null
}

/**
 * Manages persisted auth session tokens with optional expiry checking and subscriber notifications.
 */
export function createAuthTokenManager(
  options: AuthTokenManagerOptions = {},
): AuthTokenManager {
  const storage = createStorage<AuthStorageSchema>(
    options.storageType ?? 'local',
    options.prefix ?? 'ciallo_admin_',
    options.storage,
  )
  const listeners = new Set<AuthTokenListener>()

  function notify(token: string | null): void {
    for (const listener of [...listeners]) {
      try {
        listener(token)
      }
      catch {
        // Isolate subscriber exceptions.
      }
    }
  }

  function readRecord(): StoredAuthToken | null {
    const record = storage.get('authToken')
    if (!record || typeof record.token !== 'string' || record.token.trim().length === 0) {
      return null
    }
    return record
  }

  function isTokenExpired(nowMs = Date.now()): boolean {
    const record = readRecord()
    if (!record)
      return true
    if (record.expiresAtMs === null || record.expiresAtMs === undefined) {
      return false
    }
    return nowMs >= record.expiresAtMs
  }

  return {
    getToken(): string | null {
      const record = readRecord()
      if (!record)
        return null
      if (
        record.expiresAtMs !== null
        && record.expiresAtMs !== undefined
        && Date.now() >= record.expiresAtMs
      ) {
        storage.remove('authToken')
        notify(null)
        return null
      }
      return record.token
    },

    getExpiresAtMs(): number | null {
      const record = readRecord()
      return record?.expiresAtMs ?? null
    },

    setToken(token: string, expiresAtMs?: number | string | null): void {
      const trimmed = token.trim()
      if (trimmed.length === 0) {
        this.clearToken()
        return
      }
      const parsedExpiry = parseExpiresAt(expiresAtMs)
      storage.set('authToken', { token: trimmed, expiresAtMs: parsedExpiry })
      notify(trimmed)
    },

    clearToken(): void {
      storage.remove('authToken')
      notify(null)
    },

    isTokenExpired,

    hasValidToken(nowMs = Date.now()): boolean {
      const record = readRecord()
      if (!record)
        return false
      return !isTokenExpired(nowMs)
    },

    getAuthorizationHeader(scheme = 'Bearer'): string | null {
      const token = this.getToken()
      if (!token)
        return null
      const normalizedScheme = scheme.trim()
      if (normalizedScheme.length === 0)
        return token
      return token.startsWith(`${normalizedScheme} `)
        ? token
        : `${normalizedScheme} ${token}`
    },

    subscribe(listener: AuthTokenListener): () => void {
      listeners.add(listener)
      return () => {
        listeners.delete(listener)
      }
    },
  }
}
