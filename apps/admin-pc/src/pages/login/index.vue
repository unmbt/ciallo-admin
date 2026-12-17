<script setup lang="ts">
import { computed, h, reactive, ref } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { useI18n } from 'vue-i18n'
import {

  NAlert,
  NButton,
  NCard,
  NCheckbox,
  NDropdown,
  NForm,
  NFormItem,
  NInput,
  NSpace,
  NTag,
} from 'naive-ui'
import type { DropdownOption, FormInst, FormRules } from 'naive-ui'
import { extractProblemMessage } from '@ciallo-admin/api-client'
import { createStorage, useSubmit } from '@web/common'
import { showSuccessMessage } from '@/api/ui-bridge'
import { SUPPORTED_LOCALES } from '@/locales'
import type { AppLocale } from '@/locales'
import { useAuthStore } from '@/stores/auth'
import { useThemeStore } from '@/stores/theme'

interface LoginRememberSchema extends Record<string, unknown> {
  rememberUsername: string
}

const loginStorage = createStorage<LoginRememberSchema>('local', 'ciallo_pc_login_')
const route = useRoute()
const router = useRouter()
const { t } = useI18n()
const authStore = useAuthStore()
const themeStore = useThemeStore()

const formRef = ref<FormInst | null>(null)
const remembered = loginStorage.get('rememberUsername')
const rememberMe = ref<boolean>(Boolean(remembered))
const errorBanner = ref<string>('')

const formModel = reactive({
  userName: remembered ?? '',
  password: '',
})

const rules = computed<FormRules>(() => ({
  userName: [
    {
      required: true,
      message: t('auth.usernamePlaceholder'),
      trigger: ['blur', 'input'],
    },
  ],
  password: [
    {
      required: true,
      message: t('auth.passwordPlaceholder'),
      trigger: ['blur', 'input'],
    },
  ],
}))

const localeOptions = computed<DropdownOption[]>(() =>
  SUPPORTED_LOCALES.map(item => ({
    key: item.value,
    label: item.label,
    icon:
      themeStore.locale === item.value
        ? () => h('div', { class: 'i-tabler-check text-primary text-sm' })
        : undefined,
  })),
)

const currentLocaleShort = computed(() =>
  themeStore.locale === 'en-US'
    ? 'EN'
    : '中文',
)

function handleLocaleSelect(key: string | number): void {
  themeStore.setLocale(String(key) as AppLocale)
}

function fillDevCredentials(): void {
  formModel.userName = 'admin'
  formModel.password = 'admin123'
  errorBanner.value = ''
}

const { busy, submit } = useSubmit(
  async () => {
    errorBanner.value = ''
    await authStore.login({
      userName: formModel.userName.trim(),
      password: formModel.password,
    })
    if (rememberMe.value) {
      loginStorage.set('rememberUsername', formModel.userName.trim())
    }
    else {
      loginStorage.remove('rememberUsername')
    }
    showSuccessMessage(`${t('auth.loginSuccess')} · ${authStore.displayName}`)
    const redirect
      = typeof route.query.redirect === 'string' && route.query.redirect.startsWith('/')
        ? route.query.redirect
        : '/home'
    await router.replace(redirect)
  },
  {
    validate: async () => {
      if (!formRef.value)
        return
      await formRef.value.validate()
    },
    onError: (err) => {
      errorBanner.value = extractProblemMessage(err, t('common.operationFailed'))
    },
  },
)
</script>

<template>
  <div
    class="relative min-h-screen w-full flex-center overflow-hidden p-4"
    :style="{
      background: themeStore.darkMode
        ? 'radial-gradient(circle at top right, #1e293b 0%, #0f172a 55%, #09090b 100%)'
        : 'radial-gradient(circle at top right, #dbeafe 0%, #eff6ff 42%, #f4f6f9 100%)',
    }"
  >
    <!-- Top-right Language & Theme Controls -->
    <div class="fixed right-4 top-4 z-10 flex items-center gap-2">
      <NDropdown
        trigger="click"
        :options="localeOptions"
        @select="handleLocaleSelect"
      >
        <NButton secondary size="small" class="px-2.5">
          <template #icon>
            <div class="i-tabler-language text-base" />
          </template>
          <span>{{ currentLocaleShort }}</span>
        </NButton>
      </NDropdown>

      <NButton
        secondary
        circle
        size="small"
        @click="themeStore.setThemeScheme(themeStore.darkMode ? 'light' : 'dark')"
      >
        <template #icon>
          <div
            :class="themeStore.darkMode ? 'i-tabler-sun' : 'i-tabler-moon'"
            class="text-base"
          />
        </template>
      </NButton>
    </div>

    <NCard
      :bordered="false"
      class="max-w-440px w-full rounded-xl shadow-xl"
      content-style="padding: 32px;"
    >
      <div class="mb-6 flex flex-col items-center text-center">
        <div
          class="mb-3 h-12 w-12 flex-center rounded-xl bg-primary text-lg text-white font-bold shadow-md"
        >
          CA
        </div>
        <h1 class="m-0 text-xl text-text-1 font-bold">
          {{ t('auth.title') }}
        </h1>
        <p class="mb-0 mt-1 text-sm text-text-3">
          {{ t('auth.subtitle') }}
        </p>
        <NSpace :size="6" justify="center" class="mt-3">
          <NTag size="small" :bordered="false" type="info">
            {{ t('auth.featureTag1') }}
          </NTag>
          <NTag size="small" :bordered="false" type="success">
            {{ t('auth.featureTag2') }}
          </NTag>
        </NSpace>
      </div>

      <NAlert
        v-if="errorBanner"
        type="error"
        :bordered="false"
        class="mb-4"
      >
        {{ errorBanner }}
      </NAlert>

      <NForm
        ref="formRef"
        :model="formModel"
        :rules="rules"
        label-placement="top"
        @submit.prevent="submit()"
      >
        <NFormItem :label="t('auth.username')" path="userName">
          <NInput
            v-model:value="formModel.userName"
            :placeholder="t('auth.usernamePlaceholder')"
            size="large"
            :disabled="busy"
            autocomplete="username"
          >
            <template #prefix>
              <div class="i-tabler-user mr-1 text-text-3" />
            </template>
          </NInput>
        </NFormItem>

        <NFormItem :label="t('auth.password')" path="password">
          <NInput
            v-model:value="formModel.password"
            type="password"
            show-password-on="click"
            :placeholder="t('auth.passwordPlaceholder')"
            size="large"
            :disabled="busy"
            autocomplete="current-password"
            @keyup.enter="submit()"
          >
            <template #prefix>
              <div class="i-tabler-lock mr-1 text-text-3" />
            </template>
          </NInput>
        </NFormItem>

        <div class="mb-4 flex-between">
          <NCheckbox v-model:checked="rememberMe">
            {{ t('auth.rememberMe') }}
          </NCheckbox>
          <NButton text type="primary" size="small" @click="fillDevCredentials">
            {{ t('auth.devQuickFill') }}
          </NButton>
        </div>

        <NButton
          type="primary"
          size="large"
          block
          attr-type="submit"
          :loading="busy"
        >
          {{ busy ? t('auth.loggingIn') : t('auth.loginBtn') }}
        </NButton>
      </NForm>

      <div
        class="mt-5 flex-between border-t border-divider pt-4 text-xs text-text-3"
      >
        <span>
          {{ t('auth.devHintTitle') }}: <code>admin / admin123</code>
        </span>
        <a
          href="/docs"
          target="_blank"
          rel="noopener noreferrer"
          class="text-primary no-underline hover:underline"
        >
          OpenAPI Docs
        </a>
      </div>
    </NCard>
  </div>
</template>

<route lang="yaml">
meta:
  layout: blank
  public: true
  hideTab: true
</route>
