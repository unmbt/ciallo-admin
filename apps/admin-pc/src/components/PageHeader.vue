<script setup lang="ts">
import { NButton } from 'naive-ui'
import { useRouter } from 'vue-router'
import DynamicIcon from './DynamicIcon.vue'

defineOptions({
  name: 'PageHeader',
})

const props = withDefaults(defineProps<PageHeaderProps>(), {
  title: '',
  description: '',
  showBack: true,
  backPath: '',
  bordered: true,
})

const emit = defineEmits<{
  back: []
}>()

export interface PageHeaderProps {
  title?: string
  description?: string
  showBack?: boolean
  backPath?: string
  bordered?: boolean
}

const router = useRouter()

function handleBack(): void {
  emit('back')
  if (props.backPath) {
    void router.push(props.backPath)
  }
  else {
    router.back()
  }
}
</script>

<template>
  <div
    class="flex flex-wrap items-center justify-between gap-4 rounded-xl bg-container p-5 shadow-sm"
    :class="bordered ? 'border border-line' : ''"
  >
    <div class="min-w-0 flex flex-1 items-center gap-4">
      <slot v-if="showBack" name="back-button">
        <NButton
          circle
          secondary
          size="medium"
          class="shrink-0 transition-colors hover:text-primary"
          @click="handleBack"
        >
          <template #icon>
            <slot name="back-icon">
              <DynamicIcon name="i-tabler-arrow-left" :size="18" class="text-text-2" />
            </slot>
          </template>
        </NButton>
      </slot>

      <div class="min-w-0 flex-1">
        <slot>
          <div class="flex flex-wrap items-center gap-3">
            <h2 v-if="title || $slots.title" class="m-0 truncate text-xl text-text-1 font-bold">
              <slot name="title">
                {{ title }}
              </slot>
            </h2>
            <slot name="title-extra" />
          </div>

          <div v-if="description || $slots.description" class="mt-1">
            <slot name="description">
              <p class="m-0 text-sm text-text-3 leading-relaxed">
                {{ description }}
              </p>
            </slot>
          </div>
        </slot>
      </div>
    </div>

    <div v-if="$slots.actions || $slots.extra" class="flex shrink-0 items-center gap-3">
      <slot name="actions">
        <slot name="extra" />
      </slot>
    </div>
  </div>
</template>
