/**
 * Preview renderer classification for uploaded or stored files.
 */
export type FilePreviewKind = 'image' | 'pdf' | 'text' | 'download'

/**
 * Client-side upload validation rules (server remains authoritative).
 */
export interface UploadValidationOptions {
  /** Comma-separated extensions (e.g. `.png,.pdf`) or MIME rules (e.g. `image/*`). Default: `*`. */
  accept?: string
  /** Whether multiple files may be selected in one batch. Default: `true`. */
  multiple?: boolean
  /** Remaining slot capacity (after accounting for existing/pending items). */
  remaining: number
  /** Maximum single-file size in MiB. Default: `50`. */
  maxSizeMb?: number
}

export interface UploadRejectedFile {
  file: File
  reason: string
}

export interface UploadValidationResult {
  accepted: File[]
  rejected: UploadRejectedFile[]
}

export type UploadQueueStatus = 'waiting' | 'uploading' | 'success' | 'error'

export interface UploadQueueItem<T> {
  /** Local queue identifier (not the server file ID). */
  id: number
  /** Original client filename. */
  name: string
  /** Retained for failed items to enable manual retry; cleared on success. */
  file?: File
  status: UploadQueueStatus
  result?: T
  error?: unknown
}
