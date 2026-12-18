import type { SelectOption } from 'naive-ui'
import type { StorageInstanceResp } from '@ciallo-admin/api-client'

/** 上传文件弹窗入参 */
export interface UploadFileParams {
  /** 是否可选择存储实例 */
  canQueryStorage: boolean
  /** 存储实例下拉选项 */
  storageOptions: SelectOption[]
}

/** 上传文件结果 */
export interface UploadFileResult {
  /** 已上传文件的原始文件名 */
  filename: string
}

/** 存储实例表单弹窗入参 */
export interface StorageFormParams {
  /** 编辑目标；不传则为新增 */
  row?: StorageInstanceResp
}

/** 存储实例保存结果 */
export interface StorageFormResult {
  storageId: string
  editing: boolean
}
