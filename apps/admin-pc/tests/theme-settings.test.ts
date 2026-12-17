import { describe, expect, it } from 'vitest'
import { THEME_COLOR_PRESETS, themeSettings } from '@/theme/settings'
import { themeVars } from '@/theme/vars'

function parseRgbLuminance(rgbString: string): number {
  const match = /^rgb\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*\)$/.exec(
    rgbString.trim(),
  )
  if (!match) {
    throw new Error(`Expected rgb(r, g, b) format, got: ${rgbString}`)
  }
  const r = Number(match[1])
  const g = Number(match[2])
  const b = Number(match[3])
  return 0.2126 * r + 0.7152 * g + 0.0722 * b
}

describe('theme settings & dark/light RGB tokens', () => {
  it('provides 8 valid hex color presets with unique names', () => {
    expect(THEME_COLOR_PRESETS).toHaveLength(8)
    const names = new Set<string>()
    for (const preset of THEME_COLOR_PRESETS) {
      expect(preset.color).toMatch(/^#[0-9A-F]{6}$/i)
      expect(names.has(preset.name)).toBe(false)
      names.add(preset.name)
    }
  })

  it('uses bright canvas surfaces in light mode and true dark surfaces in dark mode', () => {
    const light = themeSettings.tokens.light.colors
    const dark = themeSettings.tokens.dark.colors

    // Light surfaces must be bright, dark text must be dark
    expect(parseRgbLuminance(light.layout)).toBeGreaterThan(220)
    expect(parseRgbLuminance(light.container)).toBeGreaterThan(240)
    expect(parseRgbLuminance(light['text-1'])).toBeLessThan(60)

    // Dark surfaces must be genuinely dark (regression guard against light-copy tokens)
    expect(dark.layout).toBeDefined()
    expect(dark.container).toBeDefined()
    expect(dark.line).toBeDefined()
    expect(dark['text-1']).toBeDefined()
    expect(dark['base-text']).toBeDefined()

    expect(parseRgbLuminance(dark.layout ?? '')).toBeLessThan(40)
    expect(parseRgbLuminance(dark.container ?? '')).toBeLessThan(50)
    expect(parseRgbLuminance(dark.line ?? '')).toBeLessThan(80)
    expect(parseRgbLuminance(dark['text-1'] ?? '')).toBeGreaterThan(200)
    expect(parseRgbLuminance(dark['base-text'] ?? '')).toBeGreaterThan(200)
  })

  it('exposes matching token keys across light, dark, and UnoCSS themeVars', () => {
    const lightKeys = Object.keys(themeSettings.tokens.light.colors).sort()
    const darkKeys = Object.keys(themeSettings.tokens.dark.colors).sort()
    expect(darkKeys).toEqual(lightKeys)

    const varColorKeys = Object.keys(themeVars.colors)
    for (const key of lightKeys) {
      expect(varColorKeys).toContain(key)
    }
    expect(themeVars.colors.primary).toContain('--primary-color')
  })
})
