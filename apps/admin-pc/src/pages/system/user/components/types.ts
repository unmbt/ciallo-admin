import type { RoleItem } from '@ciallo-admin/api-client'

/** 用户表单弹窗入参 */
export interface UserFormParams {
  mode: 'create' | 'edit'
  /** 编辑目标用户 ID */
  userId?: string
  /** 可分配角色列表 */
  grantableRoles: readonly RoleItem[]
}

/** 用户表单保存结果 */
export interface UserFormResult {
  mode: 'create' | 'edit'
  userName: string
}

/** 重置密码弹窗入参 */
export interface ResetPasswordParams {
  userId: string
  userName: string
}

/** 重置密码结果 */
export interface ResetPasswordResult {
  userName: string
}

/** 分配角色弹窗入参 */
export interface AssignRolesParams {
  userId: string
  userName: string
  /** 当前已缓存的可分配角色 */
  grantableRoles: readonly RoleItem[]
  /** 角色列表为空时用于加载并返回可分配角色 */
  ensureRoles: () => Promise<readonly RoleItem[]>
}

/** 分配角色结果 */
export interface AssignRolesResult {
  userName: string
}
