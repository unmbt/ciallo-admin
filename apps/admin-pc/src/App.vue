<script setup lang="ts">
import { onMounted, ref } from "vue";
import {
  createAdminApiClient,
  type CreateUserReq,
  type OpResponse,
} from "@ciallo-admin/api-client";
import { formatProblemMessage, formatTimestamp } from "@web/common";

type SystemInfo = OpResponse<"systemInfoGet">;
type UserPage = OpResponse<"systemUserPage">;

const api = createAdminApiClient({
  baseUrl: "",
});

const systemInfo = ref<SystemInfo | null>(null);
const userPage = ref<UserPage | null>(null);
const errorText = ref<string>("");
const keyword = ref<string>("");

async function loadDashboard(): Promise<void> {
  errorText.value = "";
  const [infoRes, usersRes] = await Promise.all([
    api.safe.systemInfo.get(),
    api.safe.systemUser.page({
      query: { pageNum: 1, pageSize: 20, keyword: keyword.value },
    }),
  ]);
  if (!infoRes.ok) {
    errorText.value = formatProblemMessage(infoRes.problem);
    return;
  }
  if (!usersRes.ok) {
    errorText.value = formatProblemMessage(usersRes.problem);
    return;
  }
  systemInfo.value = infoRes.data;
  userPage.value = usersRes.data;
}

async function createSampleUser(): Promise<void> {
  const payload: CreateUserReq = {
    userName: `dev_${Date.now().toString().slice(-4)}`,
    nickName: "Developer",
    password: "changeme123",
  };
  const res = await api.safe.systemUser.create({ body: payload });
  if (!res.ok) {
    errorText.value = formatProblemMessage(res.problem);
    return;
  }
  await loadDashboard();
}

onMounted(() => {
  void loadDashboard();
});
</script>

<template>
  <main style="max-width: 960px; margin: 32px auto; font-family: system-ui, sans-serif; padding: 0 16px;">
    <h1>Ciallo Admin PC</h1>
    <p v-if="systemInfo">
      Backend: <strong>{{ systemInfo.appName }}</strong>
      ({{ systemInfo.runtimeTarget }} / {{ systemInfo.dbDialect }})
      — {{ formatTimestamp(systemInfo.serverTimeMs) }}
    </p>
    <p v-if="errorText" style="color: #dc2626;">{{ errorText }}</p>

    <section style="margin-top: 20px;">
      <div style="display: flex; gap: 8px; margin-bottom: 12px;">
        <input v-model="keyword" placeholder="Filter by userName..." />
        <button type="button" @click="loadDashboard">Refresh</button>
        <button type="button" @click="createSampleUser">Create Sample User</button>
      </div>
      <p v-if="userPage">Total Users: {{ userPage.totalCount }}</p>
      <table v-if="userPage" border="1" cellpadding="6" cellspacing="0" style="width: 100%; border-collapse: collapse;">
        <thead>
          <tr>
            <th>userId</th>
            <th>userName</th>
            <th>nickName</th>
            <th>status</th>
            <th>createdAt</th>
          </tr>
        </thead>
        <tbody>
          <tr v-for="u in userPage.records" :key="u.userId">
            <td>{{ u.userId }}</td>
            <td>{{ u.userName }}</td>
            <td>{{ u.nickName }}</td>
            <td>{{ u.status }}</td>
            <td>{{ formatTimestamp(u.createdAt) }}</td>
          </tr>
        </tbody>
      </table>
    </section>
  </main>
</template>
