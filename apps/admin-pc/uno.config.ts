import {
  defineConfig,
  presetIcons,
  presetTypography,
  presetWind3,
  transformerDirectives,
  transformerVariantGroup,
} from 'unocss'
import { themeVars } from './src/theme/vars'

export default defineConfig({
  shortcuts: {
    'flex-center': 'flex justify-center items-center',
    'flex-between': 'flex justify-between items-center',
    'flex-col-center': 'flex flex-col justify-center items-center',
    'flex-x': 'flex',
    'flex-auto-0': 'flex-grow-0 flex-shrink-0 flex-basis-auto',
    'flex-y': 'flex flex-col',
    'flex-x-center': 'flex justify-center',
    'flex-y-center': 'flex flex-col items-center',
    'wh-full': 'w-full h-full',
    'absolute-lt': 'absolute left-0 top-0',
    'absolute-rt': 'absolute right-0 top-0',
    'absolute-full': 'absolute right-0 top-0 left-0 bottom-0',
    'fixed-lt': 'fixed left-0 top-0',
    'fixed-rt': 'fixed right-0 top-0',
    'fixed-full': 'fixed right-0 top-0 left-0 bottom-0',
    'fixed-center': 'fixed left-0 top-0 wh-full flex-center',
    'nprogress-primary': 'important-bg-primary',
    'page-container': 'flex flex-col gap-4 min-h-0',
    'text-1': 'text-text-1',
    'text-2': 'text-text-2',
    'text-3': 'text-text-3',
    'text-4': 'text-text-4',
    'text-desc': 'text-text-desc',
    'modal-footer':
      'sticky bottom-0 z-1 flex items-center justify-end mt-6 pt-4 gap-2.5 border-t [border-top-color:rgb(var(--divider-color))] [background-color:var(--n-color-modal)]',
    'modal-footer--split':
      'sticky bottom-0 z-1 flex items-center justify-between mt-6 pt-4 gap-6 border-t [border-top-color:rgb(var(--divider-color))] [background-color:var(--n-color-modal)]',
  },
  theme: {
    ...themeVars,
    fontSize: {
      'xs': [
        '0.875rem',
        { lineHeight: '1.375rem' },
      ],
      'sm': [
        '0.875rem',
        { lineHeight: '1.375rem' },
      ],
      'base': [
        '1rem',
        { lineHeight: '1.5rem' },
      ],
      'lg': [
        '1.125rem',
        { lineHeight: '1.625rem' },
      ],
      'xl': [
        '1.25rem',
        { lineHeight: '1.75rem' },
      ],
      '2xl': [
        '1.5rem',
        { lineHeight: '2rem' },
      ],
      '3xl': [
        '1.875rem',
        { lineHeight: '2.375rem' },
      ],
      '4xl': [
        '2.5rem',
        { lineHeight: '1' },
      ],
      '14': ['14px', '22px'],
      '16': ['16px', '24px'],
      '18': ['18px', '26px'],
      '20': ['20px', '28px'],
      '24': ['24px', '32px'],
      '30': ['30px', '38px'],
      '40': ['40px', '1'],
      'icon-xs': '0.875rem',
      'icon-small': '1rem',
      'icon': '1.125rem',
      'icon-large': '1.5rem',
      'icon-xl': '2rem',
    },
  },
  presets: [
    presetWind3(),
    presetIcons({
      autoInstall: false,
      scale: 1,
      extraProperties: {
        display: 'inline-block',
      },
      warn: false,
      unit: 'em',
    }),
    presetTypography(),
  ],
  transformers: [
    transformerDirectives(),
    transformerVariantGroup(),
  ],
  safelist: ['nprogress-primary'],
})
