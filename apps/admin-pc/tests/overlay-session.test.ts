import { mount } from '@vue/test-utils'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { defineComponent, h } from 'vue'
import { useOverlaySession } from '@/components/common-modal/use-overlay-session'
import { toast } from '@/utils'

vi.mock('@/utils', async (importOriginal) => {
  const actual = await importOriginal<typeof import('@/utils')>()
  return {
    ...actual,
    toast: {
      success: vi.fn(),
      warning: vi.fn(),
      error: vi.fn(),
      info: vi.fn(),
    },
  }
})

const CompA = defineComponent({
  name: 'CompA',
  render: () => h('div', 'A'),
})
const CompB = defineComponent({
  name: 'CompB',
  render: () => h('div', 'B'),
})

function mountSession(onAfterClear = vi.fn()) {
  let state!: ReturnType<typeof useOverlaySession>
  const Host = defineComponent({
    setup() {
      state = useOverlaySession({
        label: 'TestOverlay',
        loadErrorMessage: 'Failed to load',
        emptyComponentMessage: 'Empty component',
        onAfterClear,
      })
      return () => h('div')
    },
  })
  const wrapper = mount(Host)
  return { state, wrapper, onAfterClear }
}

describe('useOverlaySession', () => {
  afterEach(() => {
    vi.clearAllMocks()
  })

  it('opens with direct and lazy components and closes with payload', async () => {
    const { state, wrapper } = mountSession()
    const applyState = vi.fn()
    const onClose = vi.fn()

    await state.openSession({
      component: CompA,
      params: { id: 1 },
      onClose,
      applyState,
    })

    expect(applyState).toHaveBeenCalledOnce()
    expect(state.visible.value).toBe(true)
    expect(state.session.value?.component).toBe(CompA)
    expect(state.session.value?.params).toEqual({ id: 1 })

    state.session.value?.close({ saved: true })
    expect(state.visible.value).toBe(false)
    expect(onClose).toHaveBeenCalledWith({ saved: true })

    // Lazy loader with { default } export
    const resultPromise = state.openSessionAsync<string>({
      component: async () => ({ default: CompB }),
      applyState: vi.fn(),
    })
    await Promise.resolve()
    await Promise.resolve()
    expect(state.visible.value).toBe(true)
    expect(state.session.value?.component).toBe(CompB)

    state.doClose('ok')
    await expect(resultPromise).resolves.toBe('ok')

    wrapper.unmount()
  })

  it('handles missing required component and failing lazy loader without opening', async () => {
    const errorSpy = vi.spyOn(console, 'error').mockImplementation(() => {})
    const { state, wrapper } = mountSession()
    const applyState = vi.fn()

    const missing = await state.openSessionAsync({
      componentRequired: true,
      applyState,
    })
    expect(missing).toBeUndefined()
    expect(state.visible.value).toBe(false)
    expect(applyState).not.toHaveBeenCalled()
    expect(toast.error).toHaveBeenCalledWith('Empty component')

    const failed = await state.openSessionAsync({
      component: async () => {
        throw new Error('network error')
      },
      applyState,
    })
    expect(failed).toBeUndefined()
    expect(state.visible.value).toBe(false)
    expect(toast.error).toHaveBeenCalledWith('Failed to load')
    expect(errorSpy).toHaveBeenCalledTimes(2)

    wrapper.unmount()
  })

  it('discards stale lazy loads and invalidates pending loads on doClose', async () => {
    const { state, wrapper } = mountSession()
    let resolveFirst!: (mod: { default: typeof CompA }) => void
    let resolveSecond!: (mod: { default: typeof CompB }) => void

    const p1 = state.openSession({
      component: () => new Promise((resolve) => {
        resolveFirst = resolve
      }),
      applyState: vi.fn(),
    })
    const p2 = state.openSession({
      component: () => new Promise((resolve) => {
        resolveSecond = resolve
      }),
      applyState: vi.fn(),
    })

    resolveSecond({ default: CompB })
    await p2
    expect(state.session.value?.component).toBe(CompB)

    resolveFirst({ default: CompA })
    await p1
    expect(state.session.value?.component).toBe(CompB)

    // Close and verify a subsequent pending load is invalidated by doClose
    state.doClose()
    let resolveThird!: (mod: { default: typeof CompA }) => void
    const p3 = state.openSessionAsync({
      component: () => new Promise((resolve) => {
        resolveThird = resolve
      }),
      applyState: vi.fn(),
    })
    state.doClose()
    resolveThird({ default: CompA })
    await expect(p3).resolves.toBeUndefined()
    expect(state.visible.value).toBe(false)

    wrapper.unmount()
  })

  it('enforces canClose for cancel/external close/replace while allowing payload close', async () => {
    const { state, wrapper } = mountSession()
    let locked = true
    const onClose = vi.fn()

    await state.openSession({
      component: CompA,
      onClose,
      applyState: vi.fn(),
    })
    state.setContentRef({
      canClose: () => !locked,
    })
    expect(state.canClose.value).toBe(false)

    state.doClose()
    expect(state.visible.value).toBe(true)

    state.handleUpdateShow(false)
    expect(state.visible.value).toBe(true)

    // Replacing while locked is blocked
    const replaceRes = await state.openSessionAsync({
      component: CompB,
      applyState: vi.fn(),
    })
    expect(replaceRes).toBeUndefined()
    expect(state.session.value?.component).toBe(CompA)

    // Closing WITH a payload bypasses canClose (successful submit)
    state.doClose(true)
    expect(state.visible.value).toBe(false)
    expect(onClose).toHaveBeenCalledWith(true)

    locked = false
    wrapper.unmount()
  })

  it('settles replaced async session with undefined and runs handleAfterLeave only when hidden', async () => {
    const { state, wrapper, onAfterClear } = mountSession()

    const firstPromise = state.openSessionAsync({
      component: CompA,
      applyState: vi.fn(),
    })
    await Promise.resolve()

    const secondPromise = state.openSessionAsync<number>({
      component: CompB,
      applyState: vi.fn(),
    })
    await expect(firstPromise).resolves.toBeUndefined()
    expect(state.session.value?.component).toBe(CompB)

    // handleAfterLeave while visible does not clear active session
    state.handleAfterLeave()
    expect(state.session.value).not.toBeNull()
    expect(onAfterClear).not.toHaveBeenCalled()

    state.doClose(42)
    await expect(secondPromise).resolves.toBe(42)

    state.handleAfterLeave()
    expect(state.session.value).toBeNull()
    expect(onAfterClear).toHaveBeenCalledOnce()

    wrapper.unmount()
  })

  it('disposes cleanly on unmount and blocks subsequent opens', async () => {
    const { state, wrapper, onAfterClear } = mountSession()

    const pending = state.openSessionAsync({
      component: CompA,
      applyState: vi.fn(),
    })
    await Promise.resolve()

    wrapper.unmount()
    await expect(pending).resolves.toBeUndefined()
    expect(state.session.value).toBeNull()
    expect(onAfterClear).toHaveBeenCalledOnce()

    const applyAfterUnmount = vi.fn()
    const afterUnmount = await state.openSessionAsync({
      component: CompB,
      applyState: applyAfterUnmount,
    })
    expect(afterUnmount).toBeUndefined()
    expect(applyAfterUnmount).not.toHaveBeenCalled()
    expect(state.session.value).toBeNull()
  })
})
