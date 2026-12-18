import { execFileSync } from 'node:child_process'
import process from 'node:process'

const files = process.argv.slice(2).filter(f => f.endsWith('.mbt') && !f.endsWith('.gen.mbt'))

for (const filePath of files) {
  // eslint-disable-next-line sonarjs/no-os-command-from-path -- developer toolchain binary resolved from PATH
  execFileSync('moonfmt', ['-w', filePath], { stdio: 'inherit' })
}
