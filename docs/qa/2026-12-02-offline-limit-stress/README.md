# 生产 200 MB 离线边界压力测试（2026-12-02）

## 环境与方法

仅在独立 HarmonyOS 7.0.0(26.0.0) 手机模拟器 `Codex_Rss_Acceptance`（hdc `127.0.0.1:5557`）运行；未使用真机或原有 `5555` 实例。为避免每次常规测试都写入约 200 MB，测试代码以 [手动夹具](OfflineLimit.test.ets) 留档；运行时临时替换 `entry/src/ohosTest/ets/test/OfflineLimit.test.ets`，完成后恢复原文件并重建测试 HAP。

夹具先读取实际 Reader 缓存字节数，在测试库插入两篇小文章，然后使用 SQLite `CAST(zeroblob(?) AS TEXT)` 给第一篇临时填充到 **200 × 1024 × 1024 − 256 字节**。调用生产默认阈值的 `OfflineDownloadService.prepareArticle` 下载第二篇完整 feed 正文，断言返回 `none`、`atLimit=true`、第二篇缓存状态仍为 `none`、总字节数保持在阈值下 256 字节。`finally` 删除两篇测试文章，确认缓存字节数回到测试前，并执行 `VACUUM`。

## 结果与清理

- 手动夹具所在测试 HAP 构建成功，独立模拟器报告 `Tests run: 558, Failure: 0, Error: 0, Pass: 558`。其中生产阈值用例通过，测试文章及其约 200 MB 填充已清理。
- `VACUUM` 后独立模拟器 `entry_test/rdb/harmony_rss.db` 为 240 KiB，主模块 `entry/rdb/harmony_rss.db` 为约 1.5 MiB。两者是不同模块数据目录，压力数据未写入主模块库。
- 恢复常规测试文件后，重新构建并运行测试 HAP：`Tests run: 557, Failure: 0, Error: 0, Pass: 557`；随后重装主 HAP。

## 证据边界

数据库填充是合成文本，不是 200 MB 的实际图文抓取。测试证明生产默认数值边界、写入后超限回滚与数据清理；不证明长期多源下载的内存、磁盘吞吐或页面上的超限文案。那些场景仍需单独验收。
