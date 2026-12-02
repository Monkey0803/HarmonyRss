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

未确认本文有真实图片在 Reader 中成功加载；未隔离冷缓存、网络波动和图片解码成本。后续选择可稳定显示多张真实图片的文章，记录冷/热缓存条件、图片请求和渲染证据，并在能输出有效 FPS 的环境重测滚动。模拟器样本不能代替真机 GPU/内存验收。
