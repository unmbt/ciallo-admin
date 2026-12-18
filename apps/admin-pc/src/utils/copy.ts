/** 内网 HTTP 环境下 Clipboard API 不可用，降级到临时 textarea + execCommand。 */
function legacyCopy(text: string): boolean {
  if (typeof document === 'undefined')
    return false
  const input = document.createElement('textarea')
  input.value = text
  input.style.position = 'fixed'
  input.style.opacity = '0'
  input.style.pointerEvents = 'none'
  document.body.appendChild(input)
  input.select()
  try {
    return document.execCommand('copy')
  }
  catch {
    return false
  }
  finally {
    input.remove()
  }
}

/**
 * 复制文本到剪贴板（优先 Clipboard API，失败时自动降级 execCommand）。
 */
export async function copyText(text: string): Promise<boolean> {
  if (typeof navigator !== 'undefined' && navigator.clipboard?.writeText) {
    try {
      await navigator.clipboard.writeText(text)
      return true
    }
    catch {
      // 权限受限或非安全上下文时走降级逻辑
    }
  }
  return legacyCopy(text)
}
