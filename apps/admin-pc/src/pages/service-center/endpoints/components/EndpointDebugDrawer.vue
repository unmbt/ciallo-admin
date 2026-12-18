<script setup lang="ts">
import { api, rawApi } from '@/api/client'
import { showErrorMessage, showSuccessMessage, showWarningMessage } from '@/api/ui-bridge'
import type { ProxyDebugContextResp } from '@ciallo-admin/api-client'

export interface EndpointDebugDrawerParams {
  /** Endpoint id */
  id: string
}

const props = defineProps<{ params?: EndpointDebugDrawerParams }>()
const emit = defineEmits<{ close: [] }>()

const { t } = useI18n()

interface KeyValueDraft {
  uid: number
  key: string
  value: string
}

interface DebugResponseSnapshot {
  ok: boolean
  status: number
  elapsedMs: number
  requestUrl: string
  responseMode: string | null
  proxyCache: string | null
  upstreamStatus: number | null
  traceId: string | null
  contentType: string
  bodyFormatted: string
  headers: Array<{ name: string, value: string }>
}

const debugContextLoading = ref(true)
const debugInvoking = ref(false)
const debugContext = ref<ProxyDebugContextResp | null>(null)
const debugInvokeMode = ref<'by-key' | 'by-path'>('by-key')
const debugPathInput = ref('')
const debugResponseMode = ref<'STANDARD' | 'RAW'>('STANDARD')
const debugQueryRows = ref<KeyValueDraft[]>([])
const debugHeaderRows = ref<KeyValueDraft[]>([])
const debugBodyText = ref('')
const debugResponse = ref<DebugResponseSnapshot | null>(null)
const debugActiveResultTab = ref<string>('body')
let kvSeq = 0

function addKvRow(list: KeyValueDraft[], key = '', value = ''): void {
  list.push({ uid: ++kvSeq, key, value })
}

function removeKvRow(target: 'query' | 'header', uid: number): void {
  if (target === 'query') {
    debugQueryRows.value = debugQueryRows.value.filter(r => r.uid !== uid)
  }
  else {
    debugHeaderRows.value = debugHeaderRows.value.filter(r => r.uid !== uid)
  }
}

const debugComputedPath = computed(() => {
  const ctx = debugContext.value
  if (!ctx)
    return ''
  const svc = encodeURIComponent(ctx.serviceCode)
  if (debugInvokeMode.value === 'by-key') {
    return `/api/v1/service-center/debug/${svc}/by-key/${encodeURIComponent(ctx.interfaceCode)}`
  }
  const cleanSuffix = debugPathInput.value.replace(/^\/+/, '')
  return `/api/v1/service-center/debug/${svc}/by-path/${cleanSuffix}`
})

const debugMethodSupportsBody = computed(() => {
  const m = (debugContext.value?.httpMethod || 'GET').toUpperCase()
  return m !== 'GET' && m !== 'HEAD'
})

onMounted(() => {
  if (props.params?.id)
    void loadDebugContext(props.params.id)
  else
    emit('close')
})

async function loadDebugContext(id: string): Promise<void> {
  debugContextLoading.value = true
  debugContext.value = null
  debugResponse.value = null
  debugQueryRows.value = []
  debugHeaderRows.value = []
  debugBodyText.value = ''
  debugInvokeMode.value = 'by-key'
  debugActiveResultTab.value = 'body'

  try {
    const ctx = await api.serviceCenter.endpointDebugContext({
      params: { id },
    })
    debugContext.value = ctx
    debugPathInput.value = ctx.routePath || '/'
    debugResponseMode.value
      = ctx.responseMode.toUpperCase() === 'RAW'
        ? 'RAW'
        : 'STANDARD'
    if (
      ctx.httpMethod.toUpperCase() !== 'GET'
      && ctx.httpMethod.toUpperCase() !== 'HEAD'
      && ctx.requestBodyType.toUpperCase() === 'JSON'
    ) {
      debugBodyText.value = '{}'
    }
  }
  catch {
    emit('close')
  }
  finally {
    debugContextLoading.value = false
  }
}

function formatDebugBodyJson(): void {
  const raw = debugBodyText.value.trim()
  if (!raw)
    return
  try {
    const parsed: unknown = JSON.parse(raw)
    debugBodyText.value = JSON.stringify(parsed, null, 2)
  }
  catch {
    showWarningMessage(t('scPage.endpoints.invalidJsonWarn'))
  }
}

async function handleSendDebugRequest(): Promise<void> {
  const ctx = debugContext.value
  if (!ctx || debugInvoking.value)
    return

  const queryObj: Record<string, string> = {}
  for (const row of debugQueryRows.value) {
    const k = row.key.trim()
    if (k)
      queryObj[k] = row.value
  }

  const headerObj: Record<string, string> = {}
  for (const row of debugHeaderRows.value) {
    const k = row.key.trim()
    if (k)
      headerObj[k] = row.value
  }

  let bodyPayload: BodyInit | Record<string, unknown> | undefined
  if (debugMethodSupportsBody.value && debugBodyText.value.trim().length > 0) {
    const trimmed = debugBodyText.value.trim()
    if (ctx.requestBodyType.toUpperCase() === 'JSON') {
      try {
        const parsed: unknown = JSON.parse(trimmed)
        if (
          typeof parsed === 'object'
          && parsed !== null
          && !Array.isArray(parsed)
        ) {
          bodyPayload = parsed as Record<string, unknown>
        }
        else {
          bodyPayload = trimmed
          if (!headerObj['Content-Type'] && !headerObj['content-type']) {
            headerObj['Content-Type'] = 'application/json'
          }
        }
      }
      catch {
        showWarningMessage(t('scPage.endpoints.bodyJsonErr'))
        return
      }
    }
    else {
      bodyPayload = debugBodyText.value
    }
  }

  debugInvoking.value = true
  const startedAt = performance.now()
  const targetPath = debugComputedPath.value

  try {
    const res = await rawApi.invokeProxyRaw(targetPath, {
      method: ctx.httpMethod,
      responseMode: debugResponseMode.value,
      query: Object.keys(queryObj).length > 0
        ? queryObj
        : undefined,
      headers: Object.keys(headerObj).length > 0
        ? headerObj
        : undefined,
      body: bodyPayload,
    })
    const elapsedMs = Math.round(performance.now() - startedAt)
    const rawText = await res.response.text()
    let formatted = rawText
    if (rawText.trim().length > 0) {
      try {
        const parsed: unknown = JSON.parse(rawText)
        formatted = JSON.stringify(parsed, null, 2)
      }
      catch {
        formatted = rawText
      }
    }

    const headerList: Array<{ name: string, value: string }> = []
    res.headers.forEach((value, name) => {
      headerList.push({ name, value })
    })

    debugResponse.value = {
      ok: res.ok,
      status: res.status,
      elapsedMs,
      requestUrl: targetPath,
      responseMode: res.headers.get('x-proxy-response-mode'),
      proxyCache: res.proxyCache,
      upstreamStatus: res.upstreamStatus,
      traceId: res.traceId,
      contentType: res.contentType,
      bodyFormatted: formatted,
      headers: headerList,
    }
    debugActiveResultTab.value = 'body'
  }
  catch (err) {
    showErrorMessage(
      err instanceof Error
        ? err.message
        : t('scPage.endpoints.debugFailedFallback'),
    )
  }
  finally {
    debugInvoking.value = false
  }
}

async function copyDebugBody(): Promise<void> {
  const text = debugResponse.value?.bodyFormatted
  if (!text)
    return
  try {
    await navigator.clipboard.writeText(text)
    showSuccessMessage(t('common.copied'))
  }
  catch {
    showWarningMessage(t('scPage.endpoints.clipboardUnavailable'))
  }
}
</script>

<template>
  <div>
    <NSpin :show="debugContextLoading">
      <div v-if="debugContext" class="flex flex-col gap-4">
        <NAlert
          v-if="debugContext.warnings.length > 0"
          type="warning"
          :title="t('scPage.endpoints.debugWarningsTitle')"
        >
          <ul class="m-0 pl-4 space-y-1 text-xs">
            <li v-for="(warn, idx) in debugContext.warnings" :key="idx">
              {{ warn }}
            </li>
          </ul>
        </NAlert>

        <NDescriptions bordered :column="2" size="small" label-placement="left">
          <NDescriptionsItem :label="t('scPage.endpoints.service')">
            {{ debugContext.serviceName }}
            <span class="font-mono text-xs text-text-3">
              ({{ debugContext.serviceCode }})
            </span>
          </NDescriptionsItem>
          <NDescriptionsItem :label="t('scPage.endpoints.methodAndBody')">
            <span class="font-mono font-medium text-info">
              {{ debugContext.httpMethod }}
            </span>
            <span class="ml-2 text-xs text-text-3">
              {{ debugContext.requestBodyType }}
            </span>
          </NDescriptionsItem>
          <NDescriptionsItem :label="t('serviceCenter.baseUrl')" :span="2">
            <span class="font-mono text-xs">{{ debugContext.baseUrl }}</span>
          </NDescriptionsItem>
          <NDescriptionsItem :label="t('scPage.endpoints.upstreamPath')" :span="2">
            <span class="font-mono text-xs">{{ debugContext.upstreamPath }}</span>
          </NDescriptionsItem>
        </NDescriptions>

        <NCard size="small" :title="t('scPage.endpoints.requestConfigTitle')">
          <div class="flex flex-col gap-3">
            <div class="flex flex-wrap items-center justify-between gap-2">
              <div class="flex items-center gap-2">
                <span class="text-xs font-medium text-text-3">
                  {{ t('scPage.endpoints.invokeVia') }}
                </span>
                <NRadioGroup v-model:value="debugInvokeMode" size="small">
                  <NRadioButton value="by-key">
                    {{ t('scPage.endpoints.byKey') }}
                  </NRadioButton>
                  <NRadioButton value="by-path">
                    {{ t('scPage.endpoints.byPath') }}
                  </NRadioButton>
                </NRadioGroup>
              </div>
              <div class="flex items-center gap-2">
                <span class="text-xs font-medium text-text-3">
                  X-Proxy-Response-Mode:
                </span>
                <NRadioGroup v-model:value="debugResponseMode" size="small">
                  <NRadioButton value="STANDARD">
                    STANDARD
                  </NRadioButton>
                  <NRadioButton value="RAW">
                    RAW
                  </NRadioButton>
                </NRadioGroup>
              </div>
            </div>

            <div
              v-if="debugInvokeMode === 'by-path'"
              class="flex items-center gap-2"
            >
              <span class="text-xs text-text-3 shrink-0">
                {{ t("serviceCenter.routePath") }}:
              </span>
              <NInput
                v-model:value="debugPathInput"
                size="small"
                class="font-mono"
                placeholder="/orders/123"
              />
            </div>

            <div
              class="px-3 py-2 rounded bg-fill border border-line font-mono text-xs break-all flex items-center justify-between gap-2"
            >
              <span>
                <strong>{{ debugContext.httpMethod }}</strong>
                {{ debugComputedPath }}
              </span>
              <NButton
                size="small"
                type="primary"
                :loading="debugInvoking"
                @click="handleSendDebugRequest"
              >
                <template #icon>
                  <DynamicIcon name="i-tabler-send" :size="14" />
                </template>
                {{ t("serviceCenter.invokeProxy") }}
              </NButton>
            </div>

            <NDivider class="!my-1" />

            <!-- Query Parameters -->
            <div>
              <div class="flex items-center justify-between mb-1.5">
                <span class="text-xs font-semibold">{{ t('scPage.endpoints.queryParams') }}</span>
                <NButton
                  size="small"
                  dashed
                  @click="addKvRow(debugQueryRows)"
                >
                  {{ t('scPage.endpoints.addParam') }}
                </NButton>
              </div>
              <div
                v-for="row in debugQueryRows"
                :key="row.uid"
                class="flex items-center gap-2 mb-1.5"
              >
                <NInput
                  v-model:value="row.key"
                  size="small"
                  class="w-200px font-mono"
                  placeholder="key"
                />
                <NInput
                  v-model:value="row.value"
                  size="small"
                  class="flex-1 font-mono"
                  placeholder="value"
                />
                <NButton
                  size="small"
                  quaternary
                  type="error"
                  @click="removeKvRow('query', row.uid)"
                >
                  {{ t('scPage.endpoints.removeBtn') }}
                </NButton>
              </div>
            </div>

            <!-- Custom Headers -->
            <div>
              <div class="flex items-center justify-between mb-1.5">
                <span class="text-xs font-semibold">
                  {{ t('scPage.endpoints.requestHeaders') }}
                  <span class="font-normal text-text-3">
                    ({{ t('scPage.endpoints.allowedPrefix') }}:
                    {{ debugContext.allowedHeadersJson || "[]" }})
                  </span>
                </span>
                <NButton
                  size="small"
                  dashed
                  @click="addKvRow(debugHeaderRows)"
                >
                  {{ t('scPage.endpoints.addHeader') }}
                </NButton>
              </div>
              <div
                v-for="row in debugHeaderRows"
                :key="row.uid"
                class="flex items-center gap-2 mb-1.5"
              >
                <NInput
                  v-model:value="row.key"
                  size="small"
                  class="w-200px font-mono"
                  placeholder="Header-Name"
                />
                <NInput
                  v-model:value="row.value"
                  size="small"
                  class="flex-1 font-mono"
                  placeholder="Header value"
                />
                <NButton
                  size="small"
                  quaternary
                  type="error"
                  @click="removeKvRow('header', row.uid)"
                >
                  {{ t('scPage.endpoints.removeBtn') }}
                </NButton>
              </div>
            </div>

            <!-- Request Body -->
            <div v-if="debugMethodSupportsBody">
              <div class="flex items-center justify-between mb-1">
                <span class="text-xs font-semibold">{{ t('scPage.endpoints.requestBody') }}</span>
                <NButton
                  text
                  size="small"
                  type="primary"
                  @click="formatDebugBodyJson"
                >
                  {{ t('scPage.endpoints.formatJson') }}
                </NButton>
              </div>
              <NInput
                v-model:value="debugBodyText"
                type="textarea"
                :rows="4"
                class="font-mono text-xs"
                placeholder="{&quot;id&quot;: 1}"
              />
            </div>
          </div>
        </NCard>

        <!-- Response Inspector -->
        <NCard size="small" :title="t('scPage.endpoints.responseInspectorTitle')">
          <div
            v-if="!debugResponse"
            class="text-xs text-text-3 py-4 text-center"
          >
            {{ t('scPage.endpoints.debugEmptyHint') }}
          </div>
          <div v-else class="flex flex-col gap-3">
            <div class="flex flex-wrap items-center gap-x-3 gap-y-1 text-xs font-medium">
              <span :class="debugResponse.ok ? 'text-success' : 'text-error'">
                HTTP {{ debugResponse.status }}
              </span>
              <span class="text-info">
                X-Proxy-Response-Mode: {{ debugResponse.responseMode || "-" }}
              </span>
              <span :class="debugResponse.proxyCache === 'HIT' ? 'text-success' : 'text-text-3'">
                {{ t("serviceCenter.proxyCache") }} (X-Proxy-Cache):
                {{ debugResponse.proxyCache || "-" }}
              </span>
              <span class="text-warning">
                {{ t("serviceCenter.upstreamStatus") }}:
                {{ debugResponse.upstreamStatus ?? "-" }}
              </span>
              <span class="font-mono text-text-3">
                X-Trace-Id: {{ debugResponse.traceId || "-" }}
              </span>
              <span class="text-text-3">
                {{ debugResponse.elapsedMs }} ms
              </span>
            </div>

            <NTabs
              v-model:value="debugActiveResultTab"
              type="line"
              size="small"
            >
              <NTabPane name="body" :tab="t('scPage.endpoints.tabPayload')">
                <div class="flex justify-between items-center mb-1.5">
                  <span class="text-xs text-text-3 font-mono">
                    {{ debugResponse.contentType || "text/plain" }}
                  </span>
                  <NButton size="small" @click="copyDebugBody">
                    {{ t("common.copy") }}
                  </NButton>
                </div>
                <pre
                  class="m-0 p-3 rounded bg-neutral-900 text-neutral-100 text-xs font-mono overflow-auto max-h-340px whitespace-pre-wrap break-all"
                >{{ debugResponse.bodyFormatted || t('scPage.endpoints.emptyBody') }}</pre>
              </NTabPane>

              <NTabPane
                name="headers"
                :tab="t('scPage.endpoints.tabHeaders', { count: debugResponse.headers.length })"
              >
                <div class="max-h-300px overflow-auto">
                  <table class="w-full border-collapse text-left">
                    <thead>
                      <tr class="border-b border-line text-xs text-text-3">
                        <th class="w-220px py-2 pr-3 font-medium">
                          {{ t('scPage.endpoints.headerNameCol') }}
                        </th>
                        <th class="py-2 font-medium">
                          {{ t('scPage.endpoints.headerValCol') }}
                        </th>
                      </tr>
                    </thead>
                    <tbody>
                      <tr
                        v-for="header in debugResponse.headers"
                        :key="header.name"
                        class="border-b border-line"
                      >
                        <td class="py-2 pr-3 align-top font-mono text-xs font-medium">
                          {{ header.name }}
                        </td>
                        <td class="py-2 align-top font-mono text-xs break-all">
                          {{ header.value }}
                        </td>
                      </tr>
                    </tbody>
                  </table>
                </div>
              </NTabPane>

              <NTabPane name="context" :tab="t('scPage.endpoints.tabContext')">
                <div class="grid grid-cols-1 gap-2 text-xs font-mono">
                  <div>
                    <div class="font-sans font-semibold mb-1">
                      {{ t('scPage.endpoints.presetParamsTitle') }}
                    </div>
                    <pre class="m-0 p-2 rounded bg-fill border border-line overflow-auto">{{ debugContext.presetParamsJson }}</pre>
                  </div>
                  <div>
                    <div class="font-sans font-semibold mb-1">
                      {{ t('scPage.endpoints.presetHeadersTitle') }}
                    </div>
                    <pre class="m-0 p-2 rounded bg-fill border border-line overflow-auto">{{ debugContext.presetHeadersJson }}</pre>
                  </div>
                  <div>
                    <div class="font-sans font-semibold mb-1">
                      {{ t('scPage.endpoints.contextBindingsTitle') }}
                    </div>
                    <pre class="m-0 p-2 rounded bg-fill border border-line overflow-auto">{{ debugContext.contextBindingsJson }}</pre>
                  </div>
                </div>
              </NTabPane>
            </NTabs>
          </div>
        </NCard>
      </div>
    </NSpin>
  </div>
</template>
