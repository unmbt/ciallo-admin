import type { ProblemDetails } from '@ciallo-admin/api-client'

export type DateInput = Date | number | string
export type NumericInput = number | string | null | undefined

/**
 * Pads a number with leading zero to at least 2 digits.
 */
export function pad2(num: number): string {
  return String(Math.trunc(num)).padStart(2, '0')
}

function toValidDate(value: DateInput | null | undefined): Date | null {
  if (value === null || value === undefined || value === '') {
    return null
  }
  if (value instanceof Date) {
    return Number.isNaN(value.getTime())
      ? null
      : value
  }
  if (typeof value === 'number') {
    if (!Number.isFinite(value) || value <= 0)
      return null
    const d = new Date(value)
    return Number.isNaN(d.getTime())
      ? null
      : d
  }
  const trimmed = value.trim()
  if (trimmed.length === 0)
    return null
  if (/^-?\d+$/.test(trimmed)) {
    const num = Number(trimmed)
    if (!Number.isFinite(num) || num <= 0)
      return null
    const d = new Date(num)
    return Number.isNaN(d.getTime())
      ? null
      : d
  }
  const d = new Date(trimmed)
  return Number.isNaN(d.getTime())
    ? null
    : d
}

/**
 * Formats an RFC 9457 ProblemDetails object into a user-facing error message.
 */
export function formatProblemMessage(
  problem: ProblemDetails | null | undefined,
): string {
  if (!problem)
    return 'Unexpected error'
  const detail = problem.detail?.trim() || problem.title?.trim() || 'Unexpected error'
  if (problem.trace_id) {
    return `${detail} (trace: ${problem.trace_id})`
  }
  return detail
}

/**
 * Formats a Unix epoch millisecond timestamp (number or Int64String) using local locale.
 */
export function formatTimestamp(ms: string | number): string {
  const num = typeof ms === 'string'
    ? Number(ms)
    : ms
  if (!Number.isFinite(num) || num <= 0)
    return '-'
  return new Date(num).toLocaleString()
}

/**
 * Formats a Date/timestamp/string as `YYYY-MM-DD`.
 */
export function formatDate(
  value: DateInput | null | undefined,
  fallback = '-',
): string {
  const date = toValidDate(value)
  if (!date)
    return fallback
  return `${date.getFullYear()}-${pad2(date.getMonth() + 1)}-${pad2(date.getDate())}`
}

/**
 * Formats a Date/timestamp/string as `YYYY-MM-DD HH:mm:ss`.
 */
export function formatDateTime(
  value: DateInput | null | undefined,
  fallback = '-',
): string {
  const date = toValidDate(value)
  if (!date)
    return fallback
  return `${formatDate(date)} ${pad2(date.getHours())}:${pad2(date.getMinutes())}:${pad2(date.getSeconds())}`
}

/**
 * Formats a byte size (number or Int64String) into human-readable B / KB / MB / GB / TB.
 */
export function formatFileSize(
  bytes: NumericInput,
  fallback = '-',
): string {
  if (bytes === null || bytes === undefined || bytes === '') {
    return fallback
  }
  const num = typeof bytes === 'string'
    ? Number(bytes)
    : bytes
  if (!Number.isFinite(num) || num < 0)
    return fallback
  if (num === 0)
    return '0 B'
  const units = ['B', 'KB', 'MB', 'GB', 'TB'] as const
  let value = num
  let unitIdx = 0
  while (value >= 1024 && unitIdx < units.length - 1) {
    value /= 1024
    unitIdx += 1
  }
  return unitIdx === 0
    ? `${Math.trunc(value)} ${units[unitIdx]}`
    : `${value.toFixed(1)} ${units[unitIdx]}`
}

/**
 * Formats a duration in milliseconds into a compact human-readable label.
 */
export function formatDuration(
  ms: NumericInput,
  fallback = '-',
): string {
  if (ms === null || ms === undefined || ms === '') {
    return fallback
  }
  const num = typeof ms === 'string'
    ? Number(ms)
    : ms
  if (!Number.isFinite(num) || num < 0)
    return fallback
  if (num < 1000)
    return `${Math.round(num)}ms`
  if (num < 60_000)
    return `${(num / 1000).toFixed(2)}s`
  const totalSeconds = Math.floor(num / 1000)
  const hours = Math.floor(totalSeconds / 3600)
  const minutes = Math.floor((totalSeconds % 3600) / 60)
  const seconds = totalSeconds % 60
  if (hours > 0) {
    return seconds > 0
      ? `${hours}h ${minutes}m ${seconds}s`
      : `${hours}h ${minutes}m`
  }
  return seconds > 0
    ? `${minutes}m ${seconds}s`
    : `${minutes}m`
}

/**
 * Formats a monetary/decimal amount with grouping and 2 fraction digits.
 */
export function formatAmount(
  value: NumericInput,
  locale = 'zh-CN',
  fallback = '-',
): string {
  if (value === null || value === undefined || value === '')
    return fallback
  const num = typeof value === 'string'
    ? Number(value)
    : value
  if (!Number.isFinite(num))
    return fallback
  return num.toLocaleString(locale, {
    minimumFractionDigits: 2,
    maximumFractionDigits: 2,
  })
}

/**
 * Safely parses a non-negative integer count (such as `totalCount`, `pageNum`, `pageSize`)
 * without performing arithmetic on Snowflake IDs.
 */
export function parseSafeInt(
  value: NumericInput,
  fallback = 0,
): number {
  if (value === null || value === undefined || value === '') {
    return fallback
  }
  const parsed = typeof value === 'number'
    ? value
    : Number(value.trim())
  if (!Number.isSafeInteger(parsed) || parsed < 0) {
    return fallback
  }
  return parsed
}
