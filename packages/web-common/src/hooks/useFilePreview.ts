import {
  computed,

  getCurrentScope,
  onScopeDispose,
  ref,

} from 'vue'
import type { ComputedRef, Ref } from 'vue'
import type { FilePreviewKind } from '../types/upload'
import { classifyFilePreview } from '../utils/validation'
import { useLatestRequest } from './useLatestRequest'

export interface FilePreviewSource {
  filename?: string | null
  contentType?: string | null
  fetchBlob: (signal: AbortSignal) => Promise<{ blob: Blob, contentType?: string | null }>
}

export interface FilePreviewState {
  kind: FilePreviewKind
  objectUrl: string | null
  textContent: string | null
  contentType: string
  filename: string
}

export interface UseFilePreviewReturn {
  state: Readonly<Ref<FilePreviewState | null>>
  kind: ComputedRef<FilePreviewKind>
  objectUrl: ComputedRef<string | null>
  textContent: ComputedRef<string | null>
  loading: ComputedRef<boolean>
  failed: ComputedRef<boolean>
  error: Readonly<Ref<unknown>>
  load: (source: FilePreviewSource) => Promise<void>
  clear: () => void
}

const DEFAULT_MAX_TEXT_PREVIEW_BYTES = 512 * 1024

/**
 * Manages file preview classification (`image` | `pdf` | `text` | `download`),
 * race-safe blob loading with AbortController, and automatic `URL.revokeObjectURL` cleanup.
 */
export function useFilePreview(
  options: { maxTextPreviewBytes?: number } = {},
): UseFilePreviewReturn {
  const maxTextBytes = options.maxTextPreviewBytes ?? DEFAULT_MAX_TEXT_PREVIEW_BYTES
  const state = ref<FilePreviewState | null>(null)
  let activeController: AbortController | null = null
  let activeObjectUrl: string | null = null

  function revokeCurrentUrl(): void {
    if (activeObjectUrl) {
      URL.revokeObjectURL(activeObjectUrl)
      activeObjectUrl = null
    }
  }

  function abortInflight(): void {
    if (activeController) {
      activeController.abort()
      activeController = null
    }
  }

  const request = useLatestRequest(async (source: FilePreviewSource) => {
    abortInflight()
    const controller = new AbortController()
    activeController = controller

    const { blob, contentType: fetchedType } = await source.fetchBlob(controller.signal)
    const contentType
      = fetchedType || source.contentType || blob.type || 'application/octet-stream'
    const filename = source.filename ?? ''
    const kind = classifyFilePreview({ filename, contentType })

    let objectUrl: string | null = null
    let textContent: string | null = null

    if (kind === 'text' && blob.size <= maxTextBytes) {
      textContent = await blob.text()
    }
    else if (kind === 'image' || kind === 'pdf') {
      objectUrl = URL.createObjectURL(blob)
    }

    if (controller.signal.aborted) {
      if (objectUrl)
        URL.revokeObjectURL(objectUrl)
      throw new DOMException('Preview aborted', 'AbortError')
    }

    revokeCurrentUrl()
    activeObjectUrl = objectUrl
    const nextState: FilePreviewState = {
      kind,
      objectUrl,
      textContent,
      contentType,
      filename,
    }
    state.value = nextState
    return nextState
  })

  async function load(source: FilePreviewSource): Promise<void> {
    await request.run(source)
  }

  function clear(): void {
    abortInflight()
    request.cancel()
    revokeCurrentUrl()
    state.value = null
  }

  if (getCurrentScope()) {
    onScopeDispose(() => {
      clear()
    })
  }

  return {
    state,
    kind: computed(() => state.value?.kind ?? 'download'),
    objectUrl: computed(() => state.value?.objectUrl ?? null),
    textContent: computed(() => state.value?.textContent ?? null),
    loading: request.loading,
    failed: request.failed,
    error: request.error,
    load,
    clear,
  }
}
