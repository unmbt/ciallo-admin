import { mount } from '@vue/test-utils'
import { describe, expect, it, vi } from 'vitest'
import { defineComponent, h, nextTick } from 'vue'
import { MODAL_STACK_INJECTION_KEY } from '@/components/common-modal/modal-context'
import ModalHost from '@/components/common-modal/ModalHost.vue'
import { useModal } from '@/hooks/use-modal'
import type { ModalStackApi } from '@/components/common-modal/modal-context'

const DummyContent = defineComponent({
  name: 'DummyContent',
  render: () => h('div', 'content'),
})

describe('common-modal context, useModal & ModalHost', () => {
  it('exports a stable symbol for MODAL_STACK_INJECTION_KEY', () => {
    expect(typeof MODAL_STACK_INJECTION_KEY).toBe('symbol')
    expect(MODAL_STACK_INJECTION_KEY.description).toBe('admin-pc:modal-stack')
  })

  it('returns a failing fallback API from useModal when no ModalHost is provided', async () => {
    let api!: ModalStackApi
    const Consumer = defineComponent({
      setup() {
        api = useModal()
        return () => h('div')
      },
    })
    const wrapper = mount(Consumer)

    await expect(api.open({ component: DummyContent })).rejects.toThrow(/ModalHost/)
    await expect(api.openAsync({ component: DummyContent })).rejects.toThrow(/ModalHost/)
    expect(() => api.closeTop()).toThrow(/ModalHost/)
    expect(() => api.closeAll()).toThrow(/ModalHost/)

    wrapper.unmount()
  })

  it('returns the injected ModalStackApi when MODAL_STACK_INJECTION_KEY is provided', () => {
    const providedApi: ModalStackApi = {
      open: vi.fn().mockResolvedValue(undefined) as ModalStackApi['open'],
      openAsync: vi.fn().mockResolvedValue(true) as ModalStackApi['openAsync'],
      closeTop: vi.fn(),
      closeAll: vi.fn(),
    }
    let received!: ModalStackApi
    const Consumer = defineComponent({
      setup() {
        received = useModal()
        return () => h('div')
      },
    })
    const wrapper = mount(Consumer, {
      global: {
        provide: {
          [MODAL_STACK_INJECTION_KEY as symbol]: providedApi,
        },
      },
    })

    expect(received).toBe(providedApi)
    wrapper.unmount()
  })

  it('coordinates stacked open, openAsync, closeTop, closeAll, and after-leave cleanup in ModalHost', async () => {
    const closeOrder: number[] = []
    const instances: Array<{
      index: number
      doOpen: ReturnType<typeof vi.fn>
      openAsync: ReturnType<typeof vi.fn>
      doClose: ReturnType<typeof vi.fn>
      resolveAsync?: (value: unknown) => void
    }> = []

    const CommonModalStub = defineComponent({
      name: 'CommonModal',
      emits: ['afterLeave'],
      setup(_, { expose }) {
        const index = instances.length + 1
        const record: (typeof instances)[number] = {
          index,
          doOpen: vi.fn().mockResolvedValue(undefined),
          openAsync: vi.fn().mockImplementation(() => new Promise((resolve) => {
            record.resolveAsync = resolve
          })),
          doClose: vi.fn(() => {
            closeOrder.push(index)
          }),
        }
        instances.push(record)
        expose({
          doOpen: record.doOpen,
          openAsync: record.openAsync,
          doClose: record.doClose,
        })
        return () => h('div', { 'class': 'modal-stub', 'data-index': index })
      },
    })

    let modalApi!: ModalStackApi
    const Child = defineComponent({
      setup() {
        modalApi = useModal()
        return () => h('span', 'child')
      },
    })

    const wrapper = mount(ModalHost, {
      slots: {
        default: () => h(Child),
      },
      global: {
        stubs: {
          CommonModal: CommonModalStub,
        },
      },
    })

    await modalApi.open({ title: 'First', component: DummyContent })
    expect(instances).toHaveLength(1)
    expect(instances[0]?.doOpen).toHaveBeenCalledWith({ title: 'First', component: DummyContent })

    const asyncPromise = modalApi.openAsync<Record<string, unknown>, string>({
      title: 'Second',
      component: DummyContent,
    })
    await vi.waitFor(() => {
      expect(instances).toHaveLength(2)
      expect(instances[1]?.resolveAsync).toBeDefined()
    })

    modalApi.closeTop()
    expect(closeOrder).toEqual([2])

    modalApi.closeAll()
    expect(closeOrder).toEqual([2, 2, 1])

    instances[1]?.resolveAsync?.('confirmed')
    await expect(asyncPromise).resolves.toBe('confirmed')

    // Emit after-leave on first modal stub and confirm it is removed from stack
    const stubs = wrapper.findAllComponents(CommonModalStub)
    expect(stubs).toHaveLength(2)
    stubs[0]?.vm.$emit('afterLeave')
    await nextTick()
    expect(wrapper.findAllComponents(CommonModalStub)).toHaveLength(1)

    wrapper.unmount()
  })

  it('removes stack entry and returns undefined when openAsync rejects', async () => {
    const CommonModalStub = defineComponent({
      name: 'CommonModal',
      setup(_, { expose }) {
        expose({
          doOpen: vi.fn(),
          openAsync: vi.fn().mockRejectedValue(new Error('boom')),
          doClose: vi.fn(),
        })
        return () => h('div', { class: 'modal-stub' })
      },
    })

    let modalApi!: ModalStackApi
    const Child = defineComponent({
      setup() {
        modalApi = useModal()
        return () => h('span')
      },
    })

    const wrapper = mount(ModalHost, {
      slots: {
        default: () => h(Child),
      },
      global: {
        stubs: { CommonModal: CommonModalStub },
      },
    })

    await expect(modalApi.openAsync({ component: DummyContent })).resolves.toBeUndefined()
    await nextTick()
    expect(wrapper.findAllComponents(CommonModalStub)).toHaveLength(0)

    wrapper.unmount()
  })
})
