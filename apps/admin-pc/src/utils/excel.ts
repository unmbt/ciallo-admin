import type { DataTableColumns } from 'naive-ui'

export interface ExcelColumnDef<Row extends Record<string, unknown>> {
  key: string
  header: string
  width?: number
  format?: (row: Row, index: number) => string | number | boolean | null | undefined
}

export interface ExportTableToExcelOptions<Row extends Record<string, unknown>> {
  filename: string
  sheetName?: string
  columns: readonly ExcelColumnDef<Row>[]
  rows: readonly Row[]
}

const FORMULA_PREFIX_RE = /^[=+\-@\t\r]/

function sanitizeCellValue(value: unknown): string | number | boolean {
  if (value === null || value === undefined)
    return ''
  if (typeof value === 'number' || typeof value === 'boolean')
    return value
  const text = typeof value === 'object'
    ? JSON.stringify(value)
    : String(value)
  // Neutralize spreadsheet formula injection (CSV/Excel macro safety).
  return FORMULA_PREFIX_RE.test(text)
    ? `'${text}`
    : text
}

function getByPath(row: Record<string, unknown>, key: string): unknown {
  if (Object.hasOwn(row, key))
    return row[key]
  if (!key.includes('.'))
    return undefined
  let current: unknown = row
  for (const part of key.split('.')) {
    if (current === null || current === undefined || typeof current !== 'object')
      return undefined
    current = (current as Record<string, unknown>)[part]
  }
  return current
}

function normalizeXlsxFilename(raw: string): string {
  const trimmed = raw.trim() || 'export'
  return trimmed.toLowerCase().endsWith('.xlsx')
    ? trimmed
    : `${trimmed}.xlsx`
}

/**
 * Extracts exportable leaf column definitions from Naive UI `DataTableColumns`.
 * Skips selection, expand, and action-only columns without string keys/titles.
 */
export function extractExcelColumnsFromDataTable<Row extends Record<string, unknown>>(
  columns: DataTableColumns<Row>,
): ExcelColumnDef<Row>[] {
  const result: ExcelColumnDef<Row>[] = []

  const visit = (cols: DataTableColumns<Row>): void => {
    for (const col of cols) {
      if ('children' in col && Array.isArray(col.children)) {
        visit(col.children as DataTableColumns<Row>)
        continue
      }
      if ('type' in col && (col.type === 'selection' || col.type === 'expand'))
        continue
      if (!('key' in col) || (typeof col.key !== 'string' && typeof col.key !== 'number'))
        continue
      const key = String(col.key)
      if (!key || key === 'actions' || key === 'action' || key === '_actions')
        continue
      const header = typeof col.title === 'string' && col.title.trim()
        ? col.title.trim()
        : key
      const rawWidth = 'width' in col && typeof col.width === 'number'
        ? col.width
        : undefined
      result.push({
        key,
        header,
        width: rawWidth
          ? Math.max(12, Math.min(48, Math.round(rawWidth / 8)))
          : undefined,
      })
    }
  }

  visit(columns)
  return result
}

/**
 * Generates an `.xlsx` workbook in-browser using `exceljs` and triggers download.
 * Uses dynamic import so `exceljs` is code-split out of the initial page bundle.
 */
export async function exportTableToExcel<Row extends Record<string, unknown>>(
  options: ExportTableToExcelOptions<Row>,
): Promise<void> {
  const { filename, sheetName = 'Sheet1', columns, rows } = options
  if (columns.length === 0)
    return

  const ExcelJS = await import('exceljs')
  const workbook = new ExcelJS.Workbook()
  workbook.created = new Date()

  const worksheet = workbook.addWorksheet(sheetName.slice(0, 31) || 'Sheet1')
  worksheet.columns = columns.map(col => ({
    header: col.header,
    key: col.key,
    width: col.width ?? Math.max(14, Math.min(40, col.header.length * 2 + 6)),
  }))

  const headerRow = worksheet.getRow(1)
  headerRow.font = { bold: true }
  headerRow.alignment = { vertical: 'middle', horizontal: 'left' }
  headerRow.height = 24

  rows.forEach((row, idx) => {
    const record: Record<string, string | number | boolean> = {}
    for (const col of columns) {
      const rawValue = col.format
        ? col.format(row, idx)
        : getByPath(row, col.key)
      record[col.key] = sanitizeCellValue(rawValue)
    }
    worksheet.addRow(record)
  })

  // Auto-fit column widths bounded for readability.
  columns.forEach((col, colIdx) => {
    if (col.width !== undefined)
      return
    const column = worksheet.getColumn(colIdx + 1)
    let maxLen = col.header.length * 2
    column.eachCell({ includeEmpty: false }, (cell) => {
      const len = String(cell.value ?? '').length
      if (len > maxLen)
        maxLen = len
    })
    column.width = Math.max(12, Math.min(48, maxLen + 4))
  })

  const buffer = await workbook.xlsx.writeBuffer()
  const blob = new Blob([buffer], {
    type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  })
  const url = URL.createObjectURL(blob)
  try {
    const anchor = document.createElement('a')
    anchor.href = url
    anchor.download = normalizeXlsxFilename(filename)
    document.body.appendChild(anchor)
    anchor.click()
    anchor.remove()
  }
  finally {
    setTimeout(() => URL.revokeObjectURL(url), 1000)
  }
}
