import { computed, type Ref } from "vue";

export interface PermissionChecker {
  hasPermission: (code: string) => boolean;
  hasAnyPermission: (codes: readonly string[]) => boolean;
  isSuperAdmin: Readonly<Ref<boolean>>;
}

export function usePermission(
  permissions: Readonly<Ref<readonly string[]>>,
): PermissionChecker {
  const permSet = computed(() => new Set(permissions.value));
  const isSuperAdmin = computed(
    () => permSet.value.has("*") || permSet.value.has("*:*:*"),
  );

  function hasPermission(code: string): boolean {
    return isSuperAdmin.value || permSet.value.has(code);
  }

  function hasAnyPermission(codes: readonly string[]): boolean {
    if (isSuperAdmin.value) return true;
    return codes.some((c) => permSet.value.has(c));
  }

  return {
    hasPermission,
    hasAnyPermission,
    isSuperAdmin,
  };
}
