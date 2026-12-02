/*
 * PreferencesConstants.ets — 偏好库（@ohos.data.preferences）的库名与 key。
 *
 * key 是纯逻辑字符串，集中在这里，避免在读写两端各写一遍。
 */
export class PreferencesConstants {
  static readonly STORE_NAME: string = 'hds_app_settings_v1';
  static readonly KEY_THEME_MODE: string = 'themeMode';
  /** 主题色：#RRGGBB（默认品牌蓝）。 */
  static readonly KEY_THEME_COLOR: string = 'themeColor';
  static readonly KEY_LANGUAGE_MODE: string = 'languageMode';
  static readonly KEY_MATERIAL_TYPE: string = 'materialType';
  static readonly KEY_MATERIAL_LEVEL: string = 'materialLevel';
  /** 全局背景图（语义 id）。 */
  static readonly KEY_BACKGROUND_KIND: string = 'backgroundKind';
  /** 自定义全局背景图的沙箱路径。 */
  static readonly KEY_BACKGROUND_IMAGE_PATH: string = 'backgroundImagePath';
  /** 标题栏是否随内容滚动（动态隐藏标题栏）。 */
  static readonly KEY_TITLE_BAR_SCROLL: string = 'titleBarScrollsWithContent';
  static readonly KEY_STATUS_BAR_SCROLL: string = 'statusBarScrollsWithContent';
  /** 自动刷新间隔（'off' | '15' | '30' | '60'）。 */
  static readonly KEY_AUTO_REFRESH: string = 'autoRefresh';
  /** 阅读排版：正文字号档位。 */
  static readonly KEY_READER_KEEP_SCREEN_ON: string = 'readerKeepScreenOn';
  static readonly KEY_READER_FONT: string = 'readerFont';
  /** 正文字号倍数（连续值）。 */
  static readonly KEY_READER_FONT_SCALE: string = 'readerFontScale';
  /** 正文行距倍数（连续值）。 */
  static readonly KEY_READER_LINE_SCALE: string = 'readerLineScale';
  /** 阅读排版：正文行距档位。 */
  static readonly KEY_READER_LINE: string = 'readerLine';
  /** 阅读排版：字体族。 */
  static readonly KEY_READER_FAMILY: string = 'readerFontFamily';
  /** 阅读排版：栏宽。 */
  static readonly KEY_READER_WIDTH: string = 'readerWidth';
  /** 阅读排版：对齐。 */
  static readonly KEY_READER_ALIGN: string = 'readerAlign';
  /** 阅读主题。 */
  static readonly KEY_READER_THEME: string = 'readerTheme';
  /** 中文首行缩进：'off' | 'two'。 */
  static readonly KEY_READER_INDENT: string = 'readerIndent';
  /** 详情页预取下一篇正文（WiFi 下）。 */
  static readonly KEY_PREFETCH_READER: string = 'prefetchReader';
  static readonly KEY_OFFLINE_ENABLED: string = 'offlineEnabled';
  static readonly KEY_OFFLINE_WIFI_ONLY: string = 'offlineWifiOnly';
  static readonly KEY_OFFLINE_FEED_IDS: string = 'offlineFeedIds';
  static readonly KEY_OFFLINE_GROUPS: string = 'offlineGroups';
  static readonly KEY_DISCOVER_CATALOG: string = 'discoverCatalogV1';
  static readonly KEY_DISCOVER_CATALOG_AT: string = 'discoverCatalogAt';
  /** 本机删除的精选源归一化地址；独立于在线目录，不参与同步。 */
  static readonly KEY_DISCOVER_DELETED: string = 'discoverDeletedSourcesV1';
  /** 新文章通知开关。 */
  static readonly KEY_NOTIFY_NEW: string = 'notifyNewArticles';
  static readonly KEY_IMMERSIVE_ON: string = 'immersiveOn';
  /** 首页列表排序：true = 最新在前。 */
  static readonly KEY_LIST_NEWEST_FIRST: string = 'listNewestFirst';
  /** 首页列表分组方式：'none' | 'feed' | 'date'。 */
  static readonly KEY_LIST_GROUP_MODE: string = 'listGroupMode';
  /** 首页筛选：'all' | 'unread' | 'starred'。 */
  static readonly KEY_HOME_FILTER: string = 'homeFilter';
  /** 上次停留的页签下标（阅读 / 订阅源 / 设置 …）。 */
  static readonly KEY_LAST_TAB: string = 'lastTabIndex';
  /** 列表行样式：'text' | 'thumb' | 'card'。 */
  static readonly KEY_ROW_LAYOUT: string = 'listRowLayout';
  /** 摘要行数：'1' | '2' | '3'。 */
  static readonly KEY_SUMMARY_LINES: string = 'listSummaryLines';
  /** 列表密度：'compact' | 'standard' | 'relaxed'。 */
  static readonly KEY_LIST_DENSITY: string = 'listDensity';
  /** 归档规则：'off' | '7' | '14' | '30' | '90'（已读且超过该天数的文章不进主列表）。 */
  static readonly KEY_ARCHIVE_RULE: string = 'archiveRule';
  /** 详情页阅读模式：'reader' = 阅读器，其它 = 原文。 */
  static readonly KEY_READER_VIEW_MODE: string = 'readerViewMode';
  /** 只能靠 JS 渲染的站点（host 列表，JSON 数组）：再次打开直接进网页原文。 */
  static readonly KEY_READER_SITE_MODES: string = 'readerSiteModes';
  /** 内容规则版本（正文提取 / 摘要清洗）：小于当前版本时启动跑一次性回填。 */
  static readonly KEY_CONTENT_RULES_VERSION: string = 'contentRulesVersion';
  static readonly KEY_POINT_LIGHT: string = 'pointLightEnabled';
  static readonly KEY_GRIP_ENABLED: string = 'gripEnabled';
  static readonly KEY_ANTI_PEEP_ENABLED: string = 'antiPeepEnabled';
  /** App logo 变体（语义 id）。 */
  static readonly KEY_LOGO_KIND: string = 'logoKind';
  /** RSS 订阅源列表（JSON 数组字符串；v10 起仅作 RDB 的镜像备份）。 */
  static readonly KEY_RSS_FEEDS: string = 'rssFeeds';
  /** v10 订阅源已完成「偏好库 → RDB」迁移：此后 RDB 空即代表用户删光，不再复活旧数据。 */
  static readonly KEY_FEEDS_MIGRATED: string = 'feedsMigrated';
  /** 上次写 RDB 失败时置位：偏好库镜像比库新，下次开库需回灌。 */
  static readonly KEY_FEEDS_MIRROR_DIRTY: string = 'feedsMirrorDirty';
  /** 保留策略：'forever' | 'days' | 'unread'（是否删除本地文章）。 */
  static readonly KEY_RETENTION_MODE: string = 'retentionMode';
  /** 保留天数档位：'30' | '90' | '365'（仅 days 模式生效）。 */
  static readonly KEY_RETENTION_DAYS: string = 'retentionDays';
  /** 最近一次自动保留清理的时间戳（6 小时节流用）。 */
  static readonly KEY_LAST_RETENTION_RUN: string = 'lastRetentionRun';
  /** 搜索历史（JSON 字符串数组，最多 20 条，最新在前）。 */
  static readonly KEY_SEARCH_HISTORY: string = 'searchHistory';
  /** 远端服务自动同步间隔（'off' | '15' | '30' | '60'；默认关）。 */
  static readonly KEY_REMOTE_AUTO_SYNC: string = 'remoteAutoSync';
  /** 跨源去重总开关（默认开；关闭后只影响新入库文章，已有合并组保持现状）。 */
  static readonly KEY_DEDUPE_ENABLED: string = 'dedupeEnabled';
  /** 自定义分享模板（JSON 数组：id / name / content / sort）。 */
  static readonly KEY_SHARE_TEMPLATES: string = 'shareTemplates';
  /** 最近一次自动快照的日期（yyyyMMdd），避免同一天重复生成。 */
  static readonly KEY_LAST_SNAPSHOT_AT: string = 'lastSnapshotAt';
  // ---- 通知策略（免打扰 / 摘要 / 关键词） ----
  /** 免打扰开关（默认开）。 */
  static readonly KEY_NOTIFY_DND_ENABLED: string = 'notifyDndEnabled';
  /** 免打扰开始时间（当天第几分钟，0–1439；默认 1380 = 23:00）。 */
  static readonly KEY_NOTIFY_DND_START: string = 'notifyDndStart';
  /** 免打扰结束时间（当天第几分钟，0–1439；默认 480 = 08:00）。 */
  static readonly KEY_NOTIFY_DND_END: string = 'notifyDndEnd';
  /** 每日摘要开关（默认关）。 */
  static readonly KEY_NOTIFY_DIGEST_ENABLED: string = 'notifyDigestEnabled';
  /** 每日摘要触发小时（0–23；默认 20）。 */
  static readonly KEY_NOTIFY_DIGEST_HOUR: string = 'notifyDigestHour';
  /** 全局通知关键词（JSON 字符串数组，最多 20 条）。 */
  static readonly KEY_NOTIFY_KEYWORDS: string = 'notifyKeywords';
  /** 免打扰期间待通知队列（JSON：`[{articleId, feedId, at}]`，最多 50 条）。 */
  static readonly KEY_NOTIFY_QUEUE: string = 'notifyQueue';
  /** 最近一次发送每日摘要的本地日期（YYYY-MM-DD）。 */
  static readonly KEY_NOTIFY_LAST_DIGEST: string = 'notifyLastDigest';
  // ---- 正文翻译（服务端点与开关；API Key 在 Asset Store） ----
  /** 联网翻译开关（默认关）。 */
  static readonly KEY_TRANSLATE_ENABLED: string = 'translateEnabled';
  static readonly KEY_TRANSLATE_AI_ENDPOINT: string = 'translateAiEndpoint';
  static readonly KEY_TRANSLATE_AI_MODEL: string = 'translateAiModel';
  /** 翻译目标语言：'auto' | 'zh' | 'zh-hant' | 'en' | 'ja' | 'de' | 'fr' | 'es'。 */
  static readonly KEY_TRANSLATE_TARGET_LANG: string = 'translateTargetLang';
  // ---- 发现与推荐 ----
  /** RSSHub 实例根地址（发现页路由助手）。 */
  static readonly KEY_RSSHUB_BASE: string = 'rsshubBase';
  /** 本地诊断记录开关（启动 / 抓取耗时；默认开）。 */
  static readonly KEY_DIAGNOSTICS_ENABLED: string = 'diagnosticsEnabled';
  // ---- 云同步（第一批：本机 Mock 后端，不联网） ----
  /** 云同步开关（默认关：关闭时所有数据只在本机）。 */
  static readonly KEY_CLOUD_SYNC_ENABLED: string = 'cloudSyncEnabled';
  /** 本机节点 id（冲突平局时用来收敛，首次使用时生成）。 */
  static readonly KEY_CLOUD_SYNC_NODE_ID: string = 'cloudSyncNodeId';
  /** 上次同步完成时间（毫秒；0 = 从未同步）。 */
  static readonly KEY_CLOUD_SYNC_LAST_AT: string = 'cloudSyncLastAt';
  /** 上次同步自动合并（两端都改过）的条数。 */
  static readonly KEY_CLOUD_SYNC_LAST_CONFLICTS: string = 'cloudSyncLastConflicts';
  /** 上次同步自动合并的记录概要（JSON 数组：key / kind / fields）。 */
  static readonly KEY_CLOUD_SYNC_CONFLICT_DETAILS: string = 'cloudSyncConflictDetails';
  /** 每日自动快照后是否顺带写一次云空间备份（默认开）。 */
  static readonly KEY_CLOUD_AUTO_BACKUP: string = 'cloudAutoBackup';
  /** 仅 Wi-Fi 同步（默认开：自动同步不走蜂窝流量）。 */
  static readonly KEY_CLOUD_SYNC_WIFI_ONLY: string = 'cloudSyncWifiOnly';
  /** 同步目标：'mock'（本机模拟，默认）/ 'cloud'（华为云空间端云数据同步）。 */
  static readonly KEY_CLOUD_SYNC_BACKEND: string = 'cloudSyncBackend';
  /** Mock 后端库（模拟远端记录；只在开启同步后读写）。 */
  static readonly KEY_CLOUD_SYNC_MOCK_DB: string = 'cloudSyncMockDb';
  /** 已添加的服务卡片 formId 列表（JSON 字符串数组；改主题色时定向刷新）。 */
  static readonly KEY_WIDGET_FORM_IDS: string = 'widgetFormIds';
  /** 离线任务结果与待重试文章 id；仅本机，不进入备份与同步白名单。 */
  static readonly KEY_OFFLINE_LAST_RUN: string = 'offlineLastRun';
}
