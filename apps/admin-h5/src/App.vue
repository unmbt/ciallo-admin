<script setup lang="ts">
import { onMounted, ref } from "vue";
import {
  createAdminApiClient,
  type DictItem,
  type OpResponse,
} from "@ciallo-admin/api-client";
import { formatProblemMessage } from "@web/common";

type SystemInfo = OpResponse<"systemInfoGet">;

const api = createAdminApiClient({ baseUrl: "" });
const info = ref<SystemInfo | null>(null);
const dicts = ref<DictItem[]>([]);
const errMsg = ref<string>("");

async function refresh(): Promise<void> {
  errMsg.value = "";
  const [infoRes, dictRes] = await Promise.all([
    api.safe.systemInfo.get(),
    api.safe.systemDict.list(),
  ]);
  if (!infoRes.ok) {
    errMsg.value = formatProblemMessage(infoRes.problem);
    return;
  }
  if (!dictRes.ok) {
    errMsg.value = formatProblemMessage(dictRes.problem);
    return;
  }
  info.value = infoRes.data;
  dicts.value = dictRes.data;
}

onMounted(() => {
  void refresh();
});
</script>

<template>
  <main style="padding: 16px; font-family: system-ui, sans-serif;">
    <h2>Ciallo Admin H5</h2>
    <p v-if="info">{{ info.appName }} · {{ info.dbDialect }}</p>
    <p v-if="errMsg" style="color: #dc2626;">{{ errMsg }}</p>
    <ul>
      <li v-for="d in dicts" :key="`${d.dictCode}-${d.dictValue}`">
        {{ d.dictCode }}: {{ d.dictLabel }} ({{ d.dictValue }})
      </li>
    </ul>
  </main>
</template>
