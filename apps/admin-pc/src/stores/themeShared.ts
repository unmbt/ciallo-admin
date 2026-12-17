import { colord, extend } from 'colord'
import mixPlugin from 'colord/plugins/mix'
import { defu } from 'defu'
import type { GlobalThemeOverrides } from 'naive-ui'
import { themeSettings } from '@/theme/settings'
import {

  themeVars,
} from '@/theme/vars'
import type { BaseThemeToken, ColorPaletteNumber, ThemeColor, ThemeColorKey, ThemePaletteColor, ThemeSetting } from '@/theme/vars'

extend([mixPlugin])

const DARK_CLASS = 'dark'

const PALETTE_NUMBERS: readonly ColorPaletteNumber[] = [
  50,
  100,
  200,
  300,
  400,
  500,
  600,
  700,
  800,
  900,
  950,
]

const LIGHT_MIX_RATIOS: Record<ColorPaletteNumber, { target: '#ffffff' | '#000000', ratio: number }> = {
  50: { target: '#ffffff', ratio: 0.92 },
  100: { target: '#ffffff', ratio: 0.82 },
  200: { target: '#ffffff', ratio: 0.66 },
  300: { target: '#ffffff', ratio: 0.46 },
  400: { target: '#ffffff', ratio: 0.24 },
  500: { target: '#ffffff', ratio: 0 },
  600: { target: '#000000', ratio: 0.14 },
  700: { target: '#000000', ratio: 0.28 },
  800: { target: '#000000', ratio: 0.42 },
  900: { target: '#000000', ratio: 0.56 },
  950: { target: '#000000', ratio: 0.72 },
}

export function getPaletteColorByNumber(hex: string, num: ColorPaletteNumber): string {
  const base = colord(hex)
  if (!base.isValid()) {
    return hex
  }
  const spec = LIGHT_MIX_RATIOS[num]
  if (spec.ratio === 0) {
    return base.toHex()
  }
  return base.mix(spec.target, spec.ratio).toHex()
}

export function addColorAlpha(color: string, alpha: number): string {
  const c = colord(color)
  return c.isValid()
    ? c.alpha(alpha).toRgbString()
    : color
}

function getRgbTriplet(color: string): string {
  const c = colord(color)
  if (!c.isValid()) {
    return '0 0 0'
  }
  const { r, g, b } = c.toRgb()
  return `${r} ${g} ${b}`
}

function createThemePaletteColors(colors: ThemeColor): ThemePaletteColor {
  const colorKeys = Object.keys(colors) as ThemeColorKey[]
  const palette = {} as Record<string, string>

  for (const key of colorKeys) {
    const baseHex = colors[key]
    palette[key] = baseHex
    for (const num of PALETTE_NUMBERS) {
      palette[`${key}-${num}`] = getPaletteColorByNumber(baseHex, num)
    }
  }

  return palette as ThemePaletteColor
}

export function createThemeToken(
  colors: ThemeColor,
  tokens?: ThemeSetting['tokens'],
): { themeTokens: BaseThemeToken, darkThemeTokens: BaseThemeToken } {
  const paletteColors = createThemePaletteColors(colors)
  const { light, dark } = tokens || themeSettings.tokens

  const themeTokens: BaseThemeToken = {
    colors: {
      ...paletteColors,
      nprogress: paletteColors.primary,
      ...light.colors,
    },
    boxShadow: {
      ...light.boxShadow,
    },
  }

  const darkThemeTokens: BaseThemeToken = {
    colors: {
      ...themeTokens.colors,
      ...(dark?.colors ?? {}),
    },
    boxShadow: {
      ...themeTokens.boxShadow,
      ...(dark?.boxShadow ?? {}),
    },
  }

  return { themeTokens, darkThemeTokens }
}

function getCssVarByTokens(tokens: BaseThemeToken): string {
  const styles: string[] = []
  const stripVar = (val: string) => val.replace('var(', '').replace(')', '')
  const stripRgb = (val: string) => val.replace('rgb(', '').replace(')', '')

  for (const [groupKey, groupValues] of Object.entries(themeVars)) {
    const tokenGroup = tokens[groupKey as keyof BaseThemeToken] as Record<string, string>
    for (const [tokenKey, cssExpr] of Object.entries(groupValues)) {
      let varName = stripVar(cssExpr)
      let cssVal = tokenGroup[tokenKey]
      if (!cssVal)
        continue

      if (groupKey === 'colors') {
        varName = stripRgb(varName)
        cssVal = getRgbTriplet(cssVal)
      }
      styles.push(`${varName}: ${cssVal}`)
    }
  }

  return styles.join(';\n  ')
}

export function addThemeVarsToGlobal(
  tokens: BaseThemeToken,
  darkTokens: BaseThemeToken,
): void {
  if (typeof document === 'undefined')
    return

  const lightVars = getCssVarByTokens(tokens)
  const darkVars = getCssVarByTokens(darkTokens)
  const css = `:root {\n  ${lightVars};\n}\nhtml.${DARK_CLASS} {\n  ${darkVars};\n}`

  const styleId = 'theme-vars'
  let style = document.getElementById(styleId) as HTMLStyleElement | null
  if (!style) {
    style = document.createElement('style')
    style.id = styleId
    document.head.appendChild(style)
  }
  style.textContent = css
}

export function toggleCssDarkMode(darkMode = false): void {
  if (typeof document === 'undefined')
    return
  document.documentElement.classList.toggle(DARK_CLASS, darkMode)
}

export function toggleAuxiliaryColorModes(
  grayscaleMode = false,
  colorWeakness = false,
): void {
  if (typeof document === 'undefined')
    return
  document.documentElement.style.filter = [
    grayscaleMode ? 'grayscale(100%)' : '',
    colorWeakness ? 'invert(80%)' : '',
  ]
    .filter(Boolean)
    .join(' ')
}

type NaiveColorScene = '' | 'Suppl' | 'Hover' | 'Pressed' | 'Active'
type NaiveColorKey = `${ThemeColorKey}Color${NaiveColorScene}`
type NaiveThemeColor = Partial<Record<NaiveColorKey, string>>

function getNaiveThemeColors(colors: ThemeColor): NaiveThemeColor {
  const result: NaiveThemeColor = {}
  const entries = Object.entries(colors) as [ThemeColorKey, string][]

  for (const [key, value] of entries) {
    result[`${key}Color`] = value
    result[`${key}ColorSuppl`] = value
    result[`${key}ColorHover`] = getPaletteColorByNumber(value, 400)
    result[`${key}ColorPressed`] = getPaletteColorByNumber(value, 700)
    result[`${key}ColorActive`] = addColorAlpha(value, 0.12)
  }

  return result
}

export function getNaiveTheme(
  colors: ThemeColor,
  settings: ThemeSetting,
  darkMode: boolean,
  overrides?: GlobalThemeOverrides,
): GlobalThemeOverrides {
  const radius = `${settings.themeRadius}px`
  const primaryActiveBg = darkMode
    ? addColorAlpha(colors.primary, 0.18)
    : addColorAlpha(colors.primary, 0.1)

  const baseTheme: GlobalThemeOverrides = darkMode
    ? {
        common: {
          ...getNaiveThemeColors(colors),
          borderRadius: radius,
          bodyColor: '#101014',
          cardColor: '#18181c',
          tableColor: '#18181c',
          modalColor: '#1e1e24',
          popoverColor: '#1e1e24',
          borderColor: '#2d2d34',
          dividerColor: '#26262d',
          fontFamily:
            'PingFang SC, "Source Han Sans SC", "Noto Sans SC", "Microsoft YaHei", -apple-system, sans-serif',
        },
        LoadingBar: {
          colorLoading: colors.primary,
        },
        Button: {
          borderRadiusMedium: radius,
          borderRadiusSmall: '4px',
          borderRadiusLarge: '8px',
        },
        Card: {
          borderRadius: '8px',
          borderColor: '#2d2d34',
        },
        Menu: {
          itemTextColorActive: colors.primary,
          itemTextColorActiveHover: colors.primary,
          itemColorActive: primaryActiveBg,
          itemColorActiveHover: primaryActiveBg,
          itemIconColorActive: colors.primary,
          itemIconColorActiveHover: colors.primary,
          itemTextColorHover: colors.primary,
          itemIconColorHover: colors.primary,
          borderRadius: '6px',
          fontSize: '14px',
        },
        Tabs: {
          tabTextColorActiveLine: colors.primary,
          tabTextColorHoverLine: colors.primary,
          barColor: colors.primary,
          tabFontWeightActive: '600',
        },
      }
    : {
        common: {
          ...getNaiveThemeColors(colors),
          borderRadius: radius,
          textColorBase: '#171819',
          textColor1: '#171819',
          textColor2: '#444444',
          textColor3: '#888888',
          textColorDisabled: '#CCCCCC',
          borderColor: '#E5E5E5',
          dividerColor: '#F0F0F0',
          bodyColor: '#F4F6F9',
          cardColor: '#FFFFFF',
          tableColor: '#FFFFFF',
          modalColor: '#FFFFFF',
          popoverColor: '#FFFFFF',
          fontFamily:
            'PingFang SC, "Source Han Sans SC", "Noto Sans SC", "Microsoft YaHei", -apple-system, sans-serif',
        },
        LoadingBar: {
          colorLoading: colors.primary,
        },
        Button: {
          borderRadiusMedium: radius,
          borderRadiusSmall: '4px',
          borderRadiusLarge: '8px',
          textColorPrimary: '#FFFFFF',
          textColorTextPrimary: colors.primary,
        },
        Card: {
          borderColor: '#E5E5E5',
          borderRadius: '8px',
          titleFontSizeMedium: '18px',
          titleTextColor: '#171819',
          titleFontWeight: '600',
          boxShadow: '0 1px 3px 0 rgba(0, 0, 0, 0.04), 0 1px 2px -1px rgba(0, 0, 0, 0.04)',
        },
        DataTable: {
          thColor: '#FAFAFA',
          thTextColor: '#171819',
          thFontWeight: '600',
          borderColor: '#E5E5E5',
          tdColorHover: '#F5F8FF',
          fontSizeMedium: '14px',
        },
        Menu: {
          itemTextColorActive: colors.primary,
          itemTextColorActiveHover: colors.primary,
          itemColorActive: primaryActiveBg,
          itemColorActiveHover: primaryActiveBg,
          itemIconColorActive: colors.primary,
          itemIconColorActiveHover: colors.primary,
          itemTextColorHover: colors.primary,
          itemIconColorHover: colors.primary,
          borderRadius: '6px',
          fontSize: '14px',
        },
        Tag: {
          borderRadius: '4px',
        },
        Descriptions: {
          thColor: '#FAFAFA',
          thTextColor: '#444444',
          thFontWeight: '500',
          borderColor: '#E5E5E5',
          tdTextColor: '#171819',
          titleTextColor: '#171819',
        },
        Tabs: {
          tabTextColorActiveLine: colors.primary,
          tabTextColorHoverLine: colors.primary,
          barColor: colors.primary,
          tabFontWeightActive: '600',
        },
      }

  return overrides
    ? defu(overrides, baseTheme)
    : baseTheme
}
