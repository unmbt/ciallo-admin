# `apps/admin-pc` 设计说明

## 1. 技术栈与目录

- **框架**：Vue 3 + TypeScript + Vite + UnoCSS + Naive UI + Pinia + Vue Router + vue-i18n。
- **自动引入**：已启用 `unplugin-auto-import`（Vue / Router / i18n / Naive UI `useDialog`/`useMessage`/`useNotification`/`useLoadingBar`/`useNaiveModal`）与 `unplugin-vue-components`（Naive UI + `src/components/*`）。
- **核心目录**：
  - `src/pages/`：业务页面（登录、工作台、用户、角色、菜单、字典、区划、文件、日志、任务、服务中心与代理调试）。
  - `src/components/`：公共封装（`DataTable`、`CommonModal`、`DetailDrawer`、`SearchPanel` 等）。
  - `src/stores/`：Pinia 状态管理（`auth`、`app`、`dict` 等）。
  - `src/api/`：封装 `@ciallo-admin/api-client`（零手写接口类型）。
  - `tests/`：Vitest + `@vue/test-utils` 单测。

## 2. 强制规范（与 `eslint.config.ts` 一致）

- 完整细则见 [docs/前端规范.md](../../../docs/前端规范.md)。
- 禁止手写 `NModal` / `NDrawer` / `NTag`；页面禁止裸写 `NDataTable` / `NPagination`。
- 禁止在 `pages/` 与 `components/` 中直接调用 `useStore` 或硬编码 `zh-CN`/`en-US` 内联文案。
- 禁止直接使用 `localStorage` / `sessionStorage`（`src/locales/index.ts` 读取原始 locale 键除外），统一走 `@web/common` 提供的 typed storage。
