# `apps/admin-h5` 设计说明

## 1. 技术栈与现状

- **框架**：Vue 3 + TypeScript + Vite + UnoCSS + Vant 4 + Pinia + Vue Router。
- **当前状态**：基础移动端管理端已可构建运行，当前尚未启用 `unplugin-auto-import` / `unplugin-vue-components`，且尚未封装 `CommonPopup` / `CommonDialog`（计划在 Wave 4 `CA-13` 推进齐平）。
- **目录约定**：
  - 历史页面位于 `src/views/`（ESLint 对其中的 `van-popup` / `van-dialog` 暂降级为 `warn`）。
  - 新增与重构页面须放入 `src/pages/`，Store 放入 `src/store/`（与 `demo` 及 ESLint 规则对齐，`pages/` 中直接写 `van-popup` / `van-dialog` 为 `error`）。

## 2. 接口与复用

- 复用 `@ciallo-admin/api-client` 与 `@web/common`，禁止手写接口类型或绕过 `@web/common` 深层路径。
