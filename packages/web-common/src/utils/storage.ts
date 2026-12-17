export type StorageType = 'local' | 'session'

/**
 * Minimal Storage interface compatible with Web Storage (`localStorage` / `sessionStorage`)
 * and in-memory test/SSR implementations.
 */
export interface StorageLike {
  readonly length: number
  key: (index: number) => string | null
  getItem: (key: string) => string | null
  setItem: (key: string, value: string) => void
  removeItem: (key: string) => void
  clear: () => void
}

/**
 * Creates an isolated in-memory Storage implementation (used in SSR / Node tests).
 */
export function createMemoryStorage(): StorageLike {
  const map = new Map<string, string>()
  return {
    get length() {
      return map.size
    },
    key(index: number): string | null {
      const keys = [
        ...map.keys(),
      ]
      return keys[index] ?? null
    },
    getItem(key: string): string | null {
      return map.has(key)
        ? (map.get(key) ?? null)
        : null
    },
    setItem(key: string, value: string): void {
      map.set(key, String(value))
    },
    removeItem(key: string): void {
      map.delete(key)
    },
    clear(): void {
      map.clear()
    },
  }
}

function resolveBrowserStorage(type: StorageType): StorageLike {
  try {
    if (typeof window !== 'undefined') {
      const target
        = type === 'session'
          ? window.sessionStorage
          : window.localStorage
      if (target)
        return target
    }
  }
  catch {
    // Fallback to memory storage when browser storage is unavailable or blocked.
  }
  return createMemoryStorage()
}

export interface TypedStorage<T extends Record<string, unknown>> {
  set: <K extends keyof T & string>(key: K, value: T[K]) => void
  get: <K extends keyof T & string>(key: K) => T[K] | null
  has: <K extends keyof T & string>(key: K) => boolean
  remove: <K extends keyof T & string>(key: K) => void
  clear: () => void
}

/**
 * Creates a strictly-typed JSON storage wrapper with optional key prefix isolation.
 * Falls back safely to in-memory storage when running outside a browser (SSR/tests).
 */
export function createStorage<T extends Record<string, unknown>>(
  type: StorageType,
  storagePrefix = '',
  customStorage?: StorageLike,
): TypedStorage<T> {
  const stg = customStorage ?? resolveBrowserStorage(type)
  const fullKey = (key: string): string => `${storagePrefix}${key}`

  return {
    set<K extends keyof T & string>(key: K, value: T[K]): void {
      const serialized = JSON.stringify(value)
      if (serialized === undefined) {
        stg.removeItem(fullKey(key))
        return
      }
      stg.setItem(fullKey(key), serialized)
    },

    get<K extends keyof T & string>(key: K): T[K] | null {
      const raw = stg.getItem(fullKey(key))
      if (raw === null)
        return null
      try {
        const parsed: unknown = JSON.parse(raw)
        if (parsed !== null && parsed !== undefined) {
          return parsed as T[K]
        }
      }
      catch {
        // Corrupt payload; remove entry below.
      }
      stg.removeItem(fullKey(key))
      return null
    },

    has<K extends keyof T & string>(key: K): boolean {
      return stg.getItem(fullKey(key)) !== null
    },

    remove<K extends keyof T & string>(key: K): void {
      stg.removeItem(fullKey(key))
    },

    clear(): void {
      if (storagePrefix.length === 0) {
        stg.clear()
        return
      }
      const keysToRemove: string[] = []
      for (let i = 0; i < stg.length; i += 1) {
        const k = stg.key(i)
        if (k !== null && k.startsWith(storagePrefix)) {
          keysToRemove.push(k)
        }
      }
      for (const k of keysToRemove) {
        stg.removeItem(k)
      }
    },
  }
}
