import { execFileSync } from 'node:child_process'
import { readdirSync, readFileSync } from 'node:fs'
import { join } from 'node:path'

const dir = 'packages/server-common'
let failed = false

for (const entry of readdirSync(dir)) {
  if (!entry.endsWith('.mbt') || entry.endsWith('.gen.mbt'))
    continue
  const filePath = join(dir, entry)
  const actual = readFileSync(filePath, 'utf8').replaceAll('\r\n', '\n')
  // eslint-disable-next-line sonarjs/no-os-command-from-path -- developer toolchain binary resolved from PATH
  const expected = execFileSync('moonfmt', [filePath], { encoding: 'utf8' }).replaceAll('\r\n', '\n')
  if (actual !== expected) {
    console.error(`Unformatted MoonBit file: ${filePath}`)
    failed = true
  }
}

if (failed)
  process.exit(1)
