import { fileURLToPath, URL } from 'node:url'
import { defineConfig } from 'vitest/config'
import vue from '@vitejs/plugin-vue'
import vueJsx from '@vitejs/plugin-vue-jsx'
import autoImport from 'unplugin-auto-import/vite'
import components from 'unplugin-vue-components/vite'
import { NaiveUiResolver } from 'unplugin-vue-components/resolvers'

export default defineConfig({
  plugins: [
    vue(),
    vueJsx(),
    components({
      dts: false,
      resolvers: [
        NaiveUiResolver(),
      ],
    }),
    autoImport({
      imports: [
        'vue',
        'vue-router',
        'vue-i18n',
        {
          'naive-ui': [
            'useDialog',
            'useLoadingBar',
            'useMessage',
            'useNotification',
            ['useModal', 'useNaiveModal'],
          ],
        },
      ],
      dirs: ['src/components/*/index.ts'],
      resolvers: [
        NaiveUiResolver(),
      ],
      dts: false,
    }),
  ],
  resolve: {
    alias: {
      '~': fileURLToPath(new URL('./', import.meta.url)),
      '@': fileURLToPath(new URL('./src', import.meta.url)),
    },
  },
  test: {
    include: ['tests/**/*.test.ts', 'tests/**/*.test.mjs'],
    environment: 'jsdom',
    restoreMocks: true,
    passWithNoTests: true,
  },
})
