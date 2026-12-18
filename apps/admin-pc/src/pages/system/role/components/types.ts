import type { RoleTreeItem } from '@ciallo-admin/api-client'

/** 角色表单弹窗入参 */
export interface RoleFormParams {
  /** 新增或编辑 */
  mode: 'create' | 'edit'
  /** 编辑目标角色（edit 模式必传） */
  role?: RoleTreeItem
  /** 新增时默认的上级角色 ID */
  parentId?: string
  /** 当前角色树（用于上级角色选择） */
  roleTree: readonly RoleTreeItem[]
}

/** 角色表单保存结果 */
export interface RoleFormResult {
  mode: 'create' | 'edit'
  /** 保存后的角色 ID（编辑时为原 ID） */
  id: string
  /** 角色名称 */
  roleName: string
}

/** 添加成员弹窗入参 */
export interface AddMembersParams {
  roleId: string
  roleName: string
}

/** 添加成员结果 */
export interface AddMembersResult {
  count: number
}
