import { h } from 'vue'
import { NIcon } from 'naive-ui'
import type { DropdownOption, MenuOption } from 'naive-ui'
import type { NavMenuItem } from '@ciallo-admin/api-client'
import { getNavMenuKey, normalizeMenuLocation, normalizePath } from '@web/common'
import DynamicIcon from '@/components/DynamicIcon.vue'
import { resolveMenuLabel } from '@/locales'

export interface AppMenuItem {
  id: string
  label: string
  key: string
  path?: string
  iconName?: string
  isExternal: boolean
  externalUrl?: string
  keepAlive: boolean
  children?: AppMenuItem[]
}

export interface BreadcrumbEntry {
  label: string
  key: string
  path?: string
  iconName?: string
  hasChildren: boolean
  dropdownOptions?: DropdownOption[]
}

export type TranslateFn = (key: string) => string

/**
 * Normalizes seeded menu route paths so `/system-group` (from `migrate.mbt`) maps cleanly
 * to `/system` in `SEEDED_MENU_I18N_KEYS`.
 */
export function localizeMenuRouteTitle(
  routePath: string | null | undefined,
  fallbackTitle: string,
  translate?: TranslateFn,
): string {
  const normalized = routePath
    ? normalizePath(routePath)
    : ''
  const lookupPath = normalized === '/system-group'
    ? '/system'
    : normalized
  return resolveMenuLabel(lookupPath, fallbackTitle, translate)
}

export function renderMenuIcon(iconName?: string | null) {
  if (!iconName)
    return undefined
  return () => h(NIcon, null, {
    default: () => h(DynamicIcon, { name: iconName, size: 18 }),
  })
}

export function visibleNavMenus(menus: readonly NavMenuItem[]): NavMenuItem[] {
  const out: NavMenuItem[] = []
  for (const item of menus) {
    if (item.visible === 0 || item.menuType === 'BUTTON')
      continue
    const children = item.children
      ? visibleNavMenus(item.children)
      : []
    if (item.menuType === 'DIR' && children.length === 0 && !item.routePath) {
      continue
    }
    out.push({
      ...item,
      children,
    })
  }
  return out
}

export function flattenNavMenus(menus: readonly NavMenuItem[]): NavMenuItem[] {
  const result: NavMenuItem[] = []
  const visit = (nodes: readonly NavMenuItem[]): void => {
    for (const node of nodes) {
      result.push(node)
      if (node.children && node.children.length > 0) {
        visit(node.children)
      }
    }
  }
  visit(menus)
  return result
}

export function convertNavMenus(
  menus: readonly NavMenuItem[],
  translate?: TranslateFn,
): AppMenuItem[] {
  return visibleNavMenus(menus).map((item) => {
    const isExternal = item.isExternal === 1
    const path = isExternal ? undefined : item.routePath
    const children
      = item.children && item.children.length > 0
        ? convertNavMenus(item.children, translate)
        : undefined

    return {
      id: item.id,
      label: localizeMenuRouteTitle(item.routePath, item.label, translate),
      key: getNavMenuKey(item),
      path,
      iconName: item.icon,
      isExternal,
      externalUrl: item.externalUrl,
      keepAlive: item.keepAlive === 1,
      children,
    }
  })
}

export function transformToMenuOptions(items: readonly AppMenuItem[]): MenuOption[] {
  return items.map((item) => {
    const option: MenuOption = {
      label: item.label,
      key: item.key,
      icon: renderMenuIcon(item.iconName),
    }
    if (item.children && item.children.length > 0) {
      option.children = transformToMenuOptions(item.children)
    }
    return option
  })
}

export function findMenuAncestors(
  items: readonly AppMenuItem[],
  currentPath: string,
  ancestors: AppMenuItem[] = [],
): AppMenuItem[] | null {
  const target = normalizeMenuLocation(currentPath)
  for (const item of items) {
    const chain = [...ancestors, item]
    const itemPath = item.path || (item.key.startsWith('/')
      ? item.key
      : '')
    if (item.children && item.children.length > 0) {
      const found = findMenuAncestors(item.children, target, chain)
      if (found)
        return found
    }
    if (itemPath && normalizeMenuLocation(itemPath) === target) {
      return chain
    }
  }
  return null
}

export function findFirstLeafPath(item: AppMenuItem): string | undefined {
  if (item.path && item.path.startsWith('/') && (!item.children || item.children.length === 0)) {
    return item.path
  }
  if (item.children && item.children.length > 0) {
    for (const child of item.children) {
      const p = findFirstLeafPath(child)
      if (p)
        return p
    }
  }
  if (item.path && item.path.startsWith('/')) {
    return item.path
  }
  if (item.key.startsWith('/') && (!item.children || item.children.length === 0)) {
    return item.key
  }
  return undefined
}

export function findLeafPathByKey(
  items: readonly AppMenuItem[],
  key: string,
): string | undefined {
  for (const item of items) {
    if (item.key === key || item.path === key) {
      return findFirstLeafPath(item)
    }
    if (item.children && item.children.length > 0) {
      const found = findLeafPathByKey(item.children, key)
      if (found)
        return found
    }
  }
  return undefined
}

function convertToDropdownOptions(
  children: readonly AppMenuItem[],
  currentPath: string,
): DropdownOption[] {
  const normalizedCurrent = normalizeMenuLocation(currentPath)
  return children.map((child) => {
    const childTarget = child.path || child.key
    const isCurrent = normalizeMenuLocation(childTarget) === normalizedCurrent
    const opt: DropdownOption = {
      key: childTarget,
      label: () =>
        h('div', { class: 'flex items-center justify-between gap-3 min-w-32 py-0.5' }, [
          h(
            'span',
            {
              class: isCurrent
                ? 'text-primary font-medium text-14'
                : 'text-text-1 text-14 transition-colors',
            },
            child.label,
          ),
          isCurrent
            ? h('div', { class: 'i-tabler-check text-xs text-primary' })
            : null,
        ]),
      icon: renderMenuIcon(child.iconName),
    }
    if (child.children && child.children.length > 0) {
      opt.children = convertToDropdownOptions(child.children, currentPath)
    }
    return opt
  })
}

export function getBreadcrumbEntries(
  currentPath: string,
  menuList: readonly AppMenuItem[],
  fallbackTitle?: string,
  translate?: TranslateFn,
): BreadcrumbEntry[] {
  const normalized = normalizePath(currentPath)
  const homeMenu = menuList.find(
    item => normalizePath(item.path || item.key) === '/home',
  )
  const homeLabel
    = homeMenu?.label || localizeMenuRouteTitle('/home', 'Dashboard', translate)
  const topLevelMenus = menuList.filter(item => item !== homeMenu)
  const homeDropdown
    = topLevelMenus.length > 0
      ? convertToDropdownOptions(topLevelMenus, normalized)
      : undefined

  const homeEntry: BreadcrumbEntry = {
    label: homeLabel,
    key: homeMenu?.key || '/home',
    path: '/home',
    iconName: homeMenu?.iconName || 'i-tabler-layout-dashboard',
    hasChildren: Boolean(homeDropdown && homeDropdown.length > 0),
    dropdownOptions: homeDropdown,
  }

  if (normalized === '/' || normalized === '/home') {
    return [homeEntry]
  }

  const chain = findMenuAncestors(menuList, normalized)
  if (!chain || chain.length === 0) {
    const localizedFallback = localizeMenuRouteTitle(
      normalized,
      fallbackTitle || normalized,
      translate,
    )
    return [
      homeEntry,
      {
        label: localizedFallback,
        key: normalized,
        path: normalized,
        hasChildren: false,
      },
    ]
  }

  const filteredChain = chain.filter(node => node !== homeMenu)
  const chainEntries: BreadcrumbEntry[] = filteredChain.map((node) => {
    const hasChildren = Boolean(node.children && node.children.length > 0)
    return {
      label: node.label,
      key: node.key,
      path: hasChildren ? undefined : node.path,
      iconName: node.iconName,
      hasChildren,
      dropdownOptions:
        hasChildren && node.children
          ? convertToDropdownOptions(node.children, normalized)
          : undefined,
    }
  })

  return [homeEntry, ...chainEntries]
}

export function getExpandedKeys(
  currentPath: string,
  menuList: readonly AppMenuItem[],
): string[] {
  const chain = findMenuAncestors(menuList, normalizePath(currentPath))
  if (!chain || chain.length <= 1)
    return []
  return chain.slice(0, -1).map(item => item.key)
}

export function getActiveKey(
  currentPath: string,
  menuList: readonly AppMenuItem[],
): string {
  const normalized = normalizePath(currentPath)
  const chain = findMenuAncestors(menuList, normalized)
  if (!chain || chain.length === 0) {
    return normalized === '/'
      ? '/home'
      : normalized
  }
  return chain[chain.length - 1]?.key ?? normalized
}
