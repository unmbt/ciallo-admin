<script setup lang="ts">
import { ref } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { showSuccessToast } from 'vant'
import { extractProblemMessage } from '@ciallo-admin/api-client'
import { sanitizeRedirect } from '@web/common'
import { useAuthStore } from '../store/auth'

const route = useRoute()
const router = useRouter()
const authStore = useAuthStore()
const devDemoCreds = import.meta.env.DEV
  ? { userName: 'admin', password: 'admin123' }
  : null

const userName = ref<string>(devDemoCreds?.userName ?? '')
const password = ref<string>(devDemoCreds?.password ?? '')
const submitting = ref<boolean>(false)
const errorMsg = ref<string>('')

function fillDemoAccount(): void {
  if (!devDemoCreds)
    return
  userName.value = devDemoCreds.userName
  password.value = devDemoCreds.password
  errorMsg.value = ''
}

async function handleSubmit(): Promise<void> {
  if (!userName.value.trim() || !password.value) {
    errorMsg.value = 'Username and password are required.'
    return
  }
  submitting.value = true
  errorMsg.value = ''
  try {
    await authStore.login(userName.value, password.value)
    showSuccessToast('Signed in')
    const redirect = sanitizeRedirect(route.query.redirect, '/home')
    await router.replace(redirect)
  }
  catch (err) {
    errorMsg.value = extractProblemMessage(err, 'Login failed')
  }
  finally {
    submitting.value = false
  }
}
</script>

<template>
  <div class="min-h-screen flex flex-col justify-between bg-gradient-to-b from-[#eff6ff] via-[#f5f7fb] to-[#f5f7fb] px-5 pt-14 pb-8">
    <div>
      <div class="mb-8">
        <div class="inline-flex items-center gap-2 rounded-full bg-blue-100/80 px-3 py-1 text-xs font-medium text-blue-700 mb-3">
          <van-icon name="shield-o" />
          <span>Ciallo Full-Stack Admin</span>
        </div>
        <h1 class="text-2xl font-bold text-slate-900 m-0">
          Ciallo Admin H5
        </h1>
        <p class="text-sm text-slate-500 mt-2 mb-0">
          Mobile workbench for RBAC, directories, files, and operations monitoring.
        </p>
      </div>

      <div class="h5-card p-2">
        <van-form @submit="handleSubmit">
          <van-cell-group inset>
            <van-field
              v-model="userName"
              name="userName"
              label="Username"
              placeholder="Enter username"
              left-icon="manager-o"
              autocomplete="username"
              clearable
              :rules="[{ required: true, message: 'Please enter username' }]"
            />
            <van-field
              v-model="password"
              type="password"
              name="password"
              label="Password"
              placeholder="Enter password"
              left-icon="lock"
              autocomplete="current-password"
              clearable
              :rules="[{ required: true, message: 'Please enter password' }]"
            />
          </van-cell-group>

          <p v-if="errorMsg" class="text-xs text-red-600 px-4 mt-2 mb-0">
            {{ errorMsg }}
          </p>

          <div class="px-4 pt-5 pb-3">
            <van-button
              round
              block
              type="primary"
              native-type="submit"
              :loading="submitting"
            >
              Sign In
            </van-button>
          </div>
        </van-form>
      </div>

      <div
        v-if="devDemoCreds"
        class="mt-4 rounded-xl bg-white/80 border border-slate-200/70 px-4 py-3 flex items-center justify-between"
      >
        <div class="text-xs text-slate-500">
          Dev account:
          <span class="h5-mono font-semibold text-slate-700">{{ devDemoCreds.userName }} / {{ devDemoCreds.password }}</span>
        </div>
        <van-button size="mini" plain type="primary" @click="fillDemoAccount">
          Fill
        </van-button>
      </div>
    </div>

    <div class="text-center text-xs text-slate-400">
      Powered by MoonBit · Ciallo · Vant 4
    </div>
  </div>
</template>
