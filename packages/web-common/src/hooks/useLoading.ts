import type { Ref } from 'vue'
import { useBoolean } from './useBoolean'

export interface UseLoadingReturn {
  loading: Ref<boolean>
  startLoading: () => void
  endLoading: () => void
  withLoading: <T>(task: () => Promise<T>) => Promise<T>
}

/**
 * Reactive loading indicator with `withLoading` automatic try/finally guard.
 */
export function useLoading(initValue = false): UseLoadingReturn {
  const {
    bool: loading,
    setTrue: startLoading,
    setFalse: endLoading,
  } = useBoolean(initValue)

  async function withLoading<T>(task: () => Promise<T>): Promise<T> {
    startLoading()
    try {
      return await task()
    }
    finally {
      endLoading()
    }
  }

  return {
    loading,
    startLoading,
    endLoading,
    withLoading,
  }
}
