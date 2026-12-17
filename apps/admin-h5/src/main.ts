import { createApp } from 'vue'
import { createPinia } from 'pinia'
import Vant, { showToast } from 'vant'
import 'vant/lib/index.css'
import 'virtual:uno.css'
import './styles/main.css'
import App from './App.vue'
import { router } from './router'
import { setUnauthorizedHandler } from './api/client'
import { useAuthStore } from './stores/auth'

const app = createApp(App)
const pinia = createPinia()

app.use(pinia)
app.use(router)
app.use(Vant)

setUnauthorizedHandler(async () => {
  const authStore = useAuthStore(pinia)
  authStore.clearSession()
  if (router.currentRoute.value.path !== '/login') {
    showToast('Session expired, please sign in again')
    await router.replace({
      path: '/login',
      query: { redirect: router.currentRoute.value.fullPath },
    })
  }
})

app.mount('#app')
