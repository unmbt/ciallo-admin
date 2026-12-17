<script setup lang="ts">
import { computed } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { useI18n } from 'vue-i18n'
import { NBreadcrumb, NBreadcrumbItem, NDropdown } from 'naive-ui'
import DynamicIcon from '@/components/DynamicIcon.vue'
import {

  convertNavMenus,
  findLeafPathByKey,
  getBreadcrumbEntries,
} from '@/router/menu'
import type { AppMenuItem, BreadcrumbEntry } from '@/router/menu'
import { useAuthStore } from '@/stores/auth'

defineOptions({
  name: 'AppBreadcrumb',
})

const props = defineProps<{
  menuList?: AppMenuItem[]
}>()

const route = useRoute()
const router = useRouter()
const authStore = useAuthStore()
const { t } = useI18n()

const currentMenuList = computed<AppMenuItem[]>(() => {
  if (props.menuList && props.menuList.length > 0) {
    return props.menuList
  }
  return convertNavMenus(authStore.navMenus, key => t(key))
})

const breadcrumbs = computed<BreadcrumbEntry[]>(() => {
  const metaTitle = typeof route.meta.title === 'string'
    ? route.meta.title
    : undefined
  return getBreadcrumbEntries(route.path, currentMenuList.value, metaTitle, key => t(key))
})

function handleNavigate(path?: string, key?: string): void {
  if (path && path.startsWith('/') && path !== route.path) {
    void router.push(path)
    return
  }
  if (key) {
    const leaf = findLeafPathByKey(currentMenuList.value, key)
    if (leaf && leaf !== route.path) {
      void router.push(leaf)
    }
  }
}

function handleSelect(key: string | number): void {
  const target = String(key)
  if (target.startsWith('/')) {
    if (target !== route.path) {
      void router.push(target)
    }
    return
  }
  const leaf = findLeafPathByKey(currentMenuList.value, target)
  if (leaf && leaf !== route.path) {
    void router.push(leaf)
  }
}
</script>

<template>
  <NBreadcrumb class="flex select-none items-center">
    <NBreadcrumbItem
      v-for="(item, idx) in breadcrumbs"
      :key="item.key || idx"
    >
      <NDropdown
        v-if="item.hasChildren && item.dropdownOptions && item.dropdownOptions.length > 0"
        :options="item.dropdownOptions"
        trigger="hover"
        placement="bottom-start"
        @select="handleSelect"
      >
        <span
          class="inline-flex cursor-pointer items-center gap-1.5 text-14 transition-colors"
          :class="
            idx === breadcrumbs.length - 1
              ? 'text-text-1 font-semibold hover:text-primary'
              : 'text-text-3 hover:text-primary'
          "
          @click="handleNavigate(item.path, item.key)"
        >
          <DynamicIcon v-if="item.iconName" :name="item.iconName" :size="16" class="shrink-0" />
          <span>{{ item.label }}</span>
        </span>
      </NDropdown>

      <span
        v-else-if="idx === breadcrumbs.length - 1"
        class="inline-flex cursor-default items-center gap-1.5 text-14 text-text-1 font-semibold"
      >
        <DynamicIcon v-if="item.iconName" :name="item.iconName" :size="16" class="shrink-0" />
        <span>{{ item.label }}</span>
      </span>

      <span
        v-else
        class="inline-flex cursor-pointer items-center gap-1.5 text-14 text-text-3 transition-colors hover:text-primary"
        @click="handleNavigate(item.path, item.key)"
      >
        <DynamicIcon v-if="item.iconName" :name="item.iconName" :size="16" class="shrink-0" />
        <span>{{ item.label }}</span>
      </span>
    </NBreadcrumbItem>
  </NBreadcrumb>
</template>

<style scoped>
:deep(.n-breadcrumb),
:deep(.n-breadcrumb > ul) {
  display: flex;
  align-items: center;
  margin: 0;
  padding: 0;
}

:deep(.n-breadcrumb-item),
:deep(.n-breadcrumb-item__link),
:deep(.n-breadcrumb-item__separator) {
  display: inline-flex;
  align-items: center;
  vertical-align: middle;
}
</style>
