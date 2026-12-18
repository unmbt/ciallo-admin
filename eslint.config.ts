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
}, {
  // 前端规范（对齐 demo 工程 docs/前端规范.md）：弹窗/抽屉、自动引入、工具出口与按钮红线
  files: ['apps/admin-pc/**/*.{ts,tsx,vue}'],
  ignores: [
    'apps/**/tests/**',
    'apps/**/src/types/*.d.ts',
    'apps/**/src/components/common-modal/**',
    'apps/**/src/components/detail-drawer/**',
  ],
  rules: {
    // 禁用弹窗基座自绘与状态 Tag：弹窗/抽屉一律走 CommonModal / DataTable 内置弹窗 / DetailDrawer
    'vue/no-restricted-html-elements': [
      'error',
      { element: 'NModal', message: '严禁手写 NModal，请使用 CommonModal / DataTable 内置弹窗（doOpen）/ useModal()。' },
      { element: 'n-modal', message: '严禁手写 n-modal，请使用 CommonModal / DataTable 内置弹窗（doOpen）/ useModal()。' },
      { element: 'NDrawer', message: '严禁手写 NDrawer，请使用 DetailDrawer / DataTable 内置抽屉（doOpenDetail）。' },
      { element: 'n-drawer', message: '严禁手写 n-drawer，请使用 DetailDrawer / DataTable 内置抽屉（doOpenDetail）。' },
      { element: 'NTag', message: '严禁 NTag，请用语义文字色 text-success / text-error / text-warning / text-text-3。' },
      { element: 'n-tag', message: '严禁 n-tag，请用语义文字色 text-success / text-error / text-warning / text-text-3。' },
    ],
    // 严禁显式导入已自动引入的 Vue API、Naive UI 组件/composable 及 deep utils/hooks 路径
    'ts/no-restricted-imports': [
      'error',
      {
        paths: [
          {
            name: 'vue',
            importNames: [
              'ref',
              'computed',
              'watch',
              'watchEffect',
              'reactive',
              'toRefs',
              'onMounted',
              'onUpdated',
              'onUnmounted',
              'onBeforeMount',
              'onBeforeUnmount',
              'nextTick',
              'h',
              'inject',
              'provide',
              'useAttrs',
              'useSlots',
            ],
            message: 'Vue 运行时 API 已通过 unplugin-auto-import 自动引入，严禁显式 import；类型请使用 import type。',
            allowTypeImports: true,
          },
          {
            name: 'vue-router',
            importNames: ['useRoute', 'useRouter'],
            message: 'vue-router API 已通过 unplugin-auto-import 自动引入，严禁显式 import；类型请使用 import type。',
            allowTypeImports: true,
          },
          {
            name: 'naive-ui',
            importNames: [
              'useMessage',
              'useDialog',
              'useNotification',
              'useLoadingBar',
              'NButton',
              'NInput',
              'NSelect',
              'NModal',
              'NDrawer',
              'NDataTable',
              'NCard',
              'NForm',
              'NFormItem',
            ],
            message: 'Naive UI 组件与 composables 已自动引入，严禁显式 import；类型请使用 import type。',
            allowTypeImports: true,
          },
        ],
        patterns: [
          {
            group: ['@/utils/*', '!@/utils'],
            message: '严禁走 @/utils/* 深层子路径，统一从 @/utils 导出入口引入。',
          },
          {
            group: ['@/hooks/*', '!@/hooks'],
            message: '严禁走 @/hooks/* 深层子路径，统一从 @/hooks 导出入口引入。',
          },
        ],
      },
    ],
    // AST 语法与属性硬约束
    'vue/no-restricted-syntax': [
      'error',
      {
        selector: 'VElement[name=\'n-button\'] > VAttribute[directive=false][key.name=\'size\'][value.value=\'tiny\']',
        message: '视觉红线：按钮最小为 small，严禁使用 tiny。',
      },
      {
        selector: 'VElement[name=\'n-button\'] > VAttribute[directive=false][key.name=\'secondary\']',
        message: '规范红线：按钮严禁使用 secondary 样式。',
      },
      {
        selector: 'VElement[name=\'n-button\'] > VAttribute[directive=false][key.name=\'type\'][value.value=\'default\']',
        message: '次要/取消按钮使用默认样式即可，严禁显式书写 type="default"。',
      },
    ],
  },
}, {
  // 页面端（pages）禁止裸写 n-data-table / n-pagination，请使用 DataTable 公共组件
  files: ['apps/admin-pc/src/pages/**/*.{vue,tsx}'],
  rules: {
    'vue/no-restricted-html-elements': [
      'error',
      { element: 'NModal', message: '严禁手写 NModal，请使用 DataTable 内置弹窗（doOpen）或 CommonModal。' },
      { element: 'n-modal', message: '严禁手写 n-modal，请使用 DataTable 内置弹窗（doOpen）或 CommonModal。' },
      { element: 'NDrawer', message: '严禁手写 NDrawer，请使用 DataTable 内置抽屉（doOpenDetail）或 DetailDrawer。' },
      { element: 'n-drawer', message: '严禁手写 n-drawer，请使用 DataTable 内置抽屉（doOpenDetail）或 DetailDrawer。' },
      { element: 'NTag', message: '严禁 NTag，请用语义文字色 text-success / text-error / text-warning / text-text-3。' },
      { element: 'n-tag', message: '严禁 n-tag，请用语义文字色 text-success / text-error / text-warning / text-text-3。' },
      { element: 'n-data-table', message: '页面端严禁直接裸写 n-data-table，请使用 DataTable 公共组件。' },
      { element: 'NDataTable', message: '页面端严禁直接裸写 NDataTable，请使用 DataTable 公共组件。' },
      { element: 'n-pagination', message: '页面端严禁直接裸写 n-pagination，请使用 DataTable 托管分页。' },
      { element: 'NPagination', message: '页面端严禁直接裸写 NPagination，请使用 DataTable 托管分页。' },
    ],
  },
}, {
  files: ['apps/**/*.{ts,tsx,vue}'],
  ignores: ['apps/**/tests/**', 'apps/**/src/types/*.d.ts'],
  rules: {
    'no-restricted-syntax': [
      'error',
      { selector: 'CallExpression[callee.name=\'useStore\']', message: '禁止 useStore(\'xxx\')，请直接使用 useXxxStore()，解构响应式状态用 storeToRefs。' },
    ],
  },
}, {
  // 严禁在页面与组件中内联 locale === 'zh-CN' / 'en-US' 文案判断，所有文案统一收归 src/locales/
  files: ['apps/admin-pc/src/{pages,components}/**/*.{ts,tsx,vue}'],
  rules: {
    'no-restricted-syntax': [
      'error',
      {
        selector: 'BinaryExpression[operator=/^[=!]==?$/][right.value=/^(zh-CN|en-US)$/]',
        message: '严禁在业务页面/组件中内联判断 zh-CN / en-US 文案，请将文案收归 apps/admin-pc/src/locales/ 并使用 t(\'...\')。',
      },
    ],
  },
})
