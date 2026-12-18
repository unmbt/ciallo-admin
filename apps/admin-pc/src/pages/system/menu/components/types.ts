import type { MenuTreeItem } from '@ciallo-admin/api-client'

export type MenuType = 'DIR' | 'MENU' | 'BUTTON'

/** 菜单表单弹窗入参 */
export interface MenuFormParams {
  mode: 'create' | 'edit'
  /** 编辑目标菜单 */
  row?: MenuTreeItem
  /** 新增时默认上级菜单 ID */
  parentId?: string
  /** 新增时默认菜单类型 */
  defaultType?: MenuType
}

/** 菜单表单保存结果 */
export interface MenuFormResult {
  mode: 'create' | 'edit'
  menuName: string
}
