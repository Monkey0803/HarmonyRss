# 同步冲突与离线合并模拟器记录（2026-12-02）

## 环境与方法

在独立 HarmonyOS 7.0.0(26.0.0) 手机模拟器 `Codex_Rss_Acceptance`（hdc `127.0.0.1:5557`）安装 `entry@ohosTest` HAP，通过 `OpenHarmonyTestRunner` 运行。未使用真机；测试结束重装 `entry@default` 主 HAP。

`SyncEngine.test.ets` 使用两个内存存储与内存后端模拟两端离线编辑和重新同步；`SyncMerge.test.ets` 验证字段时间戳、订阅源最后写入、删除墓碑及文章状态合并。它验证本地合并算法，不提供真实网络断开或华为账号云服务证据。

## 结果

- `entry@ohosTest` Debug HAP 构建成功。
- `OHOS_REPORT_RESULT: stream=Tests run: 553, Failure: 0, Error: 0, Pass: 553, Ignore: 0`；报告包含 `SyncEngine`、`SyncMerge`、`SyncCollector` 套件。
- 冲突用例保留本地“已读”和另一端“收藏”；两端离线分别修改后，经 B 同步、A 再同步，内存后端与两端均收敛为已读且收藏，待推送数为 0；重复运行不会制造新冲突结果。

## 未覆盖

模拟器整机断网、真实云端写入/拉取、两台同账号设备的自动收敛与耗时仍需按 `spec/cloud-data-sync/tasks.md` 的 T011 单独验收。
