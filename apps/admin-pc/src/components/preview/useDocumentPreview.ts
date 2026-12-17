import { useResizeObserver } from '@vueuse/core'
import { computed, nextTick, onScopeDispose, ref, shallowRef, watch } from 'vue'
import type { Ref } from 'vue'

export type DocumentPreviewKind = 'docx' | 'excel'

export interface FilePreviewRenderer {
  preview: (source: Blob) => Promise<unknown>
  destroy: () => void
}

/** Lazily loads Office preview renderers (`@js-preview/docx` or `@js-preview/excel`). */
export async function createFilePreviewRenderer(
  kind: DocumentPreviewKind,
  container: HTMLElement,
): Promise<FilePreviewRenderer> {
  if (kind === 'docx') {
    const library = await import('@js-preview/docx')
    return library.default.init(container, {
      breakPages: true,
      ignoreLastRenderedPageBreak: false,
    })
  }
  const [library] = await Promise.all([
    import('@js-preview/excel'),
    import('@js-preview/excel/lib/index.css'),
  ])
  return library.default.init(container)
}

/** Zoom state clamped to 25%–300% while active. */
export function usePreviewZoom(enabled: () => boolean) {
  const zoom = ref(100)

  function setZoom(value: number | null): void {
    if (enabled() && value !== null && Number.isFinite(value)) {
      zoom.value = Math.max(25, Math.min(300, Math.round(value)))
    }
  }

  return { zoom, setZoom }
}

/** DOCX reader controls: zoom, fit-width, page tracking and navigation without re-fetching. */
export function useDocxPreview(
  container: Ref<HTMLElement | null>,
  viewport: Ref<HTMLElement | null>,
  ready: () => boolean,
) {
  const pages = shallowRef<HTMLElement[]>([])
  const currentPage = ref(1)
  const fitToWidth = ref(true)
  const pageCount = computed(() => pages.value.length)
  const enabled = computed(() => ready() && pageCount.value > 0)
  const { zoom, setZoom: applyZoom } = usePreviewZoom(() => enabled.value)

  function syncPage(): void {
    const host = viewport.value
    if (!host || !enabled.value)
      return
    const top = host.getBoundingClientRect().top + Math.min(48, host.clientHeight / 4)
    const index = pages.value.findIndex(page => page.getBoundingClientRect().bottom > top)
    currentPage.value = index < 0
      ? pageCount.value
      : index + 1
  }

  function goToPage(value: number | null): void {
    const host = viewport.value
    if (!host || !enabled.value || value === null || !Number.isFinite(value))
      return
    const page = Math.max(1, Math.min(pageCount.value, Math.round(value)))
    const targetPage = pages.value[page - 1]
    if (!targetPage)
      return
    const top = targetPage.getBoundingClientRect().top - host.getBoundingClientRect().top + host.scrollTop - 24
    host.scrollTo({
      top: Math.max(0, top),
    })
    currentPage.value = page
  }

  function setZoom(value: number | null): void {
    if (!enabled.value || value === null || !Number.isFinite(value))
      return
    fitToWidth.value = false
    applyZoom(value)
  }

  function fitWidth(): void {
    const width = Math.max(0, ...pages.value.map(page => page.offsetWidth))
    if (!enabled.value || !viewport.value || !width)
      return
    fitToWidth.value = true
    applyZoom(Math.floor(((viewport.value.clientWidth - 48) / width) * 100))
  }

  watch(
    ready,
    (value) => {
      pages.value = value
        ? Array.from(container.value?.querySelectorAll<HTMLElement>('section.docx') ?? [])
        : []
      currentPage.value = 1
      if (value) {
        viewport.value?.scrollTo({ top: 0, left: 0 })
        fitWidth()
      }
    },
    { immediate: true, flush: 'post' },
  )

  watch(zoom, async (value, previous) => {
    const host = viewport.value
    if (!host || !previous)
      return
    const top = (host.scrollTop * value) / previous
    await nextTick()
    if (viewport.value !== host)
      return
    host.scrollTop = top
    syncPage()
  })

  useResizeObserver(viewport, () => {
    if (fitToWidth.value)
      fitWidth()
  })

  return {
    zoom,
    currentPage,
    pageCount,
    enabled,
    fitToWidth,
    setZoom,
    fitWidth,
    goToPage,
    syncPage,
  }
}

/** Excel reader adapter: triggers spreadsheet resize on container changes and scroll-to-start. */
export function useExcelPreview(
  container: Ref<HTMLElement | null>,
  viewport: Ref<HTMLElement | null>,
  ready: () => boolean,
) {
  const enabled = computed(ready)
  let resizeFrame = 0

  function scheduleResize(): void {
    cancelAnimationFrame(resizeFrame)
    resizeFrame = requestAnimationFrame(() => {
      if (enabled.value && container.value) {
        window.dispatchEvent(new Event('resize'))
      }
    })
  }

  function scrollToStart(): void {
    if (!enabled.value)
      return
    viewport.value?.scrollTo({ top: 0, left: 0 })
    container.value?.querySelectorAll<HTMLElement>('.x-spreadsheet-scrollbar').forEach((scrollbar) => {
      scrollbar.scrollTo({ top: 0, left: 0 })
    })
  }

  watch(
    ready,
    (value) => {
      if (value)
        scheduleResize()
    },
    { flush: 'post' },
  )

  useResizeObserver(viewport, scheduleResize)
  onScopeDispose(() => cancelAnimationFrame(resizeFrame))

  return { enabled, scrollToStart }
}
