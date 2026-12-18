import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { setNaiveUiBridge } from '@/api/ui-bridge'
import { detectPreviewMode, resolveFilePreviewWidth } from '@/components/file-preview-modal/utils'
import {
  captureRequest,
  captureRequestError,
  notifyRequestError,
  scheduleRequestError,
} from '@/utils/request-feedback'
import type { NaiveUiBridge } from '@/api/ui-bridge'

describe('utils/request-feedback', () => {
  const notificationError = vi.fn()

  beforeEach(() => {
    vi.useFakeTimers()
    notificationError.mockReset()
    setNaiveUiBridge({
      message: {
        error: vi.fn(),
        success: vi.fn(),
        warning: vi.fn(),
        info: vi.fn(),
      },
      dialog: {},
      notification: { error: notificationError },
      loadingBar: {},
    } as unknown as NaiveUiBridge)
  })

  afterEach(() => {
    vi.useRealTimers()
  })

  it('notifies once per Error object, supports string and fallback messages, and respects custom title', () => {
    const err = new Error('Boom')
    notifyRequestError(err, '自定义标题')
    notifyRequestError(err, '自定义标题')
    expect(notificationError).toHaveBeenCalledTimes(1)
    expect(notificationError).toHaveBeenCalledWith({
      title: '自定义标题',
      content: 'Boom',
      duration: 5000,
      keepAliveOnHover: true,
    })

    notifyRequestError('Plain string error')
    expect(notificationError).toHaveBeenLastCalledWith(expect.objectContaining({
      title: '请求失败',
      content: 'Plain string error',
    }))

    notifyRequestError(new Error('   '))
    expect(notificationError).toHaveBeenLastCalledWith(expect.objectContaining({
      content: '请求失败，请稍后重试',
    }))
  })

  it('ignores silent errors and AbortError instances', () => {
    notifyRequestError({ silent: true, message: 'hidden' })
    const abortErr = new Error('aborted')
    abortErr.name = 'AbortError'
    notifyRequestError(abortErr)
    expect(notificationError).not.toHaveBeenCalled()
  })

  it('schedules deferred notifications, deduplicates scheduling, and cancels on captureRequestError', () => {
    const err1 = new Error('deferred')
    scheduleRequestError(err1)
    scheduleRequestError(err1)
    expect(notificationError).not.toHaveBeenCalled()

    vi.runAllTimers()
    expect(notificationError).toHaveBeenCalledTimes(1)
    expect(notificationError).toHaveBeenCalledWith(expect.objectContaining({ content: 'deferred' }))

    // Already-reported error is not scheduled again
    scheduleRequestError(err1)
    vi.runAllTimers()
    expect(notificationError).toHaveBeenCalledTimes(1)

    // Captured before timer fires -> cancelled
    const err2 = new Error('handled locally')
    scheduleRequestError(err2)
    captureRequestError(err2)
    vi.runAllTimers()
    expect(notificationError).toHaveBeenCalledTimes(1)

    // Primitive passed to captureRequestError is a safe no-op
    captureRequestError('not-an-object')
    captureRequestError(null)
  })

  it('captureRequest passes through resolved values and captures + rethrows rejections', async () => {
    await expect(captureRequest(async () => 'ok')).resolves.toBe('ok')

    const err = new Error('api failure')
    scheduleRequestError(err)
    await expect(captureRequest(async () => {
      throw err
    })).rejects.toThrow('api failure')

    vi.runAllTimers()
    expect(notificationError).not.toHaveBeenCalled()
  })
})

describe('file-preview-modal/utils', () => {
  it('detectPreviewMode classifies office docs, video, audio, image, pdf, text, and download', () => {
    expect(detectPreviewMode('report.docx', null)).toBe('docx')
    expect(
      detectPreviewMode('file', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document; charset=binary'),
    ).toBe('docx')

    expect(detectPreviewMode('sheet.xlsx', undefined)).toBe('excel')
    expect(detectPreviewMode('legacy.xls', undefined)).toBe('excel')
    expect(detectPreviewMode('file', 'application/vnd.ms-excel')).toBe('excel')

    expect(detectPreviewMode('clip.mp4', null)).toBe('video')
    expect(detectPreviewMode('stream', 'video/webm')).toBe('video')

    expect(detectPreviewMode('song.mp3', null)).toBe('audio')
    expect(detectPreviewMode('track', 'audio/flac')).toBe('audio')

    expect(detectPreviewMode('photo.png', null)).toBe('image')
    expect(detectPreviewMode('doc.pdf', null)).toBe('pdf')
    expect(detectPreviewMode('config.json', 'application/json')).toBe('text')
    expect(detectPreviewMode('archive.zip', 'application/octet-stream')).toBe('download')
    expect(detectPreviewMode(null, null)).toBe('download')
  })

  it('resolveFilePreviewWidth returns 1040 for rich documents and 860 for other modes', () => {
    expect(resolveFilePreviewWidth({ filename: 'a.pdf' })).toBe(1040)
    expect(resolveFilePreviewWidth({ filename: 'a.docx' })).toBe(1040)
    expect(resolveFilePreviewWidth({ filename: 'a.xlsx' })).toBe(1040)

    expect(resolveFilePreviewWidth({ filename: 'a.png' })).toBe(860)
    expect(resolveFilePreviewWidth({ filename: 'a.mp4' })).toBe(860)
    expect(resolveFilePreviewWidth({ filename: 'a.mp3' })).toBe(860)
    expect(resolveFilePreviewWidth({ filename: 'a.txt' })).toBe(860)
    expect(resolveFilePreviewWidth({ filename: 'a.bin' })).toBe(860)
  })
})
