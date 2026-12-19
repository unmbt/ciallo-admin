import process from 'node:process'
import { defineConfig } from 'vite'
import vue from '@vitejs/plugin-vue'
import UnoCSS from 'unocss/vite'

const BACKEND_TARGET = process.env.VITE_API_PROXY_TARGET || 'http://127.0.0.1:8080'

export default defineConfig({
  plugins: [
    vue(),
    UnoCSS(),
  ],
  server: {
    host: process.env.VITE_DEV_HOST || 'localhost',
    port: 5174,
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
    },
  },
})
