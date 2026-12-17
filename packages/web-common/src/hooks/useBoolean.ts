import { ref } from 'vue'
import type { Ref } from 'vue'

export interface UseBooleanReturn {
  bool: Ref<boolean>
  setBool: (value: boolean) => void
  setTrue: () => void
  setFalse: () => void
  toggle: () => void
}

/**
 * Reactive boolean state with explicit mutation helpers.
 */
export function useBoolean(initValue = false): UseBooleanReturn {
  const bool = ref(initValue)

  function setBool(value: boolean): void {
    bool.value = value
  }

  function setTrue(): void {
    bool.value = true
  }

  function setFalse(): void {
    bool.value = false
  }

  function toggle(): void {
    bool.value = !bool.value
  }

  return {
    bool,
    setBool,
    setTrue,
    setFalse,
    toggle,
  }
}
