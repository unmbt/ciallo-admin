import { addCollection } from '@iconify/vue'

type IconifyJSONType = Parameters<typeof addCollection>[0]

export type SupportedIconCollection = 'tabler' | 'carbon' | 'line-md'

const loadedCollections = new Set<SupportedIconCollection>()
const pendingLoads = new Map<SupportedIconCollection, Promise<void>>()
let cachedTablerNames: string[] | null = null

/**
 * Normalizes icon identifiers into Iconify `<prefix>:<name>` format.
 * Supports:
 * - `tabler:layout-dashboard` / `carbon:home` / `line-md:sun`
 * - `i-tabler-layout-dashboard` / `i-carbon-home` / `i-line-md-sun`
 * - Bare icon names like `layout-dashboard` (defaults to `tabler:`)
 */
export function normalizeIconifyName(raw?: string | null): string {
  const trimmed = raw?.trim() ?? ''
  if (!trimmed)
    return ''

  if (trimmed.includes(':'))
    return trimmed

  if (trimmed.startsWith('i-line-md-'))
    return `line-md:${trimmed.slice('i-line-md-'.length)}`

  if (trimmed.startsWith('i-tabler-'))
    return `tabler:${trimmed.slice('i-tabler-'.length)}`

  if (trimmed.startsWith('i-carbon-'))
    return `carbon:${trimmed.slice('i-carbon-'.length)}`

  if (trimmed.startsWith('i-')) {
    const rest = trimmed.slice(2)
    const dashIndex = rest.indexOf('-')
    if (dashIndex > 0 && dashIndex < rest.length - 1) {
      return `${rest.slice(0, dashIndex)}:${rest.slice(dashIndex + 1)}`
    }
  }

  return `tabler:${trimmed}`
}

export function detectIconCollection(normalizedIcon: string): SupportedIconCollection | null {
  if (normalizedIcon.startsWith('tabler:'))
    return 'tabler'
  if (normalizedIcon.startsWith('carbon:'))
    return 'carbon'
  if (normalizedIcon.startsWith('line-md:'))
    return 'line-md'
  return null
}

async function importCollectionJson(prefix: SupportedIconCollection): Promise<IconifyJSONType> {
  if (prefix === 'carbon') {
    const mod = await import('@iconify-json/carbon/icons.json')
    return ((mod as { default?: IconifyJSONType }).default ?? mod) as IconifyJSONType
  }
  if (prefix === 'line-md') {
    const mod = await import('@iconify-json/line-md/icons.json')
    return ((mod as { default?: IconifyJSONType }).default ?? mod) as IconifyJSONType
  }
  const mod = await import('@iconify-json/tabler/icons.json')
  return ((mod as { default?: IconifyJSONType }).default ?? mod) as IconifyJSONType
}

/**
 * Lazily loads an offline Iconify JSON collection and registers it with `@iconify/vue`.
 * Deduplicates concurrent requests per collection so initial page load stays lean.
 */
export function loadIconCollection(prefix: SupportedIconCollection = 'tabler'): Promise<void> {
  if (loadedCollections.has(prefix))
    return Promise.resolve()

  let promise = pendingLoads.get(prefix)
  if (!promise) {
    promise = (async () => {
      const collection = await importCollectionJson(prefix)
      addCollection(collection)
      if (prefix === 'tabler') {
        cachedTablerNames = Object.keys(collection.icons ?? {})
      }
      loadedCollections.add(prefix)
    })()
    pendingLoads.set(prefix, promise)
  }
  return promise
}

/** Loads the primary offline Tabler icon collection. */
export function loadLocalIcons(): Promise<void> {
  return loadIconCollection('tabler')
}

/** Returns all available Tabler icon names (without prefix). */
export async function loadTablerIconNames(): Promise<string[]> {
  if (!cachedTablerNames) {
    await loadLocalIcons()
  }
  return cachedTablerNames ?? []
}

export function isCollectionLoaded(prefix: SupportedIconCollection): boolean {
  return loadedCollections.has(prefix)
}

export function isTablerLoaded(): boolean {
  return loadedCollections.has('tabler')
}

/** Resets internal cache for unit test isolation. */
export function _resetIconLoaderForTest(): void {
  loadedCollections.clear()
  pendingLoads.clear()
  cachedTablerNames = null
}
