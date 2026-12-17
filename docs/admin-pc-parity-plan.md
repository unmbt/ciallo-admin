# `apps/admin-pc` Parity & Upgrade Plan (vs `demo-starter` + `vue-i18n`)

> **Scope**: Upgrade `e:\project\moonbit\unmbt\ciallo-admin` workspace dependencies/catalogs, `apps/admin-pc` shell/layout/components/theme/i18n/dashboard/tests, and root lint/test tooling by **directly porting and reusing the original implementation** from `E:\project\zjzt\demo-starter\apps\admin-pc` (`src/layouts/**`, `src/theme/**`, `src/store/**`, `src/styles/**`, `src/components/**`) rather than re-inventing them, while **retaining `@ciallo-admin/api-client` (generated Eden TypeScript SDK, zero `any`, zero hand-written API DTOs) instead of `alova`** and **adding `vue-i18n` with Chinese (`zh-CN`, default) and English (`en-US`) ONLY**.

---

## 1. Exact `pnpm-workspace.yaml` & Package Manifest Upgrade Plan

### 1.1 Peer-Compatibility Verification Summary

Verified against pnpm `12.16.1` and live npm registry peer manifests:

| Package | Target Version (`demo-starter` aligned) | Peer Compatibility Check | Notes |
| :--- | :--- | :--- | :--- |
| `vue` | `^3.6.0-rc.14` | Root | Matches `demo-starter` |
| `vue-i18n` | **`^11.5.2`** (NEW) | `vue: ^3.0.0` | Composition API `legacy: false`, 100% compatible with Vue 3.5/3.6 |
| `vue-router` | `^5.4.0` | `vue: ^3.5.34 \|\| ^4.0.0`, `vite: ^7.3 \|\| ^8.0`, `pinia: ^3.0.4 \|\| ^4.0.2` | Keep programmatic dynamic RBAC routes (`viewRegistry.ts`), omit `vite-plugin-vue-layouts` |
| `pinia` | `^4.1.0` | `vue: ^3.5.11`, `typescript: >=5.6.0` | Matches `demo-starter` |
| `pinia-plugin-persistedstate` | `^4.7.1` | `pinia: >=3.0.0` | Persists theme, locale, auth, tabs cleanly |
| `naive-ui` | `2.44.1` | `vue: ^3.0.0` | Pinned exact version matching `demo-starter` |
| `vant` | `^4.10.2` | `vue: ^3.0.0` | Keeps `apps/admin-h5` aligned |
| `vite` | `^8.3.6` | Node `>=22` | Matches `demo-starter` (`@vitejs/plugin-vue: ^6.0.10`, `@vitejs/plugin-vue-jsx: ^5.1.6`) |
| `vitest` + `@vue/test-utils` + `jsdom` | `^5.1.0` / `^2.5.1` / `^31.0.0` | Vite 8 + Vue 3.6 compatible | Full component & logic unit testing in `apps/admin-pc/tests/` |
| `vue-tsc` + `@vue/tsconfig` + `typescript` | `^3.3.14` / `^0.9.1` / `<7` | Vue 3.6 compatible | Matches `demo-starter` |
| `unocss` + `@unocss/eslint-plugin` | `^66.12.0` | Vite 8 compatible | Enables `presetIcons` + `themeVars` + `transformerDirectives` + `transformerVariantGroup` |
| `unplugin-auto-import` / `unplugin-vue-components` / `unplugin-icons` | `^21.1.0` / `^32.1.0` / `^24.0.0` | Vite 8 compatible | Auto-imports Vue/Router/VueI18n/Naive UI/Icons/Local Components |
| `@iconify/vue` + `@iconify-json/{tabler,line-md,carbon}` + `@iconify/utils` | `^5.0.5` / `^1.2.43` / `^1.2.16` / `^1.2.29` / `^3.1.7` | Runtime-free icon sets | Eliminates hardcoded SVG fallback table; supports full 5,000+ Tabler icons & `IconPicker` |
| `@embedpdf/snippet` + `@embedpdf/vue-pdf-viewer` | `^2.15.1` | `vue: >=3.0.0` | Offline-safe WASM PDFium viewer (no CDN fallback) |
| `@js-preview/docx` + `@js-preview/excel` | `^1.6.4` / `^1.7.14` | Standalone browser | In-browser DOCX & XLSX preview in `FilePreviewModal` |
| `echarts` | `^6.1.0` | Standalone | Real interactive charts in `DashboardView.vue` |
| `exceljs` | `^4.4.0` | Standalone | True `.xlsx` export utility in `@/utils/excel.ts` |
| `colord` + `defu` + `nprogress` + `nanoid` + `dayjs` + `crypto-js` | `^2.10.0` / `^6.1.7` / `^0.2.0` / `^6.0.2` / `^1.11.23` / `^4.2.0` | Zero conflicts | Palette generation, theme merging, route progress bar, IDs, dates |
| **Intentionally Excluded** | `alova`, `vite-plugin-vue-layouts`, `amap`, `zj-fe-script` | — | Replaced by `@ciallo-admin/api-client` (Eden TS) and dynamic RBAC router (`viewRegistry.ts`) |

### 1.2 Target `pnpm-workspace.yaml`

```yaml
shellEmulator: true

packages:
  - 'apps/*'
  - 'packages/*'

allowBuilds:
  esbuild: true
  '@parcel/watcher': true
  core-js: true
  unrs-resolver: true

catalogs:
  build:
    '@embedpdf/snippet': ^2.15.1
    '@embedpdf/vue-pdf-viewer': ^2.15.1
    '@iconify/vue': ^5.0.5
    '@js-preview/docx': ^1.6.4
    '@js-preview/excel': ^1.7.14
    '@vueuse/core': ^15.0.0
    colord: ^2.10.0
    crypto-js: ^4.2.0
    defu: ^6.1.7
    echarts: ^6.1.0
    exceljs: ^4.4.0
    naive-ui: 2.44.1
    nanoid: ^6.0.2
    nprogress: ^0.2.0
    pinia: ^4.1.0
    pinia-plugin-persistedstate: ^4.7.1
    vant: ^4.10.2
    vue: ^3.6.0-rc.14
    vue-i18n: ^11.5.2
    vue-router: ^5.4.0
  dev:
    '@iconify-json/carbon': ^1.2.29
    '@iconify-json/line-md': ^1.2.16
    '@iconify-json/tabler': ^1.2.43
    '@iconify/utils': ^3.1.7
    '@types/crypto-js': ^4.2.2
    '@types/node': ^26.6.6
    '@types/nprogress': ^0.2.3
    '@unocss/eslint-plugin': ^66.12.0
    '@vitejs/plugin-vue': ^6.0.10
    '@vitejs/plugin-vue-jsx': ^5.1.6
    '@vue/test-utils': ^2.5.1
    '@vue/tsconfig': ^0.9.1
    dayjs: ^1.11.23
    jsdom: ^31.0.0
    sass-embedded: ^1.108.0
    typescript: <7
    unocss: ^66.12.0
    unplugin-auto-import: ^21.1.0
    unplugin-icons: ^24.0.0
    unplugin-vue-components: ^32.1.0
    vite: ^8.3.6
    vite-plugin-vue-devtools: ^8.2.1
    vitest: ^5.1.0
    vue-tsc: ^3.3.14
```

*(Note: If pnpm 12's `minimumReleaseAge` policy blocks any newly published package during `pnpm install`, add only the specific blocked package versions to `minimumReleaseAgeExclude` matching `demo-starter`.)*

### 1.3 Root `package.json` & `apps/admin-pc/package.json` Updates

- **Root `package.json`**:
  - Add `devDependencies`: `@antfu/eslint-config: ^10.0.0`, `eslint: ^10.14.0`, `eslint-plugin-format: ^2.0.1`, `eslint-plugin-import-x: ^4.17.1`, `eslint-plugin-sonarjs: ^4.2.2`.
  - Add scripts: `"lint:web": "eslint --cache ."`, `"lint:web:fix": "eslint --fix --cache ."`, `"test:pc": "pnpm --filter @admin/pc test"`, and include `@admin/pc` in `"test:web"`.
  - Add root `eslint.config.ts` aligned with `demo-starter` (`@antfu/eslint-config`, `ts/no-explicit-any: error`, `unocss`, `sonarjs`, `import-x/order`, ignoring `packages/api-client/src/generated/**`, `**/*.gen.mbt`, `apps/admin-pc/src/types/{auto-imports,components}.d.ts`).
- **`apps/admin-pc/package.json`**:
  - `dependencies`: `@ciallo-admin/api-client`, `@web/common`, `@embedpdf/snippet`, `@embedpdf/vue-pdf-viewer`, `@iconify/vue`, `@js-preview/docx`, `@js-preview/excel`, `@vueuse/core`, `colord`, `defu`, `echarts`, `exceljs`, `naive-ui`, `nanoid`, `nprogress`, `pinia`, `pinia-plugin-persistedstate`, `vue`, `vue-i18n`, `vue-router`.
  - `devDependencies`: `@iconify-json/line-md`, `@iconify-json/tabler`, `@iconify-json/carbon`, `@iconify/utils`, `@types/node`, `@types/nprogress`, `@unocss/eslint-plugin`, `@vitejs/plugin-vue`, `@vitejs/plugin-vue-jsx`, `@vue/test-utils`, `@vue/tsconfig`, `dayjs`, `jsdom`, `sass-embedded`, `typescript`, `unocss`, `unplugin-auto-import`, `unplugin-icons`, `unplugin-vue-components`, `vite`, `vite-plugin-vue-devtools`, `vitest`, `vue-tsc`.
  - `scripts`: add `"test": "vitest run"`, `"test:watch": "vitest"`.

---

## 2. Root-Cause Diagnosis: `AdminLayout.vue` Bottom Whitespace & Background Mismatch Bug

### 2.1 Root Cause

In the current `apps/admin-pc/src/layouts/AdminLayout.vue` (lines 273 & 396–406):

```html
<NLayout class="wh-full flex flex-col">
  <NLayoutHeader bordered class="h-56px ... shrink-0">...</NLayoutHeader>
  <div class="h-40px ... shrink-0"><!-- Multi-tab bar --></div>
  <NLayoutContent
    :native-scrollbar="false"
    content-style="padding: 16px; min-height: 100%;"
    class="flex-1 bg-[var(--ca-bg-page)]"
  >
    ...
  </NLayoutContent>
</NLayout>
```

1. **Broken Flex Parent Chain inside `<NLayout>`**: Naive UI's `<NLayout>` renders an internal wrapper `<div class="n-layout-scroll-container">` whose default `display` is **`block`**, NOT `flex`. Putting `flex flex-col` on the outer `<NLayout>` only makes `.n-layout-scroll-container` its single flex child; inside `.n-layout-scroll-container`, `NLayoutHeader`, the tab bar, and `NLayoutContent` lay out as ordinary **block** boxes. Therefore `class="flex-1"` on `<NLayoutContent>` has **zero effect**.
2. **White Canvas Exposure Below Short Content**: Because `<NLayoutContent>` only grows to the height of its current route content (e.g., 450–600px on Dashboard or empty tables), the remaining vertical viewport below `<NLayoutContent>` reveals the outer `<NLayout>` background (`var(--n-color)` = **`#ffffff`** in light mode), while `<NLayoutContent>` paints `var(--ca-bg-page)` (`#f5f7fb` gray). This creates the exact jarring white block below the content card!
3. **Nested Scrollbar Background Override**: `<NLayoutContent :native-scrollbar="false">` also wraps children in `.n-scrollbar-container`, which inherits Naive UI's white `--n-color` unless overridden globally in `themeOverrides.Layout.color` / `bodyColor`.

### 2.2 Exact Fix: Direct Port of `demo-starter/apps/admin-pc/src/layouts/default.vue`

**Do NOT reinvent the layout.** Directly port `E:\project\zjzt\demo-starter\apps\admin-pc\src\layouts\default.vue` (along with `src/layouts/blank.vue` and `src/layouts/components/{breadcrumb,menu-search}/**`), which already uses the deterministic full-viewport Flexbox shell (`h-screen w-screen flex overflow-hidden bg-layout`):
- Left `<aside class="z-20 h-full flex shrink-0 flex-col select-none border-r border-line bg-container transition-all duration-300">` (Logo + `flex-1 overflow-y-auto` `<NMenu accordion />` + Sider footer collapse trigger)
- Right `<div class="h-full min-w-0 flex flex-1 flex-col overflow-hidden bg-layout">`:
  - `<header class="z-10 h-16 flex shrink-0 items-center justify-between border-b border-line bg-container px-6">` (Collapse toggle, ported `AppBreadcrumb`, ported `MenuSearch` trigger [Double-Shift + `Ctrl/Cmd+K`], **`vue-i18n` `zh-CN`/`en-US` switcher**, Fullscreen toggle, Theme/Settings Drawer trigger, Notifications popover, User role badge & dropdown)
  - Optional Multi-Tab bar (`shrink-0 border-b border-line bg-container`) with right-click context menu & `KeepAlive` keyed by `auth.revision`
  - `<main class="min-h-0 flex-1 overflow-y-auto bg-layout p-6">` — direct `flex-1` child so `bg-layout` (`#f4f6f9` light / `#101014` dark) **always stretches to 100% of the viewport height with zero white gap below short pages**!

**Direct Port List from `E:\project\zjzt\demo-starter\apps\admin-pc\src\`** (adapt imports to `@ciallo-admin/api-client` & `vue-i18n` only):
- `src/layouts/{default.vue,blank.vue}` + `src/layouts/components/{breadcrumb,menu-search}/**`
- `src/theme/{vars,settings}.ts` + `src/store/{index,plugins}/**` + `src/store/modules/theme/{index,shared}.ts` *(note: populate true dark RGB tokens in `themeSettings.tokens.dark`—`#101014` layout, `#18181c` container, `#f3f4f6` text-1, `#2d2d34` line—so dark mode works cleanly!)*
- `src/styles/{index.ts,css/*,scss/*}`
- `src/components/{app-provider.vue,common-modal/**,detail-drawer/**,data-table/**,dynamic-icon/**,icon-picker/**,metric-card/**,page-header/**,status-radio-card/**,search-panel/**,exception-base.vue,view-tabs/**,upload-picker/preview/{PdfPreview,DocumentFilePreview}.vue}`
- `src/hooks/{use-docx-preview,use-excel-preview,use-preview-zoom}.ts` and `src/utils/{color,excel,reference-tree}.ts`

---

## 3. Architecture & Feature Parity Audit (`demo-starter` vs `ciallo-admin`)

| Area | `demo-starter/apps/admin-pc` | Current `ciallo-admin/apps/admin-pc` | Parity Action |
| :--- | :--- | :--- | :--- |
| **Build & Tooling** | Vite 8, `@vitejs/plugin-vue` + `vue-jsx`, `unocss` (`presetWind3` + `presetIcons` + `presetTypography` + `transformerDirectives` + `transformerVariantGroup`), `unplugin-auto-import`, `unplugin-vue-components` (`NaiveUiResolver` + `IconsResolver`), `unplugin-icons`, `sass-embedded`, `vite-plugin-vue-devtools`, `vitest` + `jsdom` + `@vue/test-utils` | Bare Vite 6 + `@vitejs/plugin-vue` + basic UnoCSS; no JSX, no `unplugin-*`, no `vitest`, no `eslint` | Upgrade `vite.config.ts`, `uno.config.ts`, add `vitest.config.ts`, root `eslint.config.ts`, `src/types/{auto-imports,components}.d.ts` |
| **Design Tokens & Theme Engine** | `src/theme/{vars,settings}.ts` + `src/store/modules/theme/{index,shared}.ts` (`colord` 11-step palette 50..950, `defu`, CSS vars `--primary-color`, `--layout-bg-color`, `--container-bg-color`, `--text-1..4`, `--line-color`, `--divider-color`, `--fill-color`, light/dark/auto OS scheme, grayscale, colorWeakness, watermark, theme radius, persisted via `pinia-plugin-persistedstate`) | Minimal 12 CSS vars in `main.css`; only light/dark toggle; hardcoded `#2563eb`; no color presets, no settings drawer, no watermark | Port `src/theme/{vars,settings,color}.ts` + `useThemeStore` (persisted via `pinia-plugin-persistedstate`) + **`ThemeDrawer.vue`** (theme scheme Light/Dark/Auto, 8 color presets + custom picker, border radius, grayscale/color-weakness, watermark toggle, page animation mode, reset defaults) |
| **Internationalization (`vue-i18n`)** | Chinese-only hardcoded strings (`zhCN`/`dateZhCN`) | English-only hardcoded strings (no Naive UI locale passed!) | **NEW**: Full `vue-i18n` (`legacy: false`, default `zh-CN`, live switch to `en-US`, persisted via `useAppStore`), synced with Naive UI `:locale` (`zhCN` / `enUS`) & `:date-locale` (`dateZhCN` / `dateEnUS`), `dayjs` locale, `<html lang>`, document title, and **`resolveMenuLabel()`** so all seeded menus render in Chinese by default and switch live to English! |
| **Layout Shell & Header Tools** | Semantic `h-screen w-screen flex` layout; Sider footer collapse; `AppBreadcrumb`; **Menu Search modal (`MenuSearch.vue`, Double-Shift + Ctrl/Cmd+K)**; **Fullscreen toggle**; Notifications popover; User role badge & dropdown; `KeepAlive` keyed by `auth.revision` | `<NLayout>` (causes bottom white gap!); no Menu Search; no Fullscreen; no Theme Drawer; no Locale switcher; no KeepAlive; no tab right-click context menu | Upgrade `AdminLayout.vue` to full-viewport semantic flex shell + **MenuSearch (`Ctrl+K` / `⌘K` / Double-Shift)** + **Language Switcher (`中文 / EN`)** + **Fullscreen (`@vueuse/core` `useFullscreen`)** + **Theme Settings Drawer trigger** + **Multi-Tab right-click context menu** (Reload, Close, Close Left, Close Right, Close Others, Close All) + `KeepAlive` + **NProgress** route progress bar |
| **Pinia Persistence** | `pinia-plugin-persistedstate` + `resetSetupStore` plugin | Manual `localStorage` calls | Install `pinia-plugin-persistedstate` + `resetSetupStore` in `src/stores/index.ts`; persist `theme`, `app` (locale, siderCollapsed), and `tabs` cleanly |
| **Dynamic Icons & Icon Picker** | `@iconify/vue` lazy-loading full `@iconify-json/tabler/icons.json` (`dynamic-icon/loader.ts`) + `IconPicker` component for Menu management | Hardcoded ~25-icon SVG dictionary (`DynamicIcon.vue`) | Upgrade `DynamicIcon.vue` to `@iconify/vue` + lazy `@iconify-json/tabler` loader (100% offline, zero CDN, all 5,000+ Tabler icons) + add **`IconPicker.vue`** (searchable icon selector wired into `MenuTreeView.vue`) |
| **Reusable Enterprise Components** | `CommonModal` (`doOpen` imperative modal), `DetailDrawer`, `DataTable` (integrated search + columns + density + refresh + pagination + Excel export), `PageHeader`, `MetricCard`, `StatusRadioCard`, `SearchPanel`, `ExceptionBase`, `GroupTree` / `ReferenceTree` utils, `UploadPicker` + **PDF (`@embedpdf/vue-pdf-viewer`) + DOCX (`@js-preview/docx`) + XLSX (`@js-preview/excel`)** previewers | `DataTable.vue`, `QueryBar.vue`, `DictTag.vue`, `RegionCascader.vue`, `FilePreviewModal.vue` (image/iframe-pdf/text/video only), `SafeAuthModal.vue`, `DynamicIcon.vue` | Keep backward-compatible props on existing `DataTable`/`QueryBar`/`DictTag`/`RegionCascader`/`SafeAuthModal` while adding: **`CommonModal.vue`**, **`DetailDrawer.vue`**, **`PageHeader.vue`**, **`MetricCard.vue`**, **`StatusRadioCard.vue`**, **`IconPicker.vue`**, **`MenuSearchModal.vue`**, **`ThemeDrawer.vue`**, **`ExceptionBase.vue`**, **upgraded `FilePreviewModal.vue`** (real `@embedpdf/vue-pdf-viewer` + `@js-preview/docx` + `@js-preview/excel` + zoom controls), and `src/utils/{color,excel,reference-tree}.ts` |
| **Dashboard (`DashboardView.vue`)** | Welcome hero + quick navigation cards + analytics charts (`echarts`) | Plain stat cards + tables; also `parseReadyzPayload` checks `obj.checks` instead of `ciallo-actuator`'s `obj.components` | Fix `/readyz` `components` parsing; upgrade `DashboardView.vue` with **ECharts 6** visualizations (Operation Log status/method trend chart + Scheduled Job status distribution chart, reactive dark/light theme & `useResizeObserver`), `MetricCard` KPIs, live `/readyz` health pills, and localized quick links |
| **13 Feature Views Localization & Polish** | Full Chinese enterprise UI following `design.md` (14px minimum text, `small` minimum buttons, clean spacing) | All 13 views fully functional against Eden TS, but English-only strings | Add full `zh-CN` & `en-US` `vue-i18n` translations across Login, Dashboard, Error pages, Layout, Shared Components, and all 13 Feature Views; adopt `IconPicker` in `MenuTreeView.vue` and `.xlsx` export helper where appropriate |
| **Automated Frontend Tests (`Vitest`)** | `apps/admin-pc/tests/*.test.ts` (18 test files covering layout, dynamic-icon, reference-tree, region-cascader, data-table, RBAC routes, etc.) | Zero tests in `apps/admin-pc` | Add `vitest.config.ts` + `apps/admin-pc/tests/` unit & component tests covering i18n switching + menu label resolution, `AdminLayout` / `MenuSearchModal`, `ThemeStore` CSS vars & dark mode, `DynamicIcon` loader, `reference-tree` utils, and `MetricCard`/`StatusRadioCard`/`CommonModal` |

---

## 4. `vue-i18n` Architecture (`zh-CN` & `en-US` Only) & Seeded Menu Localization

1. **Setup (`apps/admin-pc/src/locales/index.ts`)**:
   - Strictly **two locales only**: `'zh-CN'` (default) and `'en-US'` (`export type AppLocale = 'zh-CN' | 'en-US'`).
   - `createI18n({ legacy: false, locale: initialLocale, fallbackLocale: 'zh-CN', messages: { 'zh-CN': zhCN, 'en-US': enUS } })`
   - Default locale: `'zh-CN'` (reads persisted `appStore.locale`, falling back to `'zh-CN'`).
   - Reactive sync in `App.vue` / `useAppStore`:
     - Updates `i18n.global.locale.value`
     - Updates `document.documentElement.lang` (`zh-CN` / `en-US`)
     - Switches Naive UI `<NConfigProvider :locale="naiveLocale" :date-locale="naiveDateLocale">` (`zhCN`/`dateZhCN` ↔ `enUS`/`dateEnUS`)
     - Updates `document.title` for the current route.
2. **Seeded Menu Label Localization (`apps/admin-pc/src/locales/menu.ts`)**:
   - Maps all 17 seeded `sys_menu.route_path` entries to `menu.*` i18n keys (`zh-CN` / `en-US`):
     - `/home` → 首页工作台 / Dashboard
     - `/system` → 系统管理 / System
     - `/system/user` → 用户管理 / Users
     - `/system/role` → 角色管理 / Roles
     - `/system/menu` → 菜单管理 / Menus
     - `/system/dict` → 字典管理 / Dictionaries
     - `/system/region` → 行政区划 / Regions
     - `/system/file` → 文件存储 / Files & Storage
     - `/system/log-center` → 日志中心 / Log Center
     - `/system/log-center/login` → 登录日志 / Login Logs
     - `/system/log-center/operation` → 操作日志 / Operation Logs
     - `/system/log-center/action` → 行为日志 / Action Logs
     - `/system/job` → 定时任务 / Scheduled Jobs
     - `/service-center` → 服务中心 / Service Center
     - `/service-center/services` → 代理服务 / Proxy Services
     - `/service-center/endpoints` → 代理接口 / Proxy Endpoints
     - `/service-center/structures` → 响应结构 / Response Structures
   - Custom menus created at runtime automatically fall back to `item.label` (no DB migration or backend change needed, 100% compatible with existing MySQL seed data!).
3. **Structured Locale Modules (`apps/admin-pc/src/locales/{zh-CN,en-US}/`)**:
   - `common.ts` (actions, status labels, pagination, table toolbar, messages, time)
   - `layout.ts` (header, sider, tabs, menu search, theme drawer, profile, safe auth, errors)
   - `menu.ts` (all seeded route titles)
   - `auth.ts` (login page)
   - `dashboard.ts` (dashboard KPIs, charts, health checks)
   - `system.ts` (user, role, menu, dict, region, file, logs, job, service-center)

---

## 5. Recommended Disjoint Parallel Implementation Slices

To prevent file collisions, execute in **2 short waves** (Step P0 first so all workers share the upgraded dependencies and i18n/theme foundation, then P1–P4 in parallel, followed by P5 verification):

### Step P0 — Workspace Dependencies, Tooling & Foundation (Single Owner, ~5 min)
- **Owned Files**:
  - `pnpm-workspace.yaml`
  - `package.json` (root) + `eslint.config.ts` (root)
  - `apps/admin-pc/{package.json,vite.config.ts,uno.config.ts,vitest.config.ts,tsconfig.json,index.html}`
  - Run `pnpm install` and verify `@admin/pc` & `@admin/h5` resolve cleanly.

### Wave P — 4 Disjoint Parallel Workers (Zero Overlapping Files!)

| Slice | Suggested Worker | Exclusive Owned Files (`apps/admin-pc/src/**`) | Key Deliverables |
| :--- | :--- | :--- | :--- |
| **Slice P1: Ported Layout Shell, Theme Engine, `vue-i18n` (`zh-CN`/`en-US`), Stores & Router** | `web-shared-dev` | `src/main.ts`, `src/App.vue`, `src/env.d.ts`, `src/styles/**`, `src/theme/**`, `src/locales/**`, `src/stores/**`, `src/router/**`, `src/layouts/**`, `src/api/**`, `src/views/login/**`, `src/views/error/**` | • **Directly port** `demo-starter`'s `src/layouts/{default,blank}.vue`, `src/layouts/components/{breadcrumb,menu-search}/**`, `src/theme/{vars,settings}.ts`, `src/store/modules/theme/**`, `src/styles/**` (with proper dark-mode tokens + `ThemeDrawer.vue` + multi-tab bar & context menu)<br>• **Fixes bottom whitespace bug** via `demo-starter`'s `h-screen w-screen flex` + `main.flex-1.bg-layout` shell<br>• Wire `vue-i18n` (**`zh-CN` default + `en-US` only**) synced with Naive UI `zhCN`/`enUS`, header language switcher, `resolveMenuLabel`, NProgress, `KeepAlive`, Fullscreen, Double-Shift + `Ctrl/Cmd+K` Menu Search<br>• Localize `LoginView.vue`, `ForbiddenView.vue`, `NotFoundView.vue` |
| **Slice P2: Ported Enterprise Shared Components & Document Previewers** | `queue-dev` | `src/components/**`, `src/utils/**`, `src/hooks/**` | • **Directly port** `demo-starter`'s `dynamic-icon` (`@iconify/vue` + lazy `@iconify-json/tabler`), `icon-picker`, `common-modal`, `detail-drawer`, `page-header`, `metric-card`, `status-radio-card`, `exception-base`, `PdfPreview` (`@embedpdf/vue-pdf-viewer`), `DocumentFilePreview` (`@js-preview/docx` + `@js-preview/excel`), `use-{docx,excel}-preview`/`use-preview-zoom`, and `src/utils/{color,excel,reference-tree}.ts`<br>• Keep backward-compatible wrappers/exports for existing `DataTable.vue`, `QueryBar.vue`, `DictTag.vue`, `RegionCascader.vue`, `SafeAuthModal.vue`, `FilePreviewModal.vue` (upgraded with PDF/DOCX/XLSX previewers + i18n labels) |
| **Slice P3: ECharts Dashboard + RBAC, Dict & Region Views i18n/Polish** | `resilience-config-dev` | `src/views/dashboard/**`, `src/views/system/user/**`, `src/views/system/role/**`, `src/views/system/menu/**`, `src/views/system/dict/**`, `src/views/system/region/**` | • Upgrade `DashboardView.vue` with **ECharts 6** charts (dark/light reactive + resize observer), `MetricCard`, fix `/readyz` `components` parsing, localized quick links<br>• Wire `vue-i18n` (`zh-CN` / `en-US`) across User, Role, Menu (add `IconPicker`!), Dict, and Region views; enforce 14px min font & `small` min button sizing |
| **Slice P4: File, Log Center, Job & Service Center Views i18n/Polish + Vitest Suite** | `security-dev` | `src/views/system/file/**`, `src/views/system/log-center/**`, `src/views/system/job/**`, `src/views/service-center/**`, `apps/admin-pc/tests/**` | • Wire `vue-i18n` (`zh-CN` / `en-US`) across File, LoginLog, OpLog, ActionLog, Job, Service, Endpoint, and Structure views; enforce 14px min font & `small` min button sizing<br>• Build `apps/admin-pc/tests/` Vitest suite (`i18n.test.ts`, `theme.test.ts`, `dynamic-icon.test.ts`, `reference-tree.test.ts`, `menu-search.test.ts`, `layout-shell.test.ts`) |

*(Note: Place `MenuSearchModal.vue` and `ThemeDrawer.vue` inside `src/layouts/components/` owned by P1, and keep `src/locales/**` owned by P1 with a complete pre-agreed key schema exported in P1 so P2/P3/P4 can either wait ~2 min for P1's `src/locales/` OR P0 includes the initial `src/locales/{zh-CN,en-US}` key files! **Recommendation**: Include the complete `src/locales/**` dictionary files + `src/theme/vars.ts` in Step P0 so P1, P2, P3, and P4 can ALL run 100% in parallel with zero waiting!)*

### Step P5 — Final Verification Gate (`ciallo-verifier`)
1. `pnpm install --frozen-lockfile` (or clean lockfile check)
2. `pnpm typecheck` (`@ciallo-admin/api-client`, `@web/common`, `@admin/pc`, `@admin/h5` — 0 errors)
3. `pnpm lint:web` (0 errors)
4. `pnpm test:web` (`@ciallo-admin/api-client` + `@web/common` + `@admin/pc` Vitest — 100% pass)
5. `pnpm build:web` (`@admin/pc` + `@admin/h5` production Vite builds — 0 errors)
6. Live browser/DOM verification against live `admin-server` (port 8080): confirm Chinese default UI, live `zh-CN` ↔ `en-US` switch, Ctrl+K / Double-Shift Menu Search, Theme Drawer dark/light/color switch, Fullscreen toggle, and **zero bottom whitespace below short pages**.
