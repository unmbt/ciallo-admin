import { afterEach, describe, expect, it } from 'vitest'
import { dateEnUS, dateZhCN, enUS as naiveEnUS, zhCN as naiveZhCN } from 'naive-ui'
import {
  DEFAULT_LOCALE,
  getAppLocale,
  getNaiveLocale,
  isSupportedLocale,
  LOCALE_STORAGE_KEY,
  readStoredLocale,
  resolveMenuLabel,
  SEEDED_MENU_I18N_KEYS,
  setAppLocale,
  SUPPORTED_LOCALES,
} from '@/locales'
import zhCN from '@/locales/zh-CN'
import enUS from '@/locales/en-US'

function collectLeafKeys(
  obj: Record<string, unknown>,
  prefix = '',
): string[] {
  const keys: string[] = []
  for (const [k, v] of Object.entries(obj)) {
    const path = prefix
      ? `${prefix}.${k}`
      : k
    if (typeof v === 'object' && v !== null && !Array.isArray(v)) {
      keys.push(...collectLeafKeys(v as Record<string, unknown>, path))
    }
    else {
      keys.push(path)
    }
  }
  return keys.sort()
}

function readLeafValue(obj: Record<string, unknown>, keyPath: string): unknown {
  let cursor: unknown = obj
  for (const part of keyPath.split('.')) {
    if (typeof cursor !== 'object' || cursor === null)
      return undefined
    cursor = (cursor as Record<string, unknown>)[part]
  }
  return cursor
}

describe('locales (vue-i18n zh-CN / en-US)', () => {
  afterEach(() => {
    window.localStorage.removeItem(LOCALE_STORAGE_KEY)
    setAppLocale(DEFAULT_LOCALE)
  })

  it('defaults to zh-CN and supports strictly zh-CN and en-US', () => {
    expect(DEFAULT_LOCALE).toBe('zh-CN')
    expect(SUPPORTED_LOCALES.map(item => item.value)).toEqual([
      'zh-CN',
      'en-US',
    ])
    expect(isSupportedLocale('zh-CN')).toBe(true)
    expect(isSupportedLocale('en-US')).toBe(true)
    expect(isSupportedLocale('ja-JP')).toBe(false)
    expect(isSupportedLocale('')).toBe(false)
    expect(readStoredLocale()).toBe('zh-CN')
  })

  it('switches app locale and syncs document lang + localStorage', () => {
    setAppLocale('en-US')
    expect(getAppLocale()).toBe('en-US')
    expect(document.documentElement.lang).toBe('en-US')
    expect(window.localStorage.getItem(LOCALE_STORAGE_KEY)).toBe('en-US')
    expect(readStoredLocale()).toBe('en-US')

    setAppLocale('zh-CN')
    expect(getAppLocale()).toBe('zh-CN')
    expect(document.documentElement.lang).toBe('zh-CN')
    expect(window.localStorage.getItem(LOCALE_STORAGE_KEY)).toBe('zh-CN')
  })

  it('maps zh-CN and en-US to matching Naive UI locale bundles', () => {
    const zhBundle = getNaiveLocale('zh-CN')
    expect(zhBundle.locale).toBe(naiveZhCN)
    expect(zhBundle.dateLocale).toBe(dateZhCN)

    const enBundle = getNaiveLocale('en-US')
    expect(enBundle.locale).toBe(naiveEnUS)
    expect(enBundle.dateLocale).toBe(dateEnUS)
  })

  it('resolves all 17 seeded sys_menu routes in zh-CN and en-US with fallback for custom routes', () => {
    const seededRoutes = Object.keys(SEEDED_MENU_I18N_KEYS)
    expect(seededRoutes).toHaveLength(17)

    setAppLocale('zh-CN')
    for (const route of seededRoutes) {
      const zhLabel = resolveMenuLabel(route, 'FALLBACK')
      expect(zhLabel).not.toBe('FALLBACK')
      expect(zhLabel.trim().length).toBeGreaterThan(0)
    }
    expect(resolveMenuLabel('/home', 'Dashboard')).toBe(zhCN.menu.home)
    expect(resolveMenuLabel('system/job/', 'Jobs')).toBe(zhCN.menu.systemJob)
    expect(resolveMenuLabel('/service-center/services', 'Services')).toBe(
      zhCN.menu.proxyServices,
    )

    setAppLocale('en-US')
    for (const route of seededRoutes) {
      const enLabel = resolveMenuLabel(route, 'FALLBACK')
      expect(enLabel).not.toBe('FALLBACK')
      expect(enLabel.trim().length).toBeGreaterThan(0)
    }
    expect(resolveMenuLabel('/home', 'Dashboard')).toBe(enUS.menu.home)
    expect(resolveMenuLabel('/system/job', 'Jobs')).toBe(enUS.menu.systemJob)

    // Custom / unseeded routes preserve their backend fallback title
    expect(resolveMenuLabel('/custom/report', 'Custom Report')).toBe(
      'Custom Report',
    )
    expect(resolveMenuLabel(null, 'Untitled')).toBe('Untitled')
  })

  it('maintains exact leaf key parity and non-empty strings between zh-CN and en-US', () => {
    const zhRecord = zhCN as unknown as Record<string, unknown>
    const enRecord = enUS as unknown as Record<string, unknown>

    const zhKeys = collectLeafKeys(zhRecord)
    const enKeys = collectLeafKeys(enRecord)

    expect(enKeys).toEqual(zhKeys)
    expect(zhKeys.length).toBeGreaterThan(150)

    for (const key of zhKeys) {
      const zhVal = readLeafValue(zhRecord, key)
      const enVal = readLeafValue(enRecord, key)
      expect(typeof zhVal).toBe('string')
      expect(typeof enVal).toBe('string')
      expect((zhVal as string).trim().length).toBeGreaterThan(0)
      expect((enVal as string).trim().length).toBeGreaterThan(0)
    }
  })
})
