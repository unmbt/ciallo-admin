<script setup lang="ts">
import CommonModal from './index.vue'
import { MODAL_STACK_INJECTION_KEY } from './modal-context'
import type { CommonModalInstance } from './types'
import type { AnyModalOpenConfig, ModalStackApi } from './modal-context'

defineOptions({ name: 'ModalHost' })

interface StackEntry {
  id: number
  instance: CommonModalInstance | null
}

const stack = shallowRef<StackEntry[]>([])
let nextId = 0

function setEntryRef(id: number, el: unknown) {
  const entry = stack.value.find(item => item.id === id)
  if (entry)
    entry.instance = (el as CommonModalInstance | null) ?? null
}

function removeEntry(id: number) {
  stack.value = stack.value.filter(item => item.id !== id)
}

async function mountEntry(): Promise<StackEntry | null> {
  const entry: StackEntry = {
    id: ++nextId,
    instance: null,
  }
  stack.value = [...stack.value, entry]
  await nextTick()
  if (!entry.instance) {
    removeEntry(entry.id)
    return null
  }
  return entry
}

const open: ModalStackApi['open'] = (async (config: AnyModalOpenConfig) => {
  const entry = await mountEntry()
  if (!entry?.instance)
    return
  await entry.instance.doOpen(config as never)
}) as ModalStackApi['open']

const openAsync: ModalStackApi['openAsync'] = (async (config: Omit<AnyModalOpenConfig, 'onClose'>) => {
  const entry = await mountEntry()
  if (!entry?.instance)
    return undefined
  try {
    return await entry.instance.openAsync(config as never)
  }
  catch {
    removeEntry(entry.id)
    return undefined
  }
}) as ModalStackApi['openAsync']

function closeTop() {
  const top = stack.value[stack.value.length - 1]
  top?.instance?.doClose()
}

function closeAll() {
  for (let i = stack.value.length - 1; i >= 0; i--)
    stack.value[i]?.instance?.doClose()
}

const api: ModalStackApi = {
  open,
  openAsync,
  closeTop,
  closeAll,
}

provide(MODAL_STACK_INJECTION_KEY, api)
defineExpose(api)
</script>

<template>
  <slot />
  <CommonModal
    v-for="entry in stack"
    :key="entry.id"
    :ref="el => setEntryRef(entry.id, el)"
    @after-leave="removeEntry(entry.id)"
  />
</template>
