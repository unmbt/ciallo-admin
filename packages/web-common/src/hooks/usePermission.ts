import { computed } from 'vue'
import { permits } from '../utils/permission'
import type { Ref } from 'vue'

export interface PermissionChecker {
  hasPermission: (code: string) => boolean
  hasAnyPermission: (codes: readonly string[]) => boolean
  hasAllPermissions: (codes: readonly string[]) => boolean
  isSuperAdmin: Readonly<Ref<boolean>>
}

export function usePermission(
  permissions: Readonly<Ref<readonly string[]>>,
  superAdminFlag?: Readonly<Ref<boolean>>,
): PermissionChecker {
  const isSuperAdmin = computed(() => {
    if (superAdminFlag?.value)
      return true
    const list = permissions.value
    return list.includes('*') || list.includes('*:*:*')
  })

  function hasPermission(code: string): boolean {
    if (!code.trim())
      return false
    return permits(permissions.value, code, isSuperAdmin.value, false)
  }

  function hasAnyPermission(codes: readonly string[]): boolean {
    if (codes.length === 0)
      return false
    return permits(permissions.value, codes, isSuperAdmin.value, false)
  }

  function hasAllPermissions(codes: readonly string[]): boolean {
    if (codes.length === 0)
      return false
    return permits(permissions.value, codes, isSuperAdmin.value, true)
  }

  return {
    hasPermission,
    hasAnyPermission,
    hasAllPermissions,
    isSuperAdmin,
  }
}
