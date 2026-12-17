<script setup lang="ts">
import { onMounted, ref, watch } from 'vue'
import { useRoute } from 'vue-router'
import { showSuccessToast } from 'vant'
import type {
  DictItemResp,
  DictTypeItem,
  RegionItem,
  UserDetailResp,
  UserItem,
} from '@ciallo-admin/api-client'
import { formatDateTime, parseTotalCount } from '@web/common'
import { api } from '../api/client'
import { useAuthStore } from '../stores/auth'

const route = useRoute()
const authStore = useAuthStore()

type DirTab = 'users' | 'dicts' | 'regions'
const activeTab = ref<DirTab>('users')

// ---------------- Users ----------------
const userKeyword = ref<string>('')
const users = ref<UserItem[]>([])
const userPage = ref<number>(1)
const userLoading = ref<boolean>(false)
const userFinished = ref<boolean>(false)
const userRefreshing = ref<boolean>(false)
const selectedUser = ref<UserDetailResp | null>(null)
const userPopupOpen = ref<boolean>(false)
const userDetailLoading = ref<boolean>(false)
const statusUpdating = ref<boolean>(false)

async function loadUsers(reset = false): Promise<void> {
  if (!authStore.hasPerm('system:user:query')) {
    userFinished.value = true
    return
  }
  if (reset) {
    userPage.value = 1
    users.value = []
    userFinished.value = false
  }
  userLoading.value = true
  try {
    const res = await api.systemUser.page({
      query: {
        pageNum: userPage.value,
        pageSize: 15,
        keyword: userKeyword.value.trim() || undefined,
      },
    })
    if (reset) {
      users.value = res.records
    }
    else {
      users.value = [
        ...users.value,
        ...res.records,
      ]
    }
    const total = parseTotalCount(res.totalCount)
    if (users.value.length >= total || res.records.length === 0) {
      userFinished.value = true
    }
    else {
      userPage.value += 1
    }
  }
  catch {
    userFinished.value = true
  }
  finally {
    userLoading.value = false
    userRefreshing.value = false
  }
}

async function openUserDetail(item: UserItem): Promise<void> {
  userPopupOpen.value = true
  userDetailLoading.value = true
  selectedUser.value = null
  try {
    selectedUser.value = await api.systemUser.get({
      params: { id: item.userId },
    })
  }
  finally {
    userDetailLoading.value = false
  }
}

async function toggleUserStatus(nextEnabled: boolean): Promise<void> {
  if (!selectedUser.value)
    return
  const target = selectedUser.value
  const nextStatus = nextEnabled ? 1 : 0
  statusUpdating.value = true
  try {
    await api.systemUser.changeStatus({
      params: { id: target.id },
      body: { status: nextStatus },
    })
    selectedUser.value = { ...target, status: nextStatus }
    users.value = users.value.map(u =>
      u.userId === target.id
        ? { ...u, status: nextStatus }
        : u,
    )
    showSuccessToast(nextEnabled ? 'User enabled' : 'User disabled')
  }
  catch {
    // Error toast or SafeAuth cancellation handled globally.
  }
  finally {
    statusUpdating.value = false
  }
}

// ---------------- Dictionaries ----------------
const dictKeyword = ref<string>('')
const dictTypes = ref<DictTypeItem[]>([])
const dictLoading = ref<boolean>(false)
const dictRefreshing = ref<boolean>(false)
const dictPopupOpen = ref<boolean>(false)
const selectedDictType = ref<DictTypeItem | null>(null)
const dictItems = ref<DictItemResp[]>([])
const dictItemsLoading = ref<boolean>(false)

async function loadDictTypes(): Promise<void> {
  dictLoading.value = true
  try {
    if (authStore.hasPerm('system:dict:query')) {
      const res = await api.systemDictType.page({
        query: {
          pageNum: 1,
          pageSize: 50,
          keyword: dictKeyword.value.trim() || undefined,
        },
      })
      dictTypes.value = res.records
    }
    else {
      const list = await api.systemDictType.list({
        meta: { silent: true },
      })
      const kw = dictKeyword.value.trim().toLowerCase()
      dictTypes.value = kw
        ? list.filter(
            d =>
              d.name.toLowerCase().includes(kw)
              || d.code.toLowerCase().includes(kw),
          )
        : list
    }
  }
  catch {
    dictTypes.value = []
  }
  finally {
    dictLoading.value = false
    dictRefreshing.value = false
  }
}

async function openDictItems(dictType: DictTypeItem): Promise<void> {
  selectedDictType.value = dictType
  dictPopupOpen.value = true
  dictItemsLoading.value = true
  dictItems.value = []
  try {
    dictItems.value = await api.systemDictItem.list({
      params: { id: dictType.id },
    })
  }
  catch {
    // Fallback to lookup endpoint when user lacks admin dict item permission
    const fallback = await api.safe.lookup.dictByCodePage(
      {
        params: { code: dictType.code },
        query: { pageNum: 1, pageSize: 100 },
      },
      {
        meta: { silent: true },
      },
    )
    if (fallback.ok) {
      dictItems.value = fallback.data.records.map((r, idx) => ({
        id: r.id,
        typeId: dictType.id,
        parentId: r.parentId,
        value: r.value,
        name: r.name,
        status: 1,
        sortOrder: idx,
        version: '1',
        effective: true,
      }))
    }
  }
  finally {
    dictItemsLoading.value = false
  }
}

// ---------------- Regions ----------------
interface RegionCrumb {
  id: string
  name: string
}

const regionKeyword = ref<string>('')
const regionPath = ref<RegionCrumb[]>([
  { id: '0', name: 'Root' },
])
const regions = ref<RegionItem[]>([])
const regionLoading = ref<boolean>(false)
const regionRefreshing = ref<boolean>(false)

async function loadRegions(): Promise<void> {
  regionLoading.value = true
  try {
    const currentParent = regionPath.value[regionPath.value.length - 1]?.id ?? '0'
    const kw = regionKeyword.value.trim()
    if (authStore.hasPerm('system:region:query')) {
      if (kw.length > 0) {
        const res = await api.systemRegion.page({
          query: { pageNum: 1, pageSize: 50, keyword: kw },
        })
        regions.value = res.records
      }
      else {
        regions.value = await api.systemRegion.children({
          query: { parentId: currentParent },
        })
      }
    }
    else {
      const res = await api.lookup.regionPage({
        query: {
          pageNum: 1,
          pageSize: 50,
          parentId: kw.length > 0
            ? undefined
            : currentParent,
          keyword: kw || undefined,
        },
      })
      regions.value = res.records.map(r => ({
        id: r.id,
        parentId: r.parentId,
        code: r.code,
        name: r.name,
        level: r.level,
        status: 1,
        sortOrder: 0,
        version: '1',
        effective: true,
        hasChildren: r.level < 5,
      }))
    }
  }
  catch {
    regions.value = []
  }
  finally {
    regionLoading.value = false
    regionRefreshing.value = false
  }
}

function drillDownRegion(item: RegionItem): void {
  if (!item.hasChildren)
    return
  regionKeyword.value = ''
  regionPath.value = [
    ...regionPath.value,
    { id: item.id, name: item.name },
  ]
  void loadRegions()
}

function jumpRegionCrumb(index: number): void {
  regionKeyword.value = ''
  regionPath.value = regionPath.value.slice(0, index + 1)
  void loadRegions()
}

function syncTabFromRoute(): void {
  const q = route.query.tab
  if (q === 'dicts' || q === 'regions' || q === 'users') {
    activeTab.value = q
  }
  else if (!authStore.hasPerm('system:user:query')) {
    activeTab.value = 'dicts'
  }
}

watch(activeTab, (tab) => {
  if (tab === 'users' && users.value.length === 0) {
    void loadUsers(true)
  }
  else if (tab === 'dicts' && dictTypes.value.length === 0) {
    void loadDictTypes()
  }
  else if (tab === 'regions' && regions.value.length === 0) {
    void loadRegions()
  }
})

onMounted(() => {
  syncTabFromRoute()
  if (activeTab.value === 'users') {
    void loadUsers(true)
  }
  else if (activeTab.value === 'dicts') {
    void loadDictTypes()
  }
  else {
    void loadRegions()
  }
})
</script>

<template>
  <div>
    <van-tabs v-model:active="activeTab" sticky offset-top="46">
      <!-- Users Tab -->
      <van-tab title="Users" name="users">
        <div v-if="!authStore.hasPerm('system:user:query')" class="h5-page">
          <van-empty description="Requires system:user:query permission" />
        </div>
        <template v-else>
          <van-search
            v-model="userKeyword"
            placeholder="Search username or nickname"
            show-action
            @search="loadUsers(true)"
            @clear="loadUsers(true)"
          >
            <template #action>
              <div class="text-blue-600 text-sm" @click="loadUsers(true)">
                Search
              </div>
            </template>
          </van-search>

          <van-pull-refresh v-model="userRefreshing" @refresh="loadUsers(true)">
            <div class="h5-page">
              <van-list
                v-model:loading="userLoading"
                :finished="userFinished"
                finished-text="No more users"
                @load="loadUsers(false)"
              >
                <div class="h5-card">
                  <van-cell
                    v-for="u in users"
                    :key="u.userId"
                    :title="u.nickName || u.userName"
                    :label="`@${u.userName} · ${formatDateTime(Number(u.createdAt))}`"
                    is-link
                    @click="openUserDetail(u)"
                  >
                    <template #value>
                      <van-tag :type="u.status === 1 ? 'success' : 'danger'" plain>
                        {{ u.status === 1 ? "Active" : "Disabled" }}
                      </van-tag>
                    </template>
                  </van-cell>
                </div>
              </van-list>
            </div>
          </van-pull-refresh>
        </template>
      </van-tab>

      <!-- Dictionaries Tab -->
      <van-tab title="Dictionaries" name="dicts">
        <van-search
          v-model="dictKeyword"
          placeholder="Search dict code or name"
          show-action
          @search="loadDictTypes"
          @clear="loadDictTypes"
        >
          <template #action>
            <div class="text-blue-600 text-sm" @click="loadDictTypes">
              Search
            </div>
          </template>
        </van-search>

        <van-pull-refresh v-model="dictRefreshing" @refresh="loadDictTypes">
          <div class="h5-page">
            <van-loading v-if="dictLoading && dictTypes.length === 0" class="py-10 text-center" />
            <van-empty v-else-if="dictTypes.length === 0" description="No dictionaries found" />
            <div v-else class="h5-card">
              <van-cell
                v-for="d in dictTypes"
                :key="d.id"
                :title="d.name"
                :label="`${d.code} · ${d.structure}`"
                is-link
                @click="openDictItems(d)"
              >
                <template #value>
                  <van-tag :type="d.status === 1 ? 'primary' : 'default'" plain>
                    {{ d.status === 1 ? "Enabled" : "Disabled" }}
                  </van-tag>
                </template>
              </van-cell>
            </div>
          </div>
        </van-pull-refresh>
      </van-tab>

      <!-- Regions Tab -->
      <van-tab title="Regions" name="regions">
        <van-search
          v-model="regionKeyword"
          placeholder="Search region code or name"
          show-action
          @search="loadRegions"
          @clear="loadRegions"
        >
          <template #action>
            <div class="text-blue-600 text-sm" @click="loadRegions">
              Search
            </div>
          </template>
        </van-search>

        <div class="px-3 pt-2 flex flex-wrap items-center gap-1.5 text-xs">
          <template v-for="(crumb, idx) in regionPath" :key="crumb.id">
            <span v-if="idx > 0" class="text-slate-400">/</span>
            <button
              type="button"
              class="border-0 bg-transparent px-1.5 py-0.5 rounded text-xs"
              :class="
                idx === regionPath.length - 1
                  ? 'text-slate-900 font-semibold'
                  : 'text-blue-600 underline'
              "
              @click="jumpRegionCrumb(idx)"
            >
              {{ crumb.name }}
            </button>
          </template>
        </div>

        <van-pull-refresh v-model="regionRefreshing" @refresh="loadRegions">
          <div class="h5-page">
            <van-loading v-if="regionLoading && regions.length === 0" class="py-10 text-center" />
            <van-empty v-else-if="regions.length === 0" description="No regions under this node" />
            <div v-else class="h5-card">
              <van-cell
                v-for="r in regions"
                :key="r.id"
                :title="r.name"
                :label="`Code: ${r.code} · Level ${r.level}`"
                :is-link="r.hasChildren"
                @click="drillDownRegion(r)"
              >
                <template #value>
                  <van-tag :type="r.effective ? 'success' : 'default'" plain>
                    {{ r.hasChildren ? "Drill down" : "Leaf" }}
                  </van-tag>
                </template>
              </van-cell>
            </div>
          </div>
        </van-pull-refresh>
      </van-tab>
    </van-tabs>

    <!-- User Detail Popup -->
    <van-popup
      v-model:show="userPopupOpen"
      position="bottom"
      round
      closeable
      :style="{ maxHeight: '75vh' }"
    >
      <div class="p-4">
        <h3 class="text-base font-semibold m-0 mb-3">
          User Detail
        </h3>
        <van-loading v-if="userDetailLoading" class="py-8 text-center" />
        <template v-else-if="selectedUser">
          <van-cell-group inset>
            <van-cell title="User ID" :value="selectedUser.id" />
            <van-cell title="Username" :value="selectedUser.userName" />
            <van-cell title="Nickname" :value="selectedUser.nickName" />
            <van-cell title="Phone" :value="selectedUser.phone || '—'" />
            <van-cell title="Email" :value="selectedUser.email || '—'" />
            <van-cell title="Super Admin" :value="selectedUser.isAdmin ? 'Yes' : 'No'" />
            <van-cell title="Assigned Roles" :value="String(selectedUser.roleIds.length)" />
            <van-cell
              v-if="authStore.hasPerm('system:user:changeStatus') && !selectedUser.isAdmin"
              title="Account Enabled"
              label="Triggers SafeAuth secondary password check"
            >
              <template #right-icon>
                <van-switch
                  :model-value="selectedUser.status === 1"
                  :loading="statusUpdating"
                  size="20"
                  @update:model-value="toggleUserStatus"
                />
              </template>
            </van-cell>
          </van-cell-group>
        </template>
      </div>
    </van-popup>

    <!-- Dict Items Popup -->
    <van-popup
      v-model:show="dictPopupOpen"
      position="bottom"
      round
      closeable
      :style="{ maxHeight: '75vh' }"
    >
      <div class="p-4">
        <h3 class="text-base font-semibold m-0 mb-1">
          {{ selectedDictType?.name || "Dictionary Items" }}
        </h3>
        <p class="text-xs text-slate-500 mt-0 mb-3 h5-mono">
          {{ selectedDictType?.code }}
        </p>
        <van-loading v-if="dictItemsLoading" class="py-8 text-center" />
        <van-empty v-else-if="dictItems.length === 0" description="No items in this dictionary" />
        <van-cell-group v-else inset>
          <van-cell
            v-for="item in dictItems"
            :key="item.id"
            :title="item.name"
            :label="`Value: ${item.value}`"
          >
            <template #value>
              <van-tag :type="item.effective ? 'success' : 'default'" plain>
                {{ item.effective ? "Active" : "Disabled" }}
              </van-tag>
            </template>
          </van-cell>
        </van-cell-group>
      </div>
    </van-popup>
  </div>
</template>
