# 三个备份恢复问题修复与验证

日期：2026-12-02。范围：订阅别名引用、文章批次失败统计、源级永久保留策略。不修改备份版本或正文缓存语义。

## 实现

1. `BackupFeedMapping` 复用 `feedMergeKey`，在订阅合并后将文章和规则的订阅引用映射到保留的本地订阅 ID。文章 ID 保持不变，因此高亮和标签关联仍使用原有文章 ID。不存在的订阅保持原引用，由现有依赖检查跳过；独立稍后读网页不受影响。
2. `BackupMergeCount.failed` 记录回滚批次的记录数，以及数据库不可用时无法恢复的记录数。失败批次不计入新增或更新，后续批次继续；`BackupImportApplier` 将失败数汇入 `BackupSummary.failed`，供既有“部分完成”界面分支使用。
3. 解析备份时保留合法 `retentionDays=-1`；其他负值继续降级为跟随全局。沿用现有源级保留值校验与合并策略，不覆盖已有本地源设置。

## 回归测试

修复前新增本机回归实际执行结果为 1 通过、4 失败：地址别名文章被跳过、回滚未上报失败、无数据库返回空成功、永久保留从 -1 变为 0。修复后：

- [本机新增回归](host-backup.txt)：5/5，通过实际 BackupImportApplier、FeedStore、BackupCodec、ArticleBackupRepository 和 SQLite 验证端到端统计；包括重试幂等、后续批次继续、缺失依赖与独立网页边界。
- [既有生产服务回归](host-existing.txt)：27/27。
- [模拟器测试原始输出](device-tests.txt)：BackupRestore / BackupCodec / BackupMerge 合计 31/31，Failure=0、Error=0；其中新增 BackupRestore 6 项。独立数据库 `backup_restore_regression.db` 使用真实 SQLite trigger 在第二条插入时 ABORT，验证首批 200 条回滚、失败数 200、后一批 1 条成功，移除 trigger 重试后 201 条全部存在。测试结束清空该测试表并关闭连接，不修改用户文章库。
- [V2 初筛](v2-check.txt)通过；[六种语言资源一致性](i18n.txt)通过。CodeLinter [结果](lint.json)为 0 错误、1 个已有 ResponsiveContent 警告。
- 独立代码审查通过；审查发现的旧回归 loader 缺少新依赖已补齐，并重跑 27 项通过。

运行本机测试：

```sh
node tools/tests/backup-restore.cjs
node tools/tests/functional-correctness.cjs
```

## 构建

工作区同时有其他任务修改，因此使用 HEAD `de9a9c9` 加本次修复的隔离副本 `/tmp/harmonyrss-backup-restore-20261202/project` 构建。共享 ArticleSchema 只带入 BackupMergeCount.failed；测试聚合器只增加 BackupRestore。其他任务的抓取退避、UI 和测试配置改动未纳入本次安装包。

- [主包构建](build-default.txt)：ArkTS 编译、打包、签名成功。
- [测试包构建](build-ohosTest.txt)：ArkTS 编译、打包、签名成功。
- [产物及源码 SHA-256](artifacts.json)记录实际验证版本。构建仍有既有弃用 API / 可抛异常等警告，未宣称零警告。

## 模拟器实际导入

设备：专用 Codex_Rss_Acceptance，`127.0.0.1:5555`，HarmonyOS 7.0.0 API26 / 7.0.0.107，1320×2232 手机模拟器。

先安装测试包跑用例，再依照 AGENTS 要求[重装主包](restore-main.txt)。随后通过浏览器从本机测试 HTTP 服务下载两份 [JSON 夹具](fixtures/backup-restore-qa-1.json)，使用主包“备份与恢复 → 导入备份”及系统文件选择器依次选择两份文件；整个导入过程未通过修改应用数据库伪造结果。

| 场景 | 实际结果 | 证据 |
| --- | --- | --- |
| 第一份备份 | 新增停用的测试订阅 `https://Backup-Restore.invalid/feed/` 及文章 1，保留策略为 -1 | [夹具 1](fixtures/backup-restore-qa-1.json)、[应用导入日志](device-log.txt) |
| 第二份等价地址备份 | 地址为 `https://backup-restore.invalid/feed`，新增订阅 0、文章 1、跳过 0 | [夹具 2](fixtures/backup-restore-qa-2.json)、[统计截图](second-import-result.jpeg)、[跳过数截图](second-import-counts.jpeg) |
| 强制停止再启动 | 只存在一个 BACKUP RESTORE QA 订阅，两篇文章均可见 | [订阅截图](sources-restarted.jpeg)、[文章截图](restored-articles.jpeg) |
| 恢复后的保留策略 | 源设置显示“保留文章：永久” | [截图](restored-retention.jpeg) |
| 清理 | 通过仅针对 BACKUP RESTORE QA 的删除确认，删除测试订阅及两篇测试文章，原 5 个订阅保留 | [清理后截图](cleanup-complete.jpeg) |

原有公开源在冷启动时正常同步，未读从测试开始的 119 自然增加到清理后的 123；未删除自然新增文章。删除操作按产品规则生成了保护快照，保留该快照以及浏览器下载的两份测试 JSON，便于复现。本机测试 HTTP 服务已停止；没有修改字体、主题、阅读或同步偏好。

## 验证边界

写入失败通过本机和模拟器独立 SQLite 数据库故障注入验证，并在本机真实导入编排中断言失败数传播；没有在主包用户数据库上制造磁盘故障，也未把“部分完成”标题的设备视觉显示标为通过。本次不涉及布局迁移，没有新增深浅色、大字体或宽屏视觉验收结论。云空间真实跨设备恢复未执行。

本记录随三个备份恢复修复及相关回归测试一并提交；工作区的其他任务改动保留，不纳入本次提交。未推送。
