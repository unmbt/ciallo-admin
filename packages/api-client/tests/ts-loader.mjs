import { existsSync, statSync } from 'node:fs'
import { registerHooks } from 'node:module'
import { fileURLToPath, pathToFileURL } from 'node:url'
import { dirname, resolve } from 'node:path'

registerHooks({
  resolve(specifier, context, nextResolve) {
    if (
      (specifier.startsWith('./') || specifier.startsWith('../'))
      && context.parentURL
    ) {
      const parentDir = dirname(fileURLToPath(context.parentURL))
      const base = resolve(parentDir, specifier)
      if (!existsSync(base) || !statSync(base).isFile()) {
        for (const candidate of [
          `${base}.ts`,
          resolve(base, 'index.ts'),
        ]) {
          if (existsSync(candidate) && statSync(candidate).isFile()) {
            return {
              url: pathToFileURL(candidate).href,
              shortCircuit: true,
            }
          }
        }
      }
    }
    return nextResolve(specifier, context)
  },
})
