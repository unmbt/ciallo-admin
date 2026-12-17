import {
  computed,

  getCurrentScope,
  onScopeDispose,
  shallowRef,
} from 'vue'
import type { ComputedRef } from 'vue'
import type { SubmitResult } from '../types/asyncTask'
import type { UploadQueueItem } from '../types/upload'
import { useSubmit } from './useSubmit'

export interface UseUploadQueueReturn<T> {
  items: ComputedRef<readonly UploadQueueItem<T>[]>
  busy: ComputedRef<boolean>
  canClose: () => boolean
  enqueue: (files: readonly File[]) => Promise<SubmitResult<void>>
  retry: (id: number) => Promise<SubmitResult<void>>
  remove: (id: number) => void
  clear: () => void
}

/**
 * Bounded-concurrency upload queue:
 * individual file failures do not abort sibling uploads; only failed items retain `file` for explicit retry;
 * scope disposal prevents starting any further queued uploads.
 */
export function useUploadQueue<T>(
  upload: (file: File) => Promise<T>,
  concurrency = 3,
): UseUploadQueueReturn<T> {
  if (!Number.isInteger(concurrency) || concurrency < 1) {
    throw new Error('Upload concurrency must be a positive integer')
  }

  const items = shallowRef<UploadQueueItem<T>[]>([])
  let nextId = 0
  let active = true

  if (getCurrentScope()) {
    onScopeDispose(() => {
      active = false
    })
  }

  function update(id: number, patch: Partial<UploadQueueItem<T>>): void {
    if (!active)
      return
    items.value = items.value.map(item =>
      item.id === id
        ? {
            ...item,
            ...patch,
          }
        : item,
    )
  }

  async function drain(batch: UploadQueueItem<T>[]): Promise<void> {
    let cursor = 0
    async function worker(): Promise<void> {
      while (cursor < batch.length) {
        if (!active)
          break
        const item = batch[cursor++]
        if (!item?.file)
          continue
        update(item.id, { status: 'uploading', error: undefined })
        try {
          const result = await upload(item.file)
          update(item.id, { status: 'success', result, file: undefined })
        }
        catch (error) {
          update(item.id, { status: 'error', error })
        }
      }
    }
    const workerCount = Math.min(concurrency, batch.length)
    await Promise.all(Array.from({ length: workerCount }, worker))
  }

  const { busy, submit, canClose } = useSubmit(
    async (files: readonly File[], retryId?: number) => {
      const batch: UploadQueueItem<T>[]
        = retryId === undefined
          ? files.map(file => ({
              id: ++nextId,
              name: file.name,
              file,
              status: 'waiting' as const,
            }))
          : items.value.filter(
              item => item.id === retryId && item.status === 'error',
            )

      if (retryId === undefined && batch.length > 0) {
        items.value = [
          ...items.value,
          ...batch,
        ]
      }
      if (batch.length > 0) {
        await drain(batch)
      }
    },
  )

  function remove(id: number): void {
    if (active && !busy.value) {
      items.value = items.value.filter(item => item.id !== id)
    }
  }

  function clear(): void {
    if (active && !busy.value) {
      items.value = []
    }
  }

  return {
    items: computed<readonly UploadQueueItem<T>[]>(() => items.value),
    busy,
    canClose,
    enqueue: (files: readonly File[]) => submit(files),
    retry: (id: number) => submit([], id),
    remove,
    clear,
  }
}
