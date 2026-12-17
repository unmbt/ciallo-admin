import type { ThemeSetting } from './vars'

export interface ThemeColorPreset {
  name: string
  color: string
}

export const THEME_COLOR_PRESETS: readonly ThemeColorPreset[] = [
  { name: 'cobalt', color: '#3D8EF0' },
  { name: 'indigo', color: '#4F46E5' },
  { name: 'emerald', color: '#10B981' },
  { name: 'teal', color: '#0D9488' },
  { name: 'amber', color: '#F59E0B' },
  { name: 'rose', color: '#E11D48' },
  { name: 'violet', color: '#7C3AED' },
  { name: 'slate', color: '#334155' },
]

/** Default theme settings (ported from demo-starter with true dark-mode RGB tokens) */
export const themeSettings: ThemeSetting = {
  themeScheme: 'light',
  grayscale: false,
  colorWeakness: false,
  recommendColor: false,
  themeColor: '#3D8EF0',
  themeRadius: 6,
  otherColor: {
    info: '#3D8EF0',
    success: '#48B86E',
    warning: '#FD9C16',
    error: '#F25755',
  },
  isInfoFollowPrimary: true,
  page: {
    animate: true,
    animateMode: 'fade-slide',
  },
  watermark: {
    visible: false,
    text: 'Ciallo Admin',
    enableUserName: false,
    enableTime: false,
    timeFormat: 'YYYY-MM-DD HH:mm',
  },
  tokens: {
    light: {
      colors: {
        'container': 'rgb(255, 255, 255)',
        'layout': 'rgb(244, 246, 249)',
        'inverted': 'rgb(255, 255, 255)',
        'base-text': 'rgb(23, 24, 25)',
        'text-1': 'rgb(23, 24, 25)',
        'text-2': 'rgb(68, 68, 68)',
        'text-3': 'rgb(136, 136, 136)',
        'text-4': 'rgb(204, 204, 204)',
        'text-desc': 'rgb(102, 102, 102)',
        'line': 'rgb(229, 229, 229)',
        'divider': 'rgb(240, 240, 240)',
        'sub-divider': 'rgb(245, 245, 245)',
        'fill': 'rgb(249, 250, 251)',
        'fill-hover': 'rgb(245, 248, 255)',
      },
      boxShadow: {
        header: '0 1px 4px 0 rgba(0, 21, 41, 0.06)',
        sider: '2px 0 8px 0 rgba(29, 35, 41, 0.05)',
        tab: '0 1px 2px rgba(0, 21, 41, 0.05)',
      },
    },
    dark: {
      colors: {
        'container': 'rgb(24, 24, 28)',
        'layout': 'rgb(16, 16, 20)',
        'inverted': 'rgb(24, 24, 28)',
        'base-text': 'rgb(243, 244, 246)',
        'text-1': 'rgb(243, 244, 246)',
        'text-2': 'rgb(209, 213, 219)',
        'text-3': 'rgb(156, 163, 175)',
        'text-4': 'rgb(107, 114, 128)',
        'text-desc': 'rgb(156, 163, 175)',
        'line': 'rgb(45, 45, 52)',
        'divider': 'rgb(38, 38, 45)',
        'sub-divider': 'rgb(32, 32, 38)',
        'fill': 'rgb(31, 31, 37)',
        'fill-hover': 'rgb(39, 44, 56)',
      },
      boxShadow: {
        header: '0 1px 4px 0 rgba(0, 0, 0, 0.35)',
        sider: '2px 0 8px 0 rgba(0, 0, 0, 0.35)',
        tab: '0 1px 2px rgba(0, 0, 0, 0.3)',
      },
    },
  },
}
