import { describe, expect, it } from 'vitest'
import {
  addColorAlpha,
  getAntDColorPalette,
  getAntDPaletteColorByIndex,
  getColorPalette,
  getDeltaE,
  getHex,
  getHsl,
  getHsv,
  getPaletteColorByNumber,
  getRgb,
  getRgbString,
  isValidColor,
  isWhiteColor,
  mixColor,
  transformColorWithOpacity,
  transformHslToHex,
} from '@/utils/color'
import { normalizeCssLength } from '@/utils/common'
import {
  formatJsonText,
  isPlainRecord,
  safeParseJson,
  safeParseJsonObject,
  safeStringifyJson,
} from '@/utils/json'

describe('utils/json', () => {
  it('validates plain records', () => {
    expect(isPlainRecord({})).toBe(true)
    expect(isPlainRecord({ a: 1 })).toBe(true)
    expect(isPlainRecord(null)).toBe(false)
    expect(isPlainRecord(undefined)).toBe(false)
    expect(isPlainRecord([])).toBe(false)
    expect(isPlainRecord('str')).toBe(false)
    expect(isPlainRecord(42)).toBe(false)
  })

  it('safely parses JSON values and plain objects', () => {
    expect(safeParseJson(null)).toBeUndefined()
    expect(safeParseJson('   ')).toBeUndefined()
    expect(safeParseJson('{bad')).toBeUndefined()
    expect(safeParseJson(' [1, 2] ')).toEqual([1, 2])
    expect(safeParseJson('{"ok":true}')).toEqual({ ok: true })

    expect(safeParseJsonObject('{"a":1}')).toEqual({ a: 1 })
    expect(safeParseJsonObject('[1,2]')).toBeNull()
    expect(safeParseJsonObject('123')).toBeNull()
    expect(safeParseJsonObject('bad')).toBeNull()
  })

  it('safely stringifies and formats JSON text including unserializable values', () => {
    expect(safeStringifyJson({ a: 1 }, 0)).toBe('{"a":1}')
    expect(safeStringifyJson(undefined)).toBe('')
    expect(safeStringifyJson(10n)).toBe('10')

    const circular: Record<string, unknown> = {}
    circular.self = circular
    expect(safeStringifyJson(circular)).toBe('[object Object]')

    expect(formatJsonText('   ')).toBe('')
    expect(formatJsonText('{"b":2}')).toBe('{\n  "b": 2\n}')
    expect(formatJsonText('{"b":2}', 0)).toBe('{"b":2}')
    expect(formatJsonText('{invalid}')).toBeNull()
  })
})

describe('utils/common (normalizeCssLength)', () => {
  it('normalizes positive numbers, numeric strings, CSS units, and fallbacks', () => {
    expect(normalizeCssLength(undefined, '680px')).toBe('680px')
    expect(normalizeCssLength('', '680px')).toBe('680px')
    expect(normalizeCssLength('   ', '680px')).toBe('680px')
    expect(normalizeCssLength(400, '680px')).toBe('400px')
    expect(normalizeCssLength(' 520 ', '680px')).toBe('520px')
    expect(normalizeCssLength(0, '680px')).toBe('680px')
    expect(normalizeCssLength(-10, '680px')).toBe('680px')
    expect(normalizeCssLength(Number.NaN, '680px')).toBe('680px')
    expect(normalizeCssLength(Infinity, '680px')).toBe('680px')
    expect(normalizeCssLength('80%', '680px')).toBe('80%')
    expect(normalizeCssLength('calc(100% - 24px)', '680px')).toBe('calc(100% - 24px)')
    expect(normalizeCssLength('auto', '680px')).toBe('auto')
  })
})

describe('utils/color', () => {
  it('converts and inspects colors accurately', () => {
    expect(isValidColor('#1677ff')).toBe(true)
    expect(isValidColor('red')).toBe(true)
    expect(isValidColor('not-a-color')).toBe(false)

    expect(getHex('rgb(255, 0, 0)')).toBe('#ff0000')
    expect(getRgb('#00ff00')).toEqual({ r: 0, g: 255, b: 0, a: 1 })
    expect(getRgbString('#102030')).toBe('16 32 48')
    expect(getHsl('#ff0000')).toMatchObject({ h: 0, s: 100, l: 50 })
    expect(getHsv('#ff0000')).toMatchObject({ h: 0, s: 100, v: 100 })
    expect(transformHslToHex({ h: 0, s: 100, l: 50 })).toBe('#ff0000')

    expect(getDeltaE('#1677ff', '#1677ff')).toBe(0)
    expect(getDeltaE('#000000', '#ffffff')).toBeGreaterThan(0.5)
    expect(isWhiteColor('#fff')).toBe(true)
    expect(isWhiteColor('white')).toBe(true)
    expect(isWhiteColor('#fefefe')).toBe(false)
  })

  it('supports alpha, mixing, and opacity compositing', () => {
    expect(addColorAlpha('#ff0000', 0.5)).toBe('#ff000080')
    expect(mixColor('#000000', '#ffffff', 0)).toBe('#000000')
    expect(mixColor('#000000', '#ffffff', 1)).toBe('#ffffff')
    expect(transformColorWithOpacity('#000000', 0.5, '#ffffff')).toBe('#808080')
    expect(transformColorWithOpacity('#ff0000', 1, '#000000')).toBe('#ff0000')
  })

  it('generates 11-step AntD light/dark palettes and rejects invalid input', () => {
    expect(() => getAntDPaletteColorByIndex('invalid', 6)).toThrow('Invalid input color value')
    expect(getAntDPaletteColorByIndex('#1677ff', 6)).toBe('#1677ff')

    // Achromatic color preserves zero saturation
    const lightGray = getAntDPaletteColorByIndex('#808080', 3)
    expect(getHsv(lightGray).s).toBe(0)

    const lightPalette = getAntDColorPalette('#1677ff', false)
    const darkPalette = getAntDColorPalette('#1677ff', true)
    expect(lightPalette).toHaveLength(11)
    expect(darkPalette).toHaveLength(11)
    expect(lightPalette[5]).toBe('#1677ff')
    expect(darkPalette[5]).not.toBe(lightPalette[5])
    // Index 1 (lightest) has higher brightness than index 10 (darkest) in light mode
    expect(getHsv(lightPalette[0]!).v).toBeGreaterThan(getHsv(lightPalette[9]!).v)

    const paletteMap = getColorPalette('#1677ff')
    expect([
      ...paletteMap.keys(),
    ]).toEqual([
      50,
      100,
      200,
      300,
      400,
      500,
      600,
      700,
      800,
      900,
      950,
    ])
    expect(getPaletteColorByNumber('#1677ff', 500)).toBe('#1677ff')
  })
})
