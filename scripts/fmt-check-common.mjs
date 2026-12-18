import { execFileSync } from 'node:child_process'
import { readdirSync, readFileSync } from 'node:fs'
import { join } from 'node:path'

const roots = [
  'packages/server-common',
  'apps/admin-server',
  'apps/job-server',
]

function collectMbtFiles(dir, out = []) {
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    if (entry.isDirectory()) {
      if (entry.name === '_build' || entry.name === '.mooncakes' || entry.name === 'node_modules')
        continue
      collectMbtFiles(join(dir, entry.name), out)
      continue
    }
    if (!entry.name.endsWith('.mbt') || entry.name.endsWith('.gen.mbt'))
      continue
    out.push(join(dir, entry.name))
  }
  return out
}

let failed = false
for (const root of roots) {
  for (const filePath of collectMbtFiles(root).sort()) {
    const actual = readFileSync(filePath, 'utf8').replaceAll('\r\n', '\n')
    // eslint-disable-next-line sonarjs/no-os-command-from-path -- developer toolchain binary resolved from PATH
    const expected = execFileSync('moonfmt', [filePath], { encoding: 'utf8' }).replaceAll('\r\n', '\n')
    if (actual !== expected) {
      console.error(`Unformatted MoonBit file: ${filePath}`)
      failed = true
    }
  }
}

if (failed)
  process.exit(1)
