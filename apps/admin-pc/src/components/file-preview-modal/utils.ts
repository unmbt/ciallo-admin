import { classifyFilePreview, fileExtension } from '@web/common'

/** 文件预览模式 */
export type ExtendedPreviewMode = 'image' | 'pdf' | 'docx' | 'excel' | 'video' | 'audio' | 'text' | 'download'

const DOCX_MIME = 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'
const XLSX_MIME = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
const XLS_MIME = 'application/vnd.ms-excel'
const VIDEO_EXTS = new Set(['mp4', 'webm', 'ogg', 'mov', 'm4v'])
const AUDIO_EXTS = new Set([
  'mp3',
  'wav',
  'flac',
  'm4a',
  'aac',
  'oga',
])

/** 文件预览弹窗入参 */
export interface FilePreviewParams {
  /** 文件 ID */
  fileId?: string | null
  /** 文件名 */
  filename?: string | null
  /** MIME 类型 */
  contentType?: string | null
  /** 文件大小（字节） */
  size?: string | number | null
}

export function detectPreviewMode(filename: string | null | undefined, contentType: string | null | undefined): ExtendedPreviewMode {
  const mime = (contentType ?? '').split(';', 1)[0]?.trim().toLowerCase() ?? ''
  const ext = fileExtension(filename ?? '')

  if (mime === DOCX_MIME || ext === 'docx')
    return 'docx'
  if (mime === XLSX_MIME || mime === XLS_MIME || ext === 'xlsx' || ext === 'xls')
    return 'excel'
  if (mime.startsWith('video/') || (!mime && VIDEO_EXTS.has(ext)))
    return 'video'
  if (mime.startsWith('audio/') || (!mime && AUDIO_EXTS.has(ext)))
    return 'audio'

  return classifyFilePreview({ filename, contentType: mime })
}

/** 根据文件类型推荐弹窗宽度（富文档 1040px，其余 860px）。 */
export function resolveFilePreviewWidth(params: FilePreviewParams): number {
  const mode = detectPreviewMode(params.filename, params.contentType)
  return mode === 'pdf' || mode === 'docx' || mode === 'excel'
    ? 1040
    : 860
}
