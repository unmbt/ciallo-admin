import type {
  FilePreviewKind,
  UploadValidationOptions,
  UploadValidationResult,
} from '../types/upload'

const USERNAME_RE = /^[\w.-]{3,64}$/
const CODE_IDENTIFIER_RE = /^[a-z0-9][\w:-]{0,63}$/i
const EMAIL_RE = /^[^\s@]+@[^\s@][^\s.@]*\.[^\s@]{2,}$/
const PHONE_CN_RE = /^1[3-9]\d{9}$/
const IMAGE_EXT_RE = /\.(?:jpg|jpeg|png|webp|gif|svg|bmp|avif|ico)$/i
const TEXT_EXT_RE = /\.(?:txt|log|csv|json|xml|yaml|yml|md|ini|conf|sql|ts|js|html|css)$/i

export function isValidUsername(value: string): boolean {
  return USERNAME_RE.test(value.trim())
}

export function isValidCodeIdentifier(value: string): boolean {
  return CODE_IDENTIFIER_RE.test(value.trim())
}

export function isValidEmail(value: string): boolean {
  return EMAIL_RE.test(value.trim())
}

export function isValidPhoneCN(value: string): boolean {
  return PHONE_CN_RE.test(value.trim())
}

export function isValidHttpUrl(value: string): boolean {
  try {
    const url = new URL(value.trim())
    return url.protocol === 'http:' || url.protocol === 'https:'
  }
  catch {
    return false
  }
}

/**
 * Validates that a route path has no path-traversal (`..`), double slashes (`//`), or backslashes (`\`).
 */
export function isValidSafeRoutePath(value: string): boolean {
  const trimmed = value.trim()
  if (trimmed.length === 0)
    return false
  if (trimmed.includes('\\') || trimmed.includes('//'))
    return false
  const segments = trimmed.split('/')
  return !segments.some(seg => seg === '..' || seg === '.')
}

/**
 * Sanitizes a post-login `redirect` query parameter to prevent open redirects (`//evil.com`, `/\evil.com`, `https://evil.com`).
 * Allows only single-slash relative in-app paths excluding `/login`.
 */
export function sanitizeRedirect(raw: unknown, fallback = '/home'): string {
  if (typeof raw !== 'string')
    return fallback
  const trimmed = raw.trim()
  if (
    !trimmed.startsWith('/')
    || trimmed.startsWith('//')
    || trimmed.startsWith('/\\')
    || trimmed.includes('\\')
  ) {
    return fallback
  }
  for (let i = 0; i < trimmed.length; i += 1) {
    const code = trimmed.charCodeAt(i)
    if (code <= 0x1F || code === 0x7F) {
      return fallback
    }
  }
  const pathname = (trimmed.split(/[?#]/, 1)[0] ?? '').toLowerCase()
  if (pathname === '/login' || pathname.startsWith('/login/')) {
    return fallback
  }
  return trimmed
}

/**
 * Client-side structural check for 5-field (min hour dom mon dow) or 6-field (sec min hour dom mon dow) cron expressions.
 * Authoritative validation always runs on the backend (`CronExpr::parse_with_seconds`).
 */
export function isValidCronExpression(value: string): boolean {
  const fields = value.trim().split(/\s+/).filter(Boolean)
  if (fields.length !== 5 && fields.length !== 6)
    return false
  const partRe = /^(?:\*|\?|\*\/\d+|\d+(?:-\d+)?(?:\/\d+)?)$/
  return fields.every(field => field.split(',').every(part => partRe.test(part)))
}

/**
 * Extracts lowercase file extension without the leading dot; returns `""` if none.
 */
export function fileExtension(name: string): string {
  const clean = name.split(/[?#]/, 1)[0] ?? ''
  const slashIdx = Math.max(clean.lastIndexOf('/'), clean.lastIndexOf('\\'))
  const base = slashIdx >= 0
    ? clean.slice(slashIdx + 1)
    : clean
  const dotIdx = base.lastIndexOf('.')
  return dotIdx <= 0
    ? ''
    : base.slice(dotIdx + 1).toLowerCase()
}

/**
 * Returns true if the URL/filename/MIME looks like an image.
 */
export function isImageFile(urlOrName?: string | null): boolean {
  if (!urlOrName)
    return false
  const clean = urlOrName.split(/[?#]/, 1)[0] ?? ''
  return (
    IMAGE_EXT_RE.test(clean)
    || urlOrName.startsWith('data:image/')
    || urlOrName.startsWith('blob:')
  )
}

/**
 * Classifies a file into `image`, `pdf`, `text`, or `download` based on MIME type and filename.
 */
export function classifyFilePreview(input: {
  filename?: string | null
  contentType?: string | null
}): FilePreviewKind {
  const mime = (input.contentType ?? '').split(';', 1)[0]?.trim().toLowerCase() ?? ''
  const filename = input.filename ?? ''
  const ext = fileExtension(filename)

  if (mime.startsWith('image/') || (!mime && IMAGE_EXT_RE.test(filename))) {
    return 'image'
  }
  if (mime === 'application/pdf' || ext === 'pdf') {
    return 'pdf'
  }
  if (
    mime.startsWith('text/')
    || mime === 'application/json'
    || mime === 'application/xml'
    || mime === 'application/javascript'
    || mime === 'application/yaml'
    || mime === 'application/x-yaml'
    || TEXT_EXT_RE.test(filename)
  ) {
    return 'text'
  }
  return 'download'
}

/**
 * Checks whether a File matches a comma-separated HTML `accept` rule (extensions or MIME types).
 */
export function matchesFileAccept(
  file: Pick<File, 'name' | 'type'>,
  accept = '*',
): boolean {
  const rules = accept
    .toLowerCase()
    .split(',')
    .map(rule => rule.trim())
    .filter(Boolean)
  if (rules.length === 0)
    return true
  const name = file.name.toLowerCase()
  const mime = file.type.toLowerCase()
  return rules.some((rule) => {
    if (rule === '*' || rule === '*/*')
      return true
    if (rule.startsWith('.'))
      return name.endsWith(rule)
    if (rule.endsWith('/*'))
      return mime.startsWith(rule.slice(0, -1))
    return mime === rule
  })
}

/**
 * Validates candidate files for upload against accept rules, empty-file check, max size, and remaining slots.
 */
export function validateUploadFiles(
  files: readonly File[],
  options: UploadValidationOptions,
): UploadValidationResult {
  const result: UploadValidationResult = { accepted: [], rejected: [] }
  const limit = Math.max(
    0,
    Math.min(
      Math.floor(options.remaining),
      options.multiple === false
        ? 1
        : Number.POSITIVE_INFINITY,
    ),
  )
  const maxSizeMb = options.maxSizeMb ?? 50
  const maxBytes = maxSizeMb * 1024 * 1024

  for (const file of files) {
    let reason = ''
    if (!matchesFileAccept(file, options.accept)) {
      reason = 'Unsupported file type'
    }
    else if (file.size === 0) {
      reason = 'Empty file is not allowed'
    }
    else if (file.size > maxBytes) {
      reason = `File exceeds ${maxSizeMb}MB limit`
    }
    else if (result.accepted.length >= limit) {
      reason
        = options.multiple === false && limit > 0
          ? 'Only one file may be selected'
          : 'Exceeds remaining upload slots'
    }

    if (reason) {
      result.rejected.push({ file, reason })
    }
    else {
      result.accepted.push(file)
    }
  }

  return result
}
