export type ThemeColorKey = 'primary' | 'info' | 'success' | 'warning' | 'error'

export type ColorPaletteNumber = 50 | 100 | 200 | 300 | 400 | 500 | 600 | 700 | 800 | 900 | 950

export type ThemeScheme = 'light' | 'dark' | 'auto'

export type TabMode = 'card' | 'chrome'
export type PageAnimateMode = 'fade-slide' | 'fade' | 'fade-bottom' | 'fade-scale' | 'none'

export type ThemeColor = Record<ThemeColorKey, string>

export type ThemePaletteColor = Record<ThemeColorKey, string>
  & Record<`${ThemeColorKey}-${ColorPaletteNumber}`, string>

export interface ThemeTokenColors {
  'container': string
  'layout': string
  'inverted': string
  'base-text': string
  'text-1': string
  'text-2': string
  'text-3': string
  'text-4': string
  'text-desc': string
  'line': string
  'divider': string
  'sub-divider': string
  'fill': string
  'fill-hover': string
}

export interface ThemeTokenBoxShadow {
  header: string
  sider: string
  tab: string
}

export interface ThemeTokenSet {
  colors: ThemeTokenColors
  boxShadow: ThemeTokenBoxShadow
}

export interface BaseThemeToken {
  colors: ThemePaletteColor & { nprogress: string } & ThemeTokenColors
  boxShadow: ThemeTokenBoxShadow
}

export interface ThemeWatermarkSetting {
  visible: boolean
  text: string
  enableUserName: boolean
  enableTime: boolean
  timeFormat: string
}

export interface ThemeSetting {
  themeScheme: ThemeScheme
  grayscale: boolean
  colorWeakness: boolean
  recommendColor: boolean
  themeColor: string
  themeRadius: number
  otherColor: Omit<ThemeColor, 'primary'>
  isInfoFollowPrimary: boolean
  page: {
    animate: boolean
    animateMode: PageAnimateMode
  }
  watermark: ThemeWatermarkSetting
  tokens: {
    light: ThemeTokenSet
    dark: {
      colors: Partial<ThemeTokenColors>
      boxShadow?: Partial<ThemeTokenBoxShadow>
    }
  }
}

function createColorPaletteVars(): ThemePaletteColor {
  const colors: ThemeColorKey[] = [
    'primary',
    'info',
    'success',
    'warning',
    'error',
  ]
  const colorPaletteNumbers: ColorPaletteNumber[] = [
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

  const colorPaletteVar = {} as Record<string, string>

  colors.forEach((color) => {
    colorPaletteVar[color] = `rgb(var(--${color}-color))`
    colorPaletteNumbers.forEach((number) => {
      colorPaletteVar[`${color}-${number}`] = `rgb(var(--${color}-${number}-color))`
    })
  })

  return colorPaletteVar as ThemePaletteColor
}

const colorPaletteVars = createColorPaletteVars()

/** UnoCSS theme vars bound to CSS custom properties (ported from demo-starter) */
export const themeVars = {
  colors: {
    ...colorPaletteVars,
    'nprogress': 'rgb(var(--nprogress-color))',
    'container': 'rgb(var(--container-bg-color))',
    'layout': 'rgb(var(--layout-bg-color))',
    'inverted': 'rgb(var(--inverted-bg-color))',
    'base-text': 'rgb(var(--base-text-color))',
    'text-1': 'rgb(var(--text-1-color))',
    'text-2': 'rgb(var(--text-2-color))',
    'text-3': 'rgb(var(--text-3-color))',
    'text-4': 'rgb(var(--text-4-color))',
    'text-desc': 'rgb(var(--text-desc-color))',
    'line': 'rgb(var(--line-color))',
    'divider': 'rgb(var(--divider-color))',
    'sub-divider': 'rgb(var(--sub-divider-color))',
    'fill': 'rgb(var(--fill-color))',
    'fill-hover': 'rgb(var(--fill-hover-color))',
  },
  boxShadow: {
    header: 'var(--header-box-shadow)',
    sider: 'var(--sider-box-shadow)',
    tab: 'var(--tab-box-shadow)',
  },
} as const
