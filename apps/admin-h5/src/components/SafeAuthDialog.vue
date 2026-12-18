<script setup lang="ts">
import { ref, watch } from 'vue'
import { showSuccessToast } from 'vant'
import { extractProblemMessage } from '@ciallo-admin/api-client'
import { api } from '../api/client'
import { resolveSafeAuth, safeAuthState } from '../api/safeAuth'
import CommonDialog from './CommonDialog.vue'

const password = ref<string>('')
const errorText = ref<string>('')
const submitting = ref<boolean>(false)

watch(
  () => safeAuthState.visible,
  (open) => {
    if (open) {
      password.value = ''
      errorText.value = ''
    }
  },
)

async function handleConfirm(): Promise<void> {
  if (!password.value.trim()) {
    errorText.value = 'Please enter your current password.'
    return
  }
  submitting.value = true
  errorText.value = ''
  try {
    await api.auth.openSafe(
      {
        body: { password: password.value },
      },
      {
        meta: { silent: true },
      },
    )
    showSuccessToast('Verified')
    resolveSafeAuth(true)
  }
  catch (err) {
    errorText.value = extractProblemMessage(err, 'Password verification failed')
  }
  finally {
    submitting.value = false
  }
}

function handleCancel(): void {
  if (submitting.value)
    return
  resolveSafeAuth(false)
}
</script>

<template>
  <CommonDialog
    :show="safeAuthState.visible"
    title="Secondary Verification"
    :show-confirm-button="false"
    :close-on-click-overlay="false"
  >
    <div class="p-4">
      <p class="text-xs text-slate-500 leading-relaxed mt-0 mb-3">
        {{ safeAuthState.reason }}
      </p>
      <van-field
        v-model="password"
        type="password"
        placeholder="Enter login password"
        autocomplete="current-password"
        clearable
        class="rounded-lg border border-slate-200"
        @keyup.enter="handleConfirm"
      />
      <p v-if="errorText" class="text-xs text-red-600 mt-2 mb-0">
        {{ errorText }}
      </p>
      <div class="flex gap-2 mt-4">
        <van-button
          block
          plain
          type="default"
          size="small"
          :disabled="submitting"
          @click="handleCancel"
        >
          Cancel
        </van-button>
        <van-button
          block
          type="primary"
          size="small"
          :loading="submitting"
          @click="handleConfirm"
        >
          Verify & Continue
        </van-button>
      </div>
    </div>
  </CommonDialog>
</template>
