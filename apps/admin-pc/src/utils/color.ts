import { colord, extend } from 'colord'
import labPlugin from 'colord/plugins/lab'
import mixPlugin from 'colord/plugins/mix'
import namesPlugin from 'colord/plugins/names'
import type { ColorPaletteNumber } from '@/theme/vars'
import type { AnyColor, HslColor, HsvColor, RgbColor } from 'colord'

extend([namesPlugin, mixPlugin, labPlugin])

export type ColorIndex = 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 | 11

const HUE_STEP = 2
const SATURATION_STEP = 16
const SATURATION_STEP_DARK = 5
const BRIGHTNESS_STEP_LIGHT = 5
const BRIGHTNESS_STEP_DARK = 15
const LIGHT_COLOR_COUNT = 5
const DARK_COLOR_COUNT = 4

const COLOR_PALETTE_NUMBERS: readonly ColorPaletteNumber[] = [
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
]

const DARK_COLOR_MAP: readonly { index: number, opacity: number }[] = [
  { index: 7, opacity: 0.15 },
  { index: 6, opacity: 0.25 },
  { index: 5, opacity: 0.3 },
  { index: 5, opacity: 0.45 },
  { index: 5, opacity: 0.65 },
  { index: 5, opacity: 0.85 },
  { index: 5, opacity: 0.9 },
  { index: 4, opacity: 0.93 },
  { index: 3, opacity: 0.95 },
  { index: 2, opacity: 0.97 },
  { index: 1, opacity: 0.98 },
]

export function isValidColor(color: AnyColor): boolean {
  return colord(color).isValid()
}

export function getHex(color: AnyColor): string {
  return colord(color).toHex()
}

export function getRgb(color: AnyColor): RgbColor {
  return colord(color).toRgb()
}

export function getRgbString(color: AnyColor): string {
  const { r, g, b } = getRgb(color)
  return `${r} ${g} ${b}`
}

export function getHsl(color: AnyColor): HslColor {
  return colord(color).toHsl()
}

export function getHsv(color: AnyColor): HsvColor {
  return colord(color).toHsv()
}

export function getDeltaE(color1: AnyColor, color2: AnyColor): number {
  return colord(color1).delta(color2)
}

export function transformHslToHex(color: HslColor): string {
  return colord(color).toHex()
}

export function addColorAlpha(color: AnyColor, alpha: number): string {
  return colord(color).alpha(alpha).toHex()
}

export function mixColor(firstColor: AnyColor, secondColor: AnyColor, ratio: number): string {
  return colord(firstColor).mix(secondColor, ratio).toHex()
}

export function transformColorWithOpacity(color: AnyColor, alpha: number, bgColor = '#ffffff'): string {
  const originColor = addColorAlpha(color, alpha)
  const { r: oR, g: oG, b: oB } = colord(originColor).toRgb()
  const { r: bgR, g: bgG, b: bgB } = colord(bgColor).toRgb()

  const calc = (origin: number, bg: number, ratio: number) => bg + (origin - bg) * ratio

  const resultRgb: RgbColor = {
    r: calc(oR, bgR, alpha),
    g: calc(oG, bgG, alpha),
    b: calc(oB, bgB, alpha),
  }
  return colord(resultRgb).toHex()
}

export function isWhiteColor(color: AnyColor): boolean {
  return colord(color).isEqual('#ffffff')
}

function getHue(hsv: HsvColor, distance: number, isLight: boolean): number {
  const hsvH = Math.round(hsv.h)
  let hue = hsvH >= 60 && hsvH <= 240
    ? (isLight
        ? hsvH - HUE_STEP * distance
        : hsvH + HUE_STEP * distance)
    : (isLight
        ? hsvH + HUE_STEP * distance
        : hsvH - HUE_STEP * distance)

  if (hue < 0)
    hue += 360
  if (hue >= 360)
    hue -= 360
  return hue
}

function getSaturation(hsv: HsvColor, distance: number, isLight: boolean): number {
  if (hsv.h === 0 && hsv.s === 0)
    return hsv.s

  let saturation: number
  if (isLight) {
    saturation = hsv.s - SATURATION_STEP * distance
  }
  else if (distance === DARK_COLOR_COUNT) {
    saturation = hsv.s + SATURATION_STEP
  }
  else {
    saturation = hsv.s + SATURATION_STEP_DARK * distance
  }

  if (saturation > 100)
    saturation = 100
  if (isLight && distance === LIGHT_COLOR_COUNT && saturation > 10)
    saturation = 10
  if (saturation < 6)
    saturation = 6

  return saturation
}

function getValue(hsv: HsvColor, distance: number, isLight: boolean): number {
  const value = isLight
    ? hsv.v + BRIGHTNESS_STEP_LIGHT * distance
    : hsv.v - BRIGHTNESS_STEP_DARK * distance

  return value > 100
    ? 100
    : value
}

export function getAntDPaletteColorByIndex(color: AnyColor, index: ColorIndex): string {
  if (!isValidColor(color)) {
    throw new Error('Invalid input color value')
  }
  if (index === 6) {
    return getHex(color)
  }

  const isLight = index < 6
  const hsv = getHsv(color)
  const distance = isLight
    ? LIGHT_COLOR_COUNT + 1 - index
    : index - LIGHT_COLOR_COUNT - 1

  const nextHsv: HsvColor = {
    h: getHue(hsv, distance, isLight),
    s: getSaturation(hsv, distance, isLight),
    v: getValue(hsv, distance, isLight),
  }

  return getHex(nextHsv)
}

export function getAntDColorPalette(
  color: AnyColor,
  darkTheme = false,
  darkThemeMixColor = '#141414',
): string[] {
  const indexes: readonly ColorIndex[] = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]
  const patterns = indexes.map(index => getAntDPaletteColorByIndex(color, index))

  if (darkTheme) {
    return DARK_COLOR_MAP.map(({ index, opacity }) => {
      const target = patterns[index] ?? patterns[5] ?? '#3D8EF0'
      return getHex(mixColor(darkThemeMixColor, target, opacity))
    })
  }

  return patterns
}

export function getColorPalette(
  color: AnyColor,
  darkTheme = false,
): Map<ColorPaletteNumber, string> {
  const colorMap = new Map<ColorPaletteNumber, string>()
  const colors = getAntDColorPalette(color, darkTheme)

  COLOR_PALETTE_NUMBERS.forEach((number, idx) => {
    const hex = colors[idx]
    if (hex) {
      colorMap.set(number, hex)
    }
  })

  return colorMap
}

export function getPaletteColorByNumber(
  color: AnyColor,
  number: ColorPaletteNumber,
  darkTheme = false,
): string {
  const colorMap = getColorPalette(color, darkTheme)
  return colorMap.get(number) ?? getHex(color)
}

export { colord }
