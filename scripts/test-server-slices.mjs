import { execFileSync } from 'node:child_process'
import { existsSync, readdirSync } from 'node:fs'
import { join } from 'node:path'

const slicesRoot = 'apps/admin-server'
const sliceDirs = readdirSync(slicesRoot, { withFileTypes: true })
  .filter(d => d.isDirectory() && d.name !== 'cmd')
  .map(d => join(slicesRoot, d.name).replaceAll('\\', '/'))
  .filter(dir => existsSync(join(dir, 'moon.pkg')) && readdirSync(dir).some(f => f.endsWith('_test.mbt')))
  .sort()

if (sliceDirs.length === 0) {
  console.error('No MoonBit slice test packages discovered under apps/admin-server')
  throw new Error('No slice tests found')
}

console.log(`Running slice tests for (${sliceDirs.length}): ${sliceDirs.join(', ')}`)

for (const target of ['native', 'js']) {
  // eslint-disable-next-line sonarjs/no-os-command-from-path -- developer toolchain binary resolved from PATH
  execFileSync('moon', [
    'test',
    ...sliceDirs,
    '--target',
    target,
    '--deny-warn',
  ], { stdio: 'inherit' })
}
