import antfu from '@antfu/eslint-config'
import { importX } from 'eslint-plugin-import-x'
import sonarjs from 'eslint-plugin-sonarjs'

export default antfu({
  type: 'app',
  typescript: true,
  vue: true,
  unocss: false,
  ignores: [
    '_build/**',
    'build/**',
    'dist/**',
    'node_modules/**',
    'public/**',
    '**/*.mbt',
    '**/*.mbti',
    '**/*.sql',
    'apps/admin-server/**',
    'apps/job-server/**',
    'packages/server-common/**',
    'packages/api-client/src/generated/**',
    'apps/admin-pc/src/types/auto-imports.d.ts',
    'apps/admin-pc/src/types/components.d.ts',
    'apps/admin-pc/src/types/typed-router.d.ts',
    'docs/**',
    '*.md',
  ],
  stylistic: {
    indent: 2,
    quotes: 'single',
    semi: false,
  },
  plugins: {
    'import-x': importX,
  },
  rules: {
    'ts/no-explicit-any': 'error',
    'ts/ban-ts-comment': [
      'error',
      {
        'ts-ignore': true,
        'ts-nocheck': true,
        'ts-expect-error': 'allow-with-description',
      },
    ],
    'perfectionist/sort-imports': 'off',
    'node/prefer-global/process': 'off',
  },
}, sonarjs.configs.recommended, {
  rules: {
    'sonarjs/todo-tag': 'warn',
    'sonarjs/pseudo-random': 'warn',
    'sonarjs/no-hardcoded-passwords': 'off',
    'sonarjs/cognitive-complexity': 'off',
    'sonarjs/no-nested-conditional': 'off',
  },
}, {
  files: ['package.json', 'apps/*/package.json', 'packages/*/package.json'],
  rules: {
    'pnpm/json-enforce-catalog': 'off',
  },
}, {
  files: ['packages/*/tests/**/*.test.ts'],
  rules: {
    'test/no-import-node-test': 'off',
  },
}, {
  files: ['apps/**/*.{ts,tsx,vue}'],
  ignores: ['apps/**/tests/**', 'apps/**/src/types/*.d.ts'],
  rules: {
    'vue/component-api-style': [
      'error',
      ['script-setup'],
    ],
    'vue/block-lang': [
      'error',
      {
        script: {
          lang: ['ts', 'tsx'],
        },
      },
    ],
  },
})
