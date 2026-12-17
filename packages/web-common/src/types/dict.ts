import type { ComputedRef, Ref } from 'vue'

/**
 * Dictionary item option preserving server fields and ordering.
 */
export interface DictItemOption {
  id: string
  value: string
  label: string
  parentId?: string
  status?: number
  sortOrder?: number
  [key: string]: unknown
}

export type DictCodes<Code extends string = string> = Code | readonly Code[]

export type DictMap<Code extends string = string> = Record<Code, DictItemOption[]>

/**
 * Batch dictionary fetcher injected by the host application.
 * Must return a map keyed by each requested dictionary code; failures must reject.
 */
export type DictFetcher = (codes: readonly string[]) => Promise<DictMap>

/**
 * Minimal reactive dictionary store contract consumed by `useDictRefs`.
 */
export interface DictSource {
  readonly dictMap: Readonly<Ref<Partial<DictMap>>>
  getDict: <Code extends string>(codes: DictCodes<Code>) => Promise<DictMap<Code>>
}

/**
 * Reactive dictionary handle returned by `useDictRefs`.
 * Control properties use a `$` prefix which cannot collide with valid dictionary codes.
 */
export type DictRefsResult<Code extends string> = {
  readonly [Key in Code]: ComputedRef<DictItemOption[]>;
} & {
  readonly $loading: ComputedRef<boolean>
  readonly $error: ComputedRef<unknown>
  readonly $reload: () => Promise<DictMap<Code>>
}
