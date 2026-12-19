import process from 'node:process'
import { fileURLToPath, URL } from 'node:url'
import { defineConfig } from 'vite'
import vue from '@vitejs/plugin-vue'
import vueJsx from '@vitejs/plugin-vue-jsx'
import unocss from 'unocss/vite'
import icons from 'unplugin-icons/vite'
import iconsResolver from 'unplugin-icons/resolver'
import components from 'unplugin-vue-components/vite'
import vueRouter from 'vue-router/vite'
import layouts from 'vite-plugin-vue-layouts'
import autoImport from 'unplugin-auto-import/vite'
import { NaiveUiResolver } from 'unplugin-vue-components/resolvers'
import vueDevTools from 'vite-plugin-vue-devtools'

const BACKEND_TARGET = process.env.VITE_API_PROXY_TARGET || 'http://127.0.0.1:8080'

export default defineConfig(({ command }) => ({
  plugins: [
    vueRouter({
      dts: './src/types/typed-router.d.ts',
      caseSensitive: false,
    }),
    vue(),
    vueJsx(),
    layouts(),
    unocss(),
    icons({
      autoInstall: false,
    }),
    components({
      dts: './src/types/components.d.ts',
      resolvers: [
        NaiveUiResolver(),
        iconsResolver({
          prefix: 'i',
        }),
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
      dts: './src/types/auto-imports.d.ts',
      vueTemplate: true,
    }),
    ...(command === 'serve'
      ? [
          vueDevTools(),
        ]
      : []),
  ],
  resolve: {
    alias: {
      '~': fileURLToPath(new URL('./', import.meta.url)),
      '@': fileURLToPath(new URL('./src', import.meta.url)),
    },
  },
  css: {
    preprocessorOptions: {
      scss: {
        api: 'modern-compiler',
      },
    },
  },
  server: {
    host: process.env.VITE_DEV_HOST || 'localhost',
    port: 5173,
    proxy: {
      '/api': {
        target: BACKEND_TARGET,
        changeOrigin: true,
      },
      '/healthz': {
        target: BACKEND_TARGET,
        changeOrigin: true,
      },
      '/readyz': {
        target: BACKEND_TARGET,
        changeOrigin: true,
      },
      '/docs': {
        target: BACKEND_TARGET,
        changeOrigin: true,
      },
      '/openapi.json': {
        target: BACKEND_TARGET,
        changeOrigin: true,
      },
    },
  },
}))
