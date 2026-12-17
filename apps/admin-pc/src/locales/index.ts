import { createI18n } from 'vue-i18n'
import { dateEnUS, dateZhCN, enUS as naiveEnUS, zhCN as naiveZhCN } from 'naive-ui'
import type { NDateLocale, NLocale } from 'naive-ui'
import zhCN from './zh-CN'
import enUS from './en-US'

export type AppLocale = 'zh-CN' | 'en-US'

export const DEFAULT_LOCALE: AppLocale = 'zh-CN'

export const SUPPORTED_LOCALES: readonly { value: AppLocale, label: string, shortLabel: string }[] = [
  { value: 'zh-CN', label: '简体中文', shortLabel: '中文' },
  { value: 'en-US', label: 'English', shortLabel: 'EN' },
]

export const LOCALE_STORAGE_KEY = 'ciallo_admin_locale'

export function isSupportedLocale(value: unknown): value is AppLocale {
  return value === 'zh-CN' || value === 'en-US'
}

export function readStoredLocale(): AppLocale {
  if (typeof window === 'undefined')
    return DEFAULT_LOCALE
  try {
    const raw = window.localStorage.getItem(LOCALE_STORAGE_KEY)
    if (isSupportedLocale(raw))
      return raw
  }
  catch {
    // Ignore storage access errors in restricted environments.
  }
  return DEFAULT_LOCALE
}

export const i18n = createI18n({
  legacy: false,
  locale: readStoredLocale(),
  fallbackLocale: DEFAULT_LOCALE,
  messages: {
    'zh-CN': zhCN,
    'en-US': enUS,
  },
})

export function setAppLocale(locale: AppLocale): void {
  i18n.global.locale.value = locale
  if (typeof document !== 'undefined') {
    document.documentElement.lang = locale
  }
  if (typeof window !== 'undefined') {
    try {
      window.localStorage.setItem(LOCALE_STORAGE_KEY, locale)
    }
    catch {
      // Ignore storage access errors.
    }
  }
}

export function getAppLocale(): AppLocale {
  const current = i18n.global.locale.value
  return isSupportedLocale(current)
    ? current
    : DEFAULT_LOCALE
}

export function getNaiveLocale(locale: AppLocale): { locale: NLocale, dateLocale: NDateLocale } {
  if (locale === 'en-US') {
    return { locale: naiveEnUS, dateLocale: dateEnUS }
  }
  return { locale: naiveZhCN, dateLocale: dateZhCN }
}

/** Maps all 17 seeded `sys_menu.route_path` entries to `menu.*` i18n keys */
export const SEEDED_MENU_I18N_KEYS: Readonly<Record<string, string>> = {
  '/home': 'menu.home',
  '/system': 'menu.system',
  '/system/user': 'menu.systemUser',
  '/system/role': 'menu.systemRole',
  '/system/menu': 'menu.systemMenu',
  '/system/dict': 'menu.systemDict',
  '/system/region': 'menu.systemRegion',
  '/system/file': 'menu.systemFile',
  '/system/log-center': 'menu.logCenter',
  '/system/log-center/login': 'menu.loginLog',
  '/system/log-center/operation': 'menu.opLog',
  '/system/log-center/action': 'menu.actionLog',
  '/system/job': 'menu.systemJob',
  '/service-center': 'menu.serviceCenter',
  '/service-center/services': 'menu.proxyServices',
  '/service-center/endpoints': 'menu.proxyEndpoints',
  '/service-center/structures': 'menu.proxyStructures',
}

function normalizeMenuPath(path?: string | null): string {
  if (!path)
    return ''
  const trimmed = path.trim()
  if (!trimmed)
    return ''
  const withSlash = trimmed.startsWith('/')
    ? trimmed
    : `/${trimmed}`
  let end = withSlash.length
  while (end > 1 && withSlash[end - 1] === '/') {
    end -= 1
  }
  return withSlash.slice(0, end)
}

/**
 * Resolves a localized display label for a menu route (Chinese by default, live-switching
 * with `vue-i18n`). Falls back to `fallbackTitle` for custom user-created menus.
 */
export function resolveMenuLabel(
  routePath: string | null | undefined,
  fallbackTitle: string,
  translate?: (key: string) => string,
): string {
  const normalized = normalizeMenuPath(routePath)
  const i18nKey = SEEDED_MENU_I18N_KEYS[normalized]
  if (!i18nKey)
    return fallbackTitle
  if (translate)
    return translate(i18nKey)
  return String(i18n.global.t(i18nKey))
}
