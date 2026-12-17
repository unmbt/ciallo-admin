import { defineConfig, presetUno } from 'unocss'

export default defineConfig({
  presets: [
    presetUno(),
  ],
  theme: {
    colors: {
      brand: '#2563eb',
      surface: '#f5f7fb',
    },
  },
})
