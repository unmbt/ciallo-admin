# `apps/admin-h5` 设计说明

## 1. 技术栈与现状

- **框架**：Vue 3 + TypeScript + Vite + UnoCSS + Vant 4 + Pinia + Vue Router。
- **公共弹窗组件**：已封装 `src/components/CommonPopup.vue` 与 `src/components/CommonDialog.vue` 统一收口 `van-popup` / `van-dialog`（`SafeAuthDialog.vue` 与业务页面均已接入）。
- **目录约定**：
  - 页面统一位于 `src/pages/`（ESLint 对 `pages/` 中裸写 `van-popup` / `van-dialog` 报错）。
  - Store 统一位于 `src/store/`（与 `demo` 及 ESLint 规则对齐）。

## 2. 接口与复用

- 复用 `@ciallo-admin/api-client` 与 `@web/common`，禁止手写接口类型或绕过 `@web/common` 深层路径。
