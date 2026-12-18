/** PC 异步失败提示；false 表示由调用方自行处理。 */
export interface RequestFeedbackOptions {
  /** 默认显示 Notification；可关闭或替换同步错误处理。 */
  onError?: false | ((error: unknown) => void)
}
