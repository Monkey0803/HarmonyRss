# 源级失败退避与功能界面补验（2026-12-02）

## 实现与策略

- 复用前后台抓取服务，新增纯策略 `FeedFetchPolicy`：连续失败后等待5、10、20、40分钟，指数递增，最长24小时；有效自动抓取间隔和失败退避取较晚的截止时间。停用源不请求；显式手动刷新与立即重试可绕过等待。冷启动保留健康源即时更新，失败源遵守持久化退避。
- 有效feed响应及304清零失败次数；空解析结果在前后台均计失败。最近请求结束时间只在本机RDB/兼容镜像保存，不扩展备份或云同步实体。v10旧表幂等补列并升级v11。
- 前后台每源请求结束即按行写入健康状态；后台轮到每个源前按ID只读对应行并吸收最新状态，旧前台全表保存保留后台较新状态。按时间拒绝旧回写，同时允许系统时钟回拨后的探测恢复。前台回到前台的调度也复用源级门控，包括全局关闭但单源明确设置间隔的覆盖。
- 启动时全部源均在等待，也会建立调度基准，等待结束后可恢复自动请求。

## 可重复验证

视觉站点可用 `node tools/tests/feed-fetch-fixture.cjs` 重放：模拟器访问 `http://10.0.2.2:18796/site-wide` 或 `/site2`，它们提供C/D候选；`/bad*`初始503，主机请求`/ready`后恢复；`/feed-b`初始503，`/recover-b`后恢复。正文固定8秒响应、无图片。仅在隔离实例使用；`Ctrl+C`结束服务。

本机命令：

```sh
node tools/tests/feed-fetch-backoff.cjs
node tools/tests/feed-fetch-orchestration.cjs
node tools/tests/functional-correctness.cjs
node tools/check-i18n.mjs
```

10组策略/SQLite场景、4组实际前后台编排场景、27组既有生产服务回归通过。包含旧库补列/幂等、等待上限/精确边界、手动绕过、重启镜像、旧快照回写、时钟回拨、单源仅查询对应行；编排覆盖“全部源启动时退避→到期回前台”、全局关闭时的源间隔覆盖、等待A期间前台更新B后后台跳过B、非feed响应落盘。

DevEco CLI主包、测试包构建通过（含ArkTS编译）；项目CodeLinter为0错误、1条既有ResponsiveContent建议；i18n七目录1219键覆盖及占位符检查通过。`arkts_check`终端不可用，不冒称独立检查通过。

手机模拟器首轮收束候选全量586项通过，新增8项FeedFetchPolicy设备用例包含指数上限、正常间隔、手动/停用、成功重置、旧数据、回拨及镜像往返。初次全量运行在既有SearchPerf的连续同步造数阶段触发THREAD_BLOCK_6S，保留失败记录；测试夹具改为100条一批、每批让出UI线程，万篇总量与查询断言不变，随后全量通过。测试包运行后重装主包。

## 手机模拟器交互与视觉

隔离实例 `Codex_Rss_Optimization`，HarmonyOS 7.0.0(26.0.0)，1320×2232、默认density3；没有操作已有真机资料。大字体通过系统关怀模式滑块6启用3.2倍，默认字号通过系统字体滑块2恢复。UI图片是本轮增量候选的实际截图，配套JSON为当次布局树；不将截图矩阵推广为所有页面已验收。

| 场景 | 操作与结果 | 证据 |
| --- | --- | --- |
| 备份部分完成 | 测试包专用VisualAcceptanceAbility直接渲染生产BackupResultCard，固定六位计数、四类新增统计及2条失败；默认德语曾挤出时间，改为纵排标题后复验 | [历史失败](phone-backup-dark-de.jpeg)、[默认浅色修复](phone-backup-light-de-default.jpeg) |
| 大字体备份结果 | 德语深色/浅色、3.2倍；长提示换行，末项失败2可滚动到达；点击Toggle result后标题变“最近结果”、失败行消失，计数保持 | [深色顶部](phone-backup-dark-de-3.2-top.jpeg)、[深色末项](phone-backup-dark-de-3.2-bottom.jpeg)、[浅色](phone-backup-light-de-3.2.jpeg) |
| 批量多候选 | 德语深色3.2倍，输入/site2和/bad2；候选未选时订阅禁用，选择C后只添加C，503失败保留；恢复/bad2后单项重试并确认成功。大字横排按钮挤压已改纵排，取消/订阅完整可点 | [历史按钮挤压](phone-batch-3.2-before.jpeg)、[纵排禁用状态](phone-batch-3.2-footer-fixed.jpeg)、[单项重试](phone-batch-3.2-retry.jpeg) |
| 单源设置与退避 | 长取值溢出后复用SettingIconTitle并在大字体纵排，取值胶囊扩展整行且不限行数，德语完整显示；源B设15分钟覆盖，展示最早重试时间，等待中点击立即重试仍发送请求并延长等待；强制停止/重启期间/feed-b请求计数2→2；恢复端点后立即重试变健康，失败/等待提示消失 | [最终设置布局](phone-source-policy-de-3.2-final.jpeg)、[等待与重试](phone-health-de-3.2-final.jpeg)、[恢复健康](phone-health-de-3.2-recovered.jpeg)、[默认浅色](phone-health-light-default-final.jpeg) |
| 离线停止与续传 | 德语深色3.2倍，旧下载行重复文案挤压标题，改用统一ActionSettingRow并独立进度。清理本模拟器可再生正文缓存后手动准备6篇；8秒慢正文期间点停止，仅当前1篇完成，剩5；点击重试仅请求余5，结果正文5、失败0、未处理0 | [历史挤压](phone-offline-de-3.2-before.jpeg)、[停止结果](phone-offline-de-3.2-stopped.jpeg)、[续传中](phone-offline-de-3.2-resuming.jpeg)、[续传完成](phone-offline-de-3.2-complete.jpeg) |

备份展示夹具只在ohosTest包注册，不写业务数据，不把它称作真实部分失败恢复验收；导入失败隔离逻辑由生产服务注入回归覆盖。正文站点故意慢响应或503，不等同于整机断网。图片不由正文计数推断完成。

本轮向专用手机模拟器新增C和/bad2两个测试源，保留原4源及文章；正常公开源刷新新增的文章保留。为离线控制验证清理过该模拟器非收藏正文缓存，B/Recovered的6篇测试正文已重下。单源B间隔已恢复跟随全局；应用主题/语言恢复跟随系统，系统关怀关闭、标准字体/标准粗细/默认显示缩放恢复。最后重装并冷启主包，保留截图。

## 原生平板补验

新建隔离实例 `Codex_Rss_Optimization_Tablet`，HarmonyOS 7.0.0(26.0.0)，2880×1920px。DMS实测VirtualPixelRatio=2，原生全屏1440×960vp；不是手机兼容缩放。WMS/DMS和本轮实例配置一并保存。

- 备份生产卡片夹具：默认德语浅/深色，长标题、时间、六位计数及失败行完整，点击Toggle result后成功标题及失败行变化正确。[浅色部分完成](tablet-backup-light-de.jpeg)、[浅色成功](tablet-backup-light-de-success.jpeg)、[深色部分完成](tablet-backup-dark-de.jpeg)。这是组件展示，不扩展成真实恢复流程通过。
- 真实主包批量流程：/site-wide提供C与长标题D，/bad-wide提供单候选Recovered；未选多候选时禁用提交，显式选择D后按钮可用；确认后订阅数2→4、未读30→36，只有D与Recovered新增，C未添加。[未选](tablet-batch-candidates.jpeg)、[选择D](tablet-batch-selected.jpeg)、[新增结果](tablet-batch-added.jpeg)。
- 三栏中的真实单源设置：长标题D、策略行、离线开关和健康状态完整。[单源设置](tablet-source-settings.jpeg)。随后只给Recovered开启单源离线，自动下载仍关闭。
- 真实主包离线流程：手动准备3篇，在8秒慢正文期间停止，仅1篇完成、2篇剩余；点击重试仅请求余2篇，结果正文2、失败0、未处理0。[完成](tablet-offline-complete.jpeg)、[进度与停止入口](tablet-offline-progress.jpeg)、[停止结果](tablet-offline-stopped.jpeg)、[续传中](tablet-offline-resuming.jpeg)。

本轮专用平板画面未见历史另一实例的蓝/粉GPU残影，只把本轮截图内界面判为通过，不覆盖历史实例或真机的全画面验收。没有改变平板系统字号/显示缩放；测试包展示完成后已重装主包并冷启，[最终主包](tablet-main-final.jpeg)。手机及平板最后均停止专用实例，保留数据供复验。

## 设备边界

真机浏览器分享、实际读屏播音、媒体/来电/耳机中断、真实计费网络、整机断网、WorkScheduler长周期、电量/有效FPS、手机横屏及同账号双设备T011继续待验收。没有以单模拟器或内存后端代替双设备端云收敛。长时间失败上限采用确定性时间测试，不声称进行了24小时真实后台观察。


## 收束说明

本次基线由de9a9c9推进到另一个任务独立提交的edb63a4；本次不重复提交其备份恢复实现。最终可选取值展开和单源按ID读取均重新构建、静态检查及回归，手机3.2倍德语浅色截图再次复验取值完整。592项最新基线整合结果、主包/测试包sha256与主包重装见[构建指纹](build-artifacts.txt)和[设备记录](device-suite.txt)；初次压测夹具超时记录保留在[初次运行](device-suite-initial-failed.txt)。
