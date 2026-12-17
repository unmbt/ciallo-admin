<script setup lang="ts">
import { computed, h, onMounted, reactive, ref } from 'vue'
import type { VNodeChild } from 'vue'
import { useI18n } from 'vue-i18n'
import {

  NButton,
  NCheckbox,
  NCheckboxGroup,
  NDrawer,
  NDrawerContent,
  NForm,
  NFormItem,
  NInput,
  NModal,
  NPopconfirm,
  NRadio,
  NRadioGroup,
  NSelect,
  NSpace,
  NSpin,
  NSwitch,
  NTag,

} from 'naive-ui'
import type { DataTableColumns, FormInst, FormRules, SelectOption } from 'naive-ui'
import type {
  RoleItem,
  UpdateUserReq,
  UserItem,
} from '@ciallo-admin/api-client'
import {
  formatDateTime,
  isValidEmail,
  isValidPhoneCN,
  isValidUsername,
  useLatestRequest,
  usePagination,
  useSubmit,
} from '@web/common'
import { api } from '@/api/client'
import { showSuccessMessage } from '@/api/ui-bridge'
import DataTable from '@/components/DataTable.vue'
import DynamicIcon from '@/components/DynamicIcon.vue'
import QueryBar from '@/components/QueryBar.vue'
import { useAuthStore } from '@/stores/auth'

const authStore = useAuthStore()
const { t, locale } = useI18n()
const pagination = usePagination({ initialPageSize: 20 })

const L = computed(() =>
  locale.value === 'zh-CN'
    ? {
        id: '用户 ID',
        you: '当前账号',
        searchPlaceholder: '搜索用户名或昵称',
        filterByRole: '按角色筛选',
        usernameRequired: '请输入用户名',
        usernameInvalid: '3-64 位字母、数字、下划线、点或连字符',
        nickNameRequired: '请输入昵称',
        passwordRequired: '请输入初始密码',
        passwordMin: '密码至少需要 6 位字符',
        emailInvalid: '邮箱格式不正确',
        phoneInvalid: '手机号格式不正确',
        confirmPasswordLabel: '确认新密码',
        confirmPasswordRequired: '请再次输入新密码',
        passwordMismatch: '两次输入的密码不一致',
        newPasswordPlaceholder: '请输入新密码（至少 6 位）',
        confirmPasswordPlaceholder: '请再次输入新密码',
        usernamePlaceholder: '例如 ops_alice',
        nickNamePlaceholder: '请输入用户显示名称',
        passwordPlaceholder: '至少 6 位字符',
        phonePlaceholder: '例如 13800138000',
        emailPlaceholder: 'user@example.com',
        remarkPlaceholder: '可选备注信息',
        genderUnknown: '未知',
        genderMale: '男',
        genderFemale: '女',
        accountStatus: '账号状态',
        noGrantableRoles: '暂无可分配角色',
        saveChanges: '保存修改',
        saveRoles: '保存角色',
        createdMsg: (name: string) => `用户「${name}」已创建`,
        statusChangedMsg: (name: string, enabled: boolean) =>
          `用户「${name}」已${enabled ? '启用' : '停用'}`,
        deletedMsg: (name: string) => `用户「${name}」已删除`,
        pwdResetMsg: (name: string) => `已重置用户「${name}」的密码`,
        rolesUpdatedMsg: (name: string) => `已更新用户「${name}」的角色分配`,
        deleteConfirm: (name: string) =>
          `确定删除用户「${name}」吗？该操作可能需要二级安全验证。`,
      }
    : {
        id: 'ID',
        you: 'You',
        searchPlaceholder: 'Search username or display name',
        filterByRole: 'Filter by role',
        usernameRequired: 'Username is required',
        usernameInvalid: '3-64 chars: letters, digits, _, ., -',
        nickNameRequired: 'Display name is required',
        passwordRequired: 'Initial password is required',
        passwordMin: 'Password must be at least 6 characters',
        emailInvalid: 'Invalid email address',
        phoneInvalid: 'Invalid mobile number',
        confirmPasswordLabel: 'Confirm Password',
        confirmPasswordRequired: 'Please confirm the password',
        passwordMismatch: 'Passwords do not match',
        newPasswordPlaceholder: 'Enter new password (min 6 chars)',
        confirmPasswordPlaceholder: 'Re-enter new password',
        usernamePlaceholder: 'e.g. ops_alice',
        nickNamePlaceholder: 'Full display name',
        passwordPlaceholder: 'At least 6 characters',
        phonePlaceholder: '13800138000',
        emailPlaceholder: 'user@example.com',
        remarkPlaceholder: 'Optional note',
        genderUnknown: 'Unknown',
        genderMale: 'Male',
        genderFemale: 'Female',
        accountStatus: 'Account Status',
        noGrantableRoles: 'No grantable roles available.',
        saveChanges: 'Save Changes',
        saveRoles: 'Save Roles',
        createdMsg: (name: string) => `User "${name}" created`,
        statusChangedMsg: (name: string, enabled: boolean) =>
          `User "${name}" ${enabled ? 'enabled' : 'disabled'}`,
        deletedMsg: (name: string) => `User "${name}" deleted`,
        pwdResetMsg: (name: string) => `Password reset for "${name}"`,
        rolesUpdatedMsg: (name: string) => `Roles updated for "${name}"`,
        deleteConfirm: (name: string) =>
          `Delete user "${name}"? SafeAuth confirmation may be required.`,
      },
)

const filters = reactive<{
  keyword: string
  status: number | null
  roleId: string | null
}>({
  keyword: '',
  status: null,
  roleId: null,
})

const statusFilterOptions = computed<SelectOption[]>(() => [
  {
    label: t('common.enabled'),
    value: 1,
  },
  {
    label: t('common.disabled'),
    value: 0,
  },
])

const rows = ref<UserItem[]>([])
const grantableRoles = ref<RoleItem[]>([])
const statusTogglingId = ref<string | null>(null)

const roleFilterOptions = computed<SelectOption[]>(() =>
  grantableRoles.value.map(r => ({
    label: `${r.roleName} (${r.roleCode})`,
    value: r.id,
  })),
)

const canCreate = computed(() => authStore.hasPerm('system:user:create'))
const canUpdate = computed(() => authStore.hasPerm('system:user:update'))
const canDelete = computed(() => authStore.hasPerm('system:user:delete'))
const canChangeStatus = computed(() =>
  authStore.hasPerm('system:user:changeStatus'),
)
const canResetPwd = computed(() => authStore.hasPerm('system:user:resetPwd'))
const canAssignRole = computed(() =>
  authStore.hasPerm('system:user:assignRole'),
)

const listRequest = useLatestRequest(async () => {
  if (filters.roleId) {
    const res = await api.systemAuthz.users({
      query: {
        pageNum: pagination.pageNum.value,
        pageSize: pagination.pageSize.value,
        keyword: filters.keyword.trim() || undefined,
        roleId: filters.roleId,
      },
    })
    const list = pagination.applyPageResult(res)
    rows.value
      = filters.status !== null
        ? list.filter(u => u.status === filters.status)
        : list
    return
  }

  const res = await api.systemUser.page({
    query: {
      pageNum: pagination.pageNum.value,
      pageSize: pagination.pageSize.value,
      keyword: filters.keyword.trim() || undefined,
      status: filters.status ?? undefined,
    },
  })
  rows.value = pagination.applyPageResult(res)
})

async function loadGrantableRoles(): Promise<void> {
  if (authStore.hasPerm('system:user:assignRole')) {
    const res = await api.safe.systemAuthz.roles({
      meta: { silent: true },
    })
    if (res.ok) {
      grantableRoles.value = res.data
      return
    }
  }
  if (authStore.hasPerm('system:role:query')) {
    const res = await api.safe.systemRole.list({
      meta: { silent: true },
    })
    if (res.ok) {
      grantableRoles.value = res.data
    }
  }
}

function handleSearch(): void {
  pagination.setPage(1)
  void listRequest.run()
}

function handleReset(): void {
  filters.keyword = ''
  filters.status = null
  filters.roleId = null
  pagination.setPage(1)
  void listRequest.run()
}

function handlePageChange(payload: { pageNum: number, pageSize: number }): void {
  pagination.pageNum.value = payload.pageNum
  pagination.pageSize.value = payload.pageSize
  void listRequest.run()
}

// --- Create / Edit User Drawer ---
const drawerVisible = ref(false)
const drawerMode = ref<'create' | 'edit'>('create')
const drawerLoading = ref(false)
const editingUserId = ref<string | null>(null)
const editingIsAdmin = ref(false)
const userFormRef = ref<FormInst | null>(null)

const userForm = reactive({
  userName: '',
  nickName: '',
  password: '',
  phone: '',
  email: '',
  gender: 0,
  status: 1,
  deptId: '',
  remark: '',
  roleIds: [] as string[],
})

const userFormRules = computed<FormRules>(() => ({
  userName:
    drawerMode.value === 'create'
      ? [
          {
            required: true,
            message: L.value.usernameRequired,
            trigger: ['blur', 'input'],
          },
          {
            validator: (_rule, val: string) =>
              !val || isValidUsername(val)
                ? true
                : new Error(L.value.usernameInvalid),
            trigger: ['blur', 'input'],
          },
        ]
      : [],
  nickName: [
    {
      required: true,
      message: L.value.nickNameRequired,
      trigger: ['blur', 'input'],
    },
  ],
  password:
    drawerMode.value === 'create'
      ? [
          {
            required: true,
            message: L.value.passwordRequired,
            trigger: ['blur', 'input'],
          },
          {
            min: 6,
            message: L.value.passwordMin,
            trigger: ['blur', 'input'],
          },
        ]
      : [],
  email: [
    {
      validator: (_rule, val: string) =>
        !val?.trim() || isValidEmail(val)
          ? true
          : new Error(L.value.emailInvalid),
      trigger: ['blur'],
    },
  ],
  phone: [
    {
      validator: (_rule, val: string) =>
        !val?.trim() || isValidPhoneCN(val)
          ? true
          : new Error(L.value.phoneInvalid),
      trigger: ['blur'],
    },
  ],
}))

function resetUserForm(): void {
  userForm.userName = ''
  userForm.nickName = ''
  userForm.password = ''
  userForm.phone = ''
  userForm.email = ''
  userForm.gender = 0
  userForm.status = 1
  userForm.deptId = ''
  userForm.remark = ''
  userForm.roleIds = []
}

function openCreateDrawer(): void {
  drawerMode.value = 'create'
  editingUserId.value = null
  editingIsAdmin.value = false
  resetUserForm()
  drawerVisible.value = true
}

async function openEditDrawer(row: UserItem): Promise<void> {
  drawerMode.value = 'edit'
  editingUserId.value = row.userId
  editingIsAdmin.value = false
  resetUserForm()
  drawerVisible.value = true
  drawerLoading.value = true
  try {
    const detail = await api.systemUser.get({
      params: { id: row.userId },
    })
    editingIsAdmin.value = detail.isAdmin
    userForm.userName = detail.userName
    userForm.nickName = detail.nickName
    userForm.phone = detail.phone ?? ''
    userForm.email = detail.email ?? ''
    userForm.gender = detail.gender
    userForm.status = detail.status
    userForm.deptId = detail.deptId ?? ''
    userForm.remark = detail.remark ?? ''
    userForm.roleIds = [...detail.roleIds]
  }
  finally {
    drawerLoading.value = false
  }
}

const saveUserSubmit = useSubmit(
  async () => {
    if (drawerMode.value === 'create') {
      const created = await api.systemUser.create({
        body: {
          userName: userForm.userName.trim(),
          nickName: userForm.nickName.trim(),
          password: userForm.password,
          deptId: userForm.deptId.trim() || undefined,
        },
      })
      if (canAssignRole.value && userForm.roleIds.length > 0) {
        await api.systemUser.assignRoles({
          params: { id: created.userId },
          body: { roleIds: userForm.roleIds },
        })
      }
      showSuccessMessage(L.value.createdMsg(created.userName))
    }
    else if (editingUserId.value) {
      const body: UpdateUserReq = {
        nickName: userForm.nickName.trim(),
        phone: userForm.phone.trim() || undefined,
        email: userForm.email.trim() || undefined,
        gender: userForm.gender,
        deptId: userForm.deptId.trim() || undefined,
        remark: userForm.remark.trim() || undefined,
      }
      if (canChangeStatus.value && !editingIsAdmin.value) {
        body.status = userForm.status
      }
      if (canAssignRole.value) {
        body.roleIds = [...userForm.roleIds]
      }
      await api.systemUser.update({
        params: { id: editingUserId.value },
        body,
      })
      showSuccessMessage(t('common.updateSuccess'))
    }
    drawerVisible.value = false
    await listRequest.run()
  },
  {
    validate: async () => {
      if (!userFormRef.value)
        return
      await userFormRef.value.validate()
    },
  },
)

// --- Status Toggle (SafeAuth automatic) ---
async function handleToggleStatus(row: UserItem, nextStatus: number): Promise<void> {
  if (statusTogglingId.value)
    return
  statusTogglingId.value = row.userId
  try {
    await api.systemUser.changeStatus({
      params: { id: row.userId },
      body: { status: nextStatus },
    })
    showSuccessMessage(L.value.statusChangedMsg(row.userName, nextStatus === 1))
    await listRequest.run()
  }
  catch {
    // Error toast & SafeAuth handled globally by api client
  }
  finally {
    statusTogglingId.value = null
  }
}

// --- Delete User (SafeAuth automatic) ---
async function handleDeleteUser(row: UserItem): Promise<void> {
  try {
    await api.systemUser.delete({
      params: { id: row.userId },
    })
    showSuccessMessage(L.value.deletedMsg(row.userName))
    await listRequest.run()
  }
  catch {
    // Error toast & SafeAuth handled globally by api client
  }
}

// --- Reset Password Modal (SafeAuth automatic) ---
const resetPwdVisible = ref(false)
const resetPwdTarget = ref<UserItem | null>(null)
const resetPwdFormRef = ref<FormInst | null>(null)
const resetPwdForm = reactive({
  newPassword: '',
  confirmPassword: '',
})

const resetPwdRules = computed<FormRules>(() => ({
  newPassword: [
    {
      required: true,
      message: L.value.passwordRequired,
      trigger: ['blur', 'input'],
    },
    {
      min: 6,
      message: L.value.passwordMin,
      trigger: ['blur', 'input'],
    },
  ],
  confirmPassword: [
    {
      required: true,
      message: L.value.confirmPasswordRequired,
      trigger: ['blur', 'input'],
    },
    {
      validator: (_rule, val: string) =>
        val === resetPwdForm.newPassword
          ? true
          : new Error(L.value.passwordMismatch),
      trigger: ['blur', 'input'],
    },
  ],
}))

function openResetPwdModal(row: UserItem): void {
  resetPwdTarget.value = row
  resetPwdForm.newPassword = ''
  resetPwdForm.confirmPassword = ''
  resetPwdVisible.value = true
}

const resetPwdSubmit = useSubmit(
  async () => {
    if (!resetPwdTarget.value)
      return
    await api.systemUser.resetPassword({
      params: { id: resetPwdTarget.value.userId },
      body: { newPassword: resetPwdForm.newPassword },
    })
    showSuccessMessage(L.value.pwdResetMsg(resetPwdTarget.value.userName))
    resetPwdVisible.value = false
  },
  {
    validate: async () => {
      if (!resetPwdFormRef.value)
        return
      await resetPwdFormRef.value.validate()
    },
  },
)

// --- Assign Roles Modal ---
const assignRoleVisible = ref(false)
const assignRoleLoading = ref(false)
const assignRoleTarget = ref<UserItem | null>(null)
const selectedRoleIds = ref<string[]>([])

async function openAssignRoleModal(row: UserItem): Promise<void> {
  assignRoleTarget.value = row
  selectedRoleIds.value = []
  assignRoleVisible.value = true
  assignRoleLoading.value = true
  try {
    const [detail] = await Promise.all([
      api.systemUser.get({
        params: { id: row.userId },
      }),
      grantableRoles.value.length === 0
        ? loadGrantableRoles()
        : Promise.resolve(),
    ])
    selectedRoleIds.value = [...detail.roleIds]
  }
  finally {
    assignRoleLoading.value = false
  }
}

const assignRoleSubmit = useSubmit(async () => {
  if (!assignRoleTarget.value)
    return
  await api.systemUser.assignRoles({
    params: { id: assignRoleTarget.value.userId },
    body: {
      roleIds: [...selectedRoleIds.value],
    },
  })
  showSuccessMessage(L.value.rolesUpdatedMsg(assignRoleTarget.value.userName))
  assignRoleVisible.value = false
  await listRequest.run()
})

const columns = computed<DataTableColumns<UserItem>>(() => [
  {
    title: L.value.id,
    key: 'userId',
    width: 120,
    ellipsis: { tooltip: true },
  },
  {
    title: t('rbac.user.userName'),
    key: 'userName',
    width: 160,
    render: row =>
      h('div', { class: 'flex items-center gap-1.5' }, [
        h('span', { class: 'font-medium' }, row.userName),
        row.userId === authStore.userInfo?.id
          ? h(NTag, { size: 'small', type: 'info', bordered: false }, () => L.value.you)
          : null,
      ]),
  },
  {
    title: t('rbac.user.nickName'),
    key: 'nickName',
    width: 160,
    ellipsis: { tooltip: true },
  },
  {
    title: t('common.status'),
    key: 'status',
    width: 110,
    render: (row) => {
      const isSelf = row.userId === authStore.userInfo?.id
      if (canChangeStatus.value && !isSelf) {
        return h(NSwitch, {
          value: row.status === 1,
          loading: statusTogglingId.value === row.userId,
          size: 'small',
          onUpdateValue: (val: boolean) => {
            void handleToggleStatus(row, val ? 1 : 0)
          },
        })
      }
      return h(
        NTag,
        {
          size: 'small',
          bordered: false,
          type: row.status === 1
            ? 'success'
            : 'warning',
        },
        () => (row.status === 1
          ? t('common.enabled')
          : t('common.disabled')),
      )
    },
  },
  {
    title: t('common.createdAt'),
    key: 'createdAt',
    width: 175,
    render: row => formatDateTime(row.createdAt),
  },
  {
    title: t('common.actions'),
    key: 'actions',
    width: 320,
    fixed: 'right',
    render: (row) => {
      const isSelf = row.userId === authStore.userInfo?.id
      const buttons: VNodeChild[] = []
      if (canUpdate.value) {
        buttons.push(
          h(
            NButton,
            {
              size: 'small',
              secondary: true,
              type: 'primary',
              onClick: () => void openEditDrawer(row),
            },
            () => t('common.edit'),
          ),
        )
      }
      if (canAssignRole.value) {
        buttons.push(
          h(
            NButton,
            {
              size: 'small',
              secondary: true,
              type: 'info',
              onClick: () => void openAssignRoleModal(row),
            },
            () => t('rbac.user.roles'),
          ),
        )
      }
      if (canResetPwd.value) {
        buttons.push(
          h(
            NButton,
            {
              size: 'small',
              secondary: true,
              type: 'warning',
              onClick: () => openResetPwdModal(row),
            },
            () => t('rbac.user.resetPassword'),
          ),
        )
      }
      if (canDelete.value && !isSelf) {
        buttons.push(
          h(
            NPopconfirm,
            {
              onPositiveClick: () => void handleDeleteUser(row),
            },
            {
              trigger: () =>
                h(
                  NButton,
                  { size: 'small', secondary: true, type: 'error' },
                  () => t('common.delete'),
                ),
              default: () => L.value.deleteConfirm(row.userName),
            },
          ),
        )
      }
      return h(NSpace, { size: 6 }, () => buttons)
    },
  },
])

onMounted(() => {
  void Promise.all([
    loadGrantableRoles(),
    listRequest.run(),
  ])
})
</script>

<template>
  <div class="flex flex-col gap-4">
    <QueryBar
      :loading="listRequest.loading.value"
      @search="handleSearch"
      @reset="handleReset"
    >
      <NInput
        v-model:value="filters.keyword"
        :placeholder="L.searchPlaceholder"
        clearable
        class="w-240px"
        @clear="handleSearch"
      />
      <NSelect
        v-model:value="filters.status"
        :options="statusFilterOptions"
        :placeholder="t('common.status')"
        clearable
        class="w-140px"
        @update:value="handleSearch"
      />
      <NSelect
        v-if="roleFilterOptions.length > 0"
        v-model:value="filters.roleId"
        :options="roleFilterOptions"
        :placeholder="L.filterByRole"
        clearable
        filterable
        class="w-220px"
        @update:value="handleSearch"
      />
    </QueryBar>

    <DataTable
      :title="t('rbac.user.title')"
      :columns="columns"
      :data="rows"
      :loading="listRequest.loading.value"
      :row-key="(row: UserItem) => row.userId"
      :page-num="pagination.pageNum.value"
      :page-size="pagination.pageSize.value"
      :total-count="pagination.totalCount.value"
      :scroll-x="1040"
      @page-change="handlePageChange"
      @refresh="listRequest.run()"
    >
      <template #toolbar>
        <NButton
          v-if="canCreate"
          type="primary"
          size="small"
          @click="openCreateDrawer"
        >
          <template #icon>
            <DynamicIcon name="i-tabler-plus" :size="15" />
          </template>
          {{ t("rbac.user.createUser") }}
        </NButton>
      </template>
    </DataTable>

    <!-- Create / Edit User Drawer -->
    <NDrawer
      v-model:show="drawerVisible"
      :width="500"
      :mask-closable="!saveUserSubmit.busy.value"
    >
      <NDrawerContent
        :title="
          drawerMode === 'create'
            ? t('rbac.user.createUser')
            : `${t('rbac.user.editUser')} · ${userForm.userName}`
        "
        closable
      >
        <NSpin :show="drawerLoading">
          <NForm
            ref="userFormRef"
            :model="userForm"
            :rules="userFormRules"
            label-placement="top"
          >
            <NFormItem :label="t('rbac.user.userName')" path="userName">
              <NInput
                v-model:value="userForm.userName"
                :disabled="drawerMode === 'edit'"
                :placeholder="L.usernamePlaceholder"
              />
            </NFormItem>

            <NFormItem :label="t('rbac.user.nickName')" path="nickName">
              <NInput
                v-model:value="userForm.nickName"
                :placeholder="L.nickNamePlaceholder"
              />
            </NFormItem>

            <NFormItem
              v-if="drawerMode === 'create'"
              :label="t('rbac.user.password')"
              path="password"
            >
              <NInput
                v-model:value="userForm.password"
                type="password"
                show-password-on="click"
                :placeholder="L.passwordPlaceholder"
              />
            </NFormItem>

            <template v-if="drawerMode === 'edit'">
              <NFormItem :label="t('rbac.user.phone')" path="phone">
                <NInput v-model:value="userForm.phone" :placeholder="L.phonePlaceholder" />
              </NFormItem>

              <NFormItem :label="t('rbac.user.email')" path="email">
                <NInput v-model:value="userForm.email" :placeholder="L.emailPlaceholder" />
              </NFormItem>

              <NFormItem :label="t('rbac.user.gender')" path="gender">
                <NRadioGroup v-model:value="userForm.gender">
                  <NSpace>
                    <NRadio :value="0">
                      {{ L.genderUnknown }}
                    </NRadio>
                    <NRadio :value="1">
                      {{ L.genderMale }}
                    </NRadio>
                    <NRadio :value="2">
                      {{ L.genderFemale }}
                    </NRadio>
                  </NSpace>
                </NRadioGroup>
              </NFormItem>

              <NFormItem
                v-if="canChangeStatus && !editingIsAdmin"
                :label="L.accountStatus"
                path="status"
              >
                <NRadioGroup v-model:value="userForm.status">
                  <NSpace>
                    <NRadio :value="1">
                      {{ t("common.enabled") }}
                    </NRadio>
                    <NRadio :value="0">
                      {{ t("common.disabled") }}
                    </NRadio>
                  </NSpace>
                </NRadioGroup>
              </NFormItem>

              <NFormItem :label="t('common.remark')" path="remark">
                <NInput
                  v-model:value="userForm.remark"
                  type="textarea"
                  :rows="2"
                  :placeholder="L.remarkPlaceholder"
                />
              </NFormItem>
            </template>

            <NFormItem
              v-if="canAssignRole && grantableRoles.length > 0"
              :label="t('rbac.user.roles')"
            >
              <NCheckboxGroup v-model:value="userForm.roleIds">
                <NSpace>
                  <NCheckbox
                    v-for="role in grantableRoles"
                    :key="role.id"
                    :value="role.id"
                    :label="`${role.roleName} (${role.roleCode})`"
                  />
                </NSpace>
              </NCheckboxGroup>
            </NFormItem>
          </NForm>
        </NSpin>

        <template #footer>
          <NSpace justify="end">
            <NButton
              size="small"
              :disabled="saveUserSubmit.busy.value"
              @click="drawerVisible = false"
            >
              {{ t("common.cancel") }}
            </NButton>
            <NButton
              type="primary"
              size="small"
              :loading="saveUserSubmit.busy.value"
              @click="saveUserSubmit.submit()"
            >
              {{ drawerMode === "create" ? t("common.create") : L.saveChanges }}
            </NButton>
          </NSpace>
        </template>
      </NDrawerContent>
    </NDrawer>

    <!-- Reset Password Modal -->
    <NModal
      v-model:show="resetPwdVisible"
      preset="card"
      :title="`${t('rbac.user.resetPassword')} · ${resetPwdTarget?.userName ?? ''}`"
      style="width: 420px; max-width: calc(100vw - 32px)"
      :mask-closable="!resetPwdSubmit.busy.value"
    >
      <NForm
        ref="resetPwdFormRef"
        :model="resetPwdForm"
        :rules="resetPwdRules"
        label-placement="top"
      >
        <NFormItem :label="t('rbac.user.newPassword')" path="newPassword">
          <NInput
            v-model:value="resetPwdForm.newPassword"
            type="password"
            show-password-on="click"
            :placeholder="L.newPasswordPlaceholder"
          />
        </NFormItem>
        <NFormItem :label="L.confirmPasswordLabel" path="confirmPassword">
          <NInput
            v-model:value="resetPwdForm.confirmPassword"
            type="password"
            show-password-on="click"
            :placeholder="L.confirmPasswordPlaceholder"
            @keyup.enter="resetPwdSubmit.submit()"
          />
        </NFormItem>
      </NForm>
      <template #footer>
        <NSpace justify="end">
          <NButton
            size="small"
            :disabled="resetPwdSubmit.busy.value"
            @click="resetPwdVisible = false"
          >
            {{ t("common.cancel") }}
          </NButton>
          <NButton
            type="warning"
            size="small"
            :loading="resetPwdSubmit.busy.value"
            @click="resetPwdSubmit.submit()"
          >
            {{ t("rbac.user.resetPassword") }}
          </NButton>
        </NSpace>
      </template>
    </NModal>

    <!-- Assign Roles Modal -->
    <NModal
      v-model:show="assignRoleVisible"
      preset="card"
      :title="`${t('rbac.user.assignRoles')} · ${assignRoleTarget?.userName ?? ''}`"
      style="width: 480px; max-width: calc(100vw - 32px)"
      :mask-closable="!assignRoleSubmit.busy.value"
    >
      <NSpin :show="assignRoleLoading">
        <NCheckboxGroup v-model:value="selectedRoleIds">
          <div class="flex flex-col gap-2.5">
            <NCheckbox
              v-for="role in grantableRoles"
              :key="role.id"
              :value="role.id"
            >
              <div class="flex items-center gap-2">
                <span class="font-medium">{{ role.roleName }}</span>
                <NTag size="small" :bordered="false">
                  {{ role.roleCode }}
                </NTag>
              </div>
            </NCheckbox>
          </div>
        </NCheckboxGroup>
        <div
          v-if="!assignRoleLoading && grantableRoles.length === 0"
          class="text-sm text-[var(--ca-text-muted)] py-4 text-center"
        >
          {{ L.noGrantableRoles }}
        </div>
      </NSpin>
      <template #footer>
        <NSpace justify="end">
          <NButton
            size="small"
            :disabled="assignRoleSubmit.busy.value"
            @click="assignRoleVisible = false"
          >
            {{ t("common.cancel") }}
          </NButton>
          <NButton
            type="primary"
            size="small"
            :loading="assignRoleSubmit.busy.value"
            @click="assignRoleSubmit.submit()"
          >
            {{ L.saveRoles }}
          </NButton>
        </NSpace>
      </template>
    </NModal>
  </div>
</template>
