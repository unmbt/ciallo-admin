import { createApp } from 'vue'
import type { Directive } from 'vue'
import { createPinia } from 'pinia'
import piniaPluginPersistedstate from 'pinia-plugin-persistedstate'
import 'virtual:uno.css'
import './styles'
import App from './App.vue'
import { i18n } from './locales'
import { router, setupRouterGuards } from './router'
import { useAuthStore } from './stores/auth'

const app = createApp(App)
const pinia = createPinia()
pinia.use(piniaPluginPersistedstate)

app.use(pinia)
app.use(i18n)
setupRouterGuards()
app.use(router)

/**
 * Permission directive: `v-perm="'system:user:create'"` or `v-perm="['a', 'b']"`.
 */
const permDirective: Directive<HTMLElement, string | readonly string[]> = {
  mounted(el, binding) {
    const authStore = useAuthStore(pinia)
    const val = binding.value
    const allowed = Array.isArray(val)
      ? authStore.hasAnyPerm(val)
      : typeof val === 'string'
        ? authStore.hasPerm(val)
        : true
    if (!allowed) {
      el.remove()
    }
  },
}

app.directive('perm', permDirective)
app.mount('#app')
