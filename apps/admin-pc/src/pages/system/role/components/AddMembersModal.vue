<script setup lang="ts">
import type { DataTableColumns, DataTableRowKey } from 'naive-ui'
import type { UserItem } from '@ciallo-admin/api-client'
import { usePagination } from '@web/common'
import { api } from '@/api/client'
import { useLatestRequest, useSubmit } from '@/hooks'
import type { AddMembersParams, AddMembersResult } from './types'

const props = defineProps<{ params?: AddMembersParams }>()
const emit = defineEmits<{ close: [payload?: AddMembersResult] }>()

const { t } = useI18n()

const candidatePagination = usePagination({ initialPageSize: 10 })
const candidateKeyword = ref('')
const candidateRows = ref<UserItem[]>([])
const selectedCandidateIds = ref<DataTableRowKey[]>([])

const candidatesReq = useLatestRequest(async () => {
  const res = await api.systemAuthz.users({
    query: {
      pageNum: candidatePagination.pageNum.value,
      pageSize: candidatePagination.pageSize.value,
      keyword: candidateKeyword.value.trim() || undefined,
    },
  })
  candidateRows.value = candidatePagination.applyPageResult(res)
})

const candidateColumns = computed<DataTableColumns<UserItem>>(() => [
  { type: 'selection' },
  {
    title: t('rbac.user.userName'),
    key: 'userName',
    width: 150,
  },
  {
    title: t('rbac.user.nickName'),
    key: 'nickName',
  },
  {
    title: t('common.status'),
    key: 'status',
    width: 100,
    render: row =>
      h(
        'span',
        {
          class: row.status === 1
            ? 'font-medium text-success'
            : 'font-medium text-warning',
        },
        row.status === 1
          ? t('common.enabled')
          : t('common.disabled'),
      ),
  },
])

function searchFirstPage(): void {
  candidatePagination.setPage(1)
  void candidatesReq.run()
}

const addMembersSubmit = useSubmit(async () => {
  const roleId = props.params?.roleId
  if (!roleId || selectedCandidateIds.value.length === 0)
    return null
  const count = selectedCandidateIds.value.length
  await api.systemRole.addUsers({
    params: { id: roleId },
    body: {
      userIds: selectedCandidateIds.value.map(String),
    },
  })
  return count
}, {
  onSuccess: (count) => {
    if (count)
      emit('close', { count })
  },
})

onMounted(() => {
  candidatePagination.setPage(1)
  void candidatesReq.run()
})

defineExpose({ canClose: addMembersSubmit.canClose })
</script>

<template>
  <div>
    <div class="flex items-center gap-2 mb-3">
      <NInput
        v-model:value="candidateKeyword"
        :placeholder="t('rbacPage.role.searchCandidates')"
        clearable
        size="small"
        @keyup.enter="searchFirstPage"
        @clear="searchFirstPage"
      />
      <NButton size="small" type="primary" @click="searchFirstPage">
        {{ t("common.search") }}
      </NButton>
    </div>

    <DataTable
      v-model:checked-row-keys="selectedCandidateIds"
      :columns="candidateColumns"
      :data="candidateRows"
      :loading="candidatesReq.loading.value"
      :row-key="(row: UserItem) => row.userId"
      :page-num="candidatePagination.pageNum.value"
      :page-size="candidatePagination.pageSize.value"
      :total-count="candidatePagination.totalCount.value"
      @page-change="
        (p) => {
          candidatePagination.pageNum.value = p.pageNum;
          candidatePagination.pageSize.value = p.pageSize;
          void candidatesReq.run();
        }
      "
      @refresh="candidatesReq.run()"
    />

    <ModalFooter
      :loading="addMembersSubmit.busy.value"
      :disabled="selectedCandidateIds.length === 0"
      :cancel-text="t('common.cancel')"
      :confirm-text="t('rbacPage.role.addSelected', { count: selectedCandidateIds.length })"
      @cancel="emit('close')"
      @confirm="addMembersSubmit.submit()"
    />
  </div>
</template>
