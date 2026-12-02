# ScienceDaily 长文模拟器性能采样（2026-12-02）

## 环境与流程

- 独立 HarmonyOS 7.0.0(26.0.0) 手机模拟器 `Codex_Rss_Acceptance`，hdc `127.0.0.1:5557`；未使用真机或原有 `5555` 实例。
- 从发现目录订阅 ScienceDaily，预览到 60 篇文章；进入该源并打开“New drug burns fat even on a diet packed with fat and sugar”。Reader 展示多段源站正文；[滚动截图](reader-scrolled.jpeg)证明本次阅读内容超出 RSS 简介。
- 首轮 45 秒在无窗口实例运行 SmartPerf，随后冷启动同一独立实例并显示窗口。两轮 `-f` 帧率均全为 0，单独 `SP_daemon -ohtestfps 5` 也全为 0。两种模式都没有可用的 FPS 证据。
- 有窗口实例运行 `SP_daemon -N 90 -PKG com.xiaohuihu.rss -r -t`，前约 50 秒执行 10 次上下滚动，余下时间停留在 Reader；[90 秒原始 CSV](reader-90s.csv)。另有 [有窗口 20 秒 FPS/PSS 原始 CSV](reader-visible-20s.csv)。

## 观测

SmartPerf PSS 单位按 KiB 换算为 MiB。90 个 1 秒样本的 PSS 最小 282.6、峰值 332.1、末值 317.5 MiB；ArkTS 堆 PSS 峰值 27.2、末值 14.3 MiB；原生堆 PSS 峰值 139.1、末值 138.5 MiB。前 30 秒 PSS 中位数 286.1 MiB，后 30 秒中位数 324.0 MiB。本轮随长文滚动和缓存增加而上升，后段有回落，无法据此判定泄漏或长期上限。

20 秒有窗口采样的 FPS 20/20 个值均为 0，刷新率为空。不能将 0 解释为应用实际不出帧；截图与界面层级显示 Reader 正常渲染，滚动操作成功。由于无有效帧数据，本轮不评价流畅度，也不与此前真机万篇列表测试比较。

## 未覆盖与后续条件

ScienceDaily 本文没有确认图片加载；未隔离其冷缓存、网络波动和图片解码成本。模拟器样本不能代替真机 GPU/内存验收。

## NASA 真实图片与应用级冷/热 Reader 缓存

同一独立模拟器从内置目录订阅 NASA，打开“What’s Up: December 2026 Skywatching Tips from NASA”。Reader 中的 Europa Clipper 与地球插图可见，菜单显示“正文和图片可离线阅读”。在该模拟器清除这篇的离线副本，菜单变为“下载此文章供离线阅读”；强制停止并重新启动应用后再次打开，图片可见且菜单回到“正文和图片可离线阅读”。随后再次强制停止并重开缓存版本，图片仍可见。[冷 Reader 截图](nasa-reader-cold.jpeg)、[热 Reader 截图](nasa-reader-warm.jpeg)。

两次均在应用启动后以 `SP_daemon -N 25 -PKG com.xiaohuihu.rss -r -t` 采样，期间进入同一篇文章并等待图片显示。[冷 Reader 原始 CSV](nasa-reader-cold-25s.csv)、[热 Reader 原始 CSV](nasa-reader-warm-25s.csv)。冷 Reader 的 PSS 首值/峰值/末值为 229.6/281.2/275.0 MiB；热 Reader 为 226.8/285.2/284.8 MiB。两轮采样不是并行对照，进程后台工作、系统缓存和网络状态均未严格隔离；不能把峰值差解释为缓存带来的性能收益。

“冷”仅表示本篇应用 Reader 副本已清除且进程重启。没有清理操作系统 HTTP/图片缓存，也没有记录图片请求命中率；本轮证据只支持可见图片与应用 Reader 状态一致。整机断网图片可用性及有效 FPS 仍待补测。
