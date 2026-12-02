# 卡片深浅色与排序按钮验证

日期：2026-12-02。实现基线：`d1a5dde`。本记录随本次修复一并提交；工作区同时存在其他任务的修改，未回退或纳入本次验证。

## 实现

- `WidgetThemeColors` 复用 `ThemeColorMath` 一次生成浅色、深色强调色。周期/手动刷新和主题色定向推送共用这一实现，保留旧 `themeAccent` 字段兼容已有渲染器。
- 两种卡片都用 `WidgetAccentText`，普通卡片的装饰线用 `WidgetAccentLine`。两层文字/线条拥有相同几何，透明度直接绑定 base/dark 的互补资源，由卡片宿主切换；不会因提供方退出而失去配色更新。无数据时使用资源品牌色，文字外层提供唯一无障碍标签，内层不独立聚焦。
- 订阅源文章页排序按钮改用 `font_size_action=14fp`、Medium，最小高度复用 `UiMetrics.controlHeight`，标签允许换行。排序逻辑保持原实现。

选用资源驱动显示的依据：本机 SDK 的 `opacity(number | Resource)` 标记支持卡片；[官方媒体查询文档](https://developer.huawei.com/consumer/en/doc/HarmonyOS-Guides/arkts-layout-development-media-query/)限定卡片仅支持宽高查询。提供方的配置回调只在存活时触发，不能单独覆盖提供方退出后的场景。

## 构建和测试

| 项目 | 结果 | 证据 |
| --- | --- | --- |
| 修复前调用链 | 失败于缺少浅色强调色字段的断言 | [before.txt](before.txt) |
| 修复后调用链 | 新增/旧卡补登记、去重、并发和主题推送通过；新增断言验证初次刷新和定向推送都携带深浅配色 | [call-chain.txt](call-chain.txt)，脚本复用上一轮 [widget-regression.cjs](../2026-12-02-agents-fixes/widget-regression.cjs) |
| 设备单测 | WidgetThemeColors：Tests run: 4, Failure: 0, Error: 0, Pass: 4。覆盖自定义颜色对比度、应用模式独立性、旧字段及无效输入 | [device-tests.txt](device-tests.txt) |
| 主包/测试包 | ArkTS编译、打包、签名均成功 | [主包](build-main.txt)、[测试包](build-tests.txt) |
| CodeLinter | 0 error，1条原有ResponsiveContent warning | [lint.json](lint.json) |
| V2/空白检查 | V2回归、git diff --check通过 | [v2-check.txt](v2-check.txt) |
| 独立源码复审 | 通过；包含卡片参数、无障碍标签、资源切换及排序字号 | 源码复审未替代设备验证 |

本机并发构建曾导致工作区HAP在签名时不完整。本轮最终改为 `/tmp/harmonyrss-widget-theme-20261202/project` 独立快照：基线归档加本任务文件，测试聚合仅增加本套用例；依赖物理复制到快照，避免跨目录依赖记录遗漏。最初使用外部依赖符号链接时，测试变体因缺Hypium记录退出；修正隔离依赖并重新构建后，设备测试4/4通过。没有把这些失败候选记为通过。

测试后已恢复最终主包。最终安装与 [安装包/源码SHA-256](artifacts.json) 对应，记录见 [install-main.txt](install-main.txt)、[restore-main.txt](restore-main.txt)。验证完成时逐文件核对本任务源码与隔离快照一致，未将其他任务的源码验证结果混入。

## 手机模拟器验收

设备：Codex_Rss_Acceptance，HarmonyOS 7.0.0/API 26，`127.0.0.1:10612`。截图1320×2232，密度对应约440vp宽。卡片均通过桌面公开界面添加；系统深浅色和字体也通过设置界面修改。

| 场景 | 实际结果 | 证据 |
| --- | --- | --- |
| 普通2×4、互动2×2深色 | 停止提供方后切换系统深色，背景、强调色及装饰线同步改变，几何不变；切换后查询提供方PID为空 | [停止记录](provider-stop.txt)、[深色截图](screens/final-cards-dark.jpeg)、[布局树](screens/final-cards-dark.json) |
| 两种卡片回到浅色 | 恢复浅色与标准字体后，两种卡片内容和配色完整 | [浅色截图](screens/cleanup-cards.jpeg)、[布局树](screens/cleanup-cards.json) |
| 默认字号排序 | 按钮289×132px，即约44vp高；“最新在前”点击后变为“最早在前”，首条由12-02文章变为11-29文章 | [点击前](screens/sort-default-before.jpeg)、[点击后](screens/sort-default-after.jpeg)及同名JSON |
| 特大字体排序 | 系统字号滑块从2改5（特大，实际约1.45倍）；按钮375×147px，即约49vp高；完整显示且可切回最新文章 | [字号档位](screens/font-largest.json)、[大字点击前](screens/sort-large-before.jpeg)、[点击后](screens/sort-large-after.jpeg)及同名JSON |
| 互动星标 | 实际点击到达提供方animate处理入口；requestOverflow返回801，未把溢出动画记为通过 | [平台限制](limitations.txt) |
| 宽屏尝试 | 模拟器旋转及解锁旋转后截图仍为1320×2232，未取得宽屏窗口；不标为宽屏通过 | [旋转尝试](screens/sort-wide.jpeg) |

自定义 `#102033`、`#CAD0F9` 等颜色的双模式对比度由设备单测覆盖；本轮桌面实测使用原有默认主题色，没有修改系统色板的隐藏历史。无障碍唯一标签已做源码复核，未宣称验证读屏音频。未扩展为全App、所有语言或真机验收。

## 恢复与验收边界

两张临时卡片已逐一确认移除，见[清理结果](screens/cleanup-complete.jpeg)及同名JSON；没有删除订阅或文章。字体已恢复到原标准档（滑块2），显示缩放与粗细保持原值；系统浅色已恢复，旋转锁定恢复到初始蓝色启用态，见[恢复后的面板](screens/rotation-final.jpeg)。模拟器的横屏和溢出动画能力限制未冒称通过；最终退出前的再次启动检查遇到HDC响应超时，因此启动通过依据前面已成功的主包运行和排序交互，不把这次超时归为已复现的应用崩溃。

布局树提取的透明度与按钮几何对照见 [device-analysis.json](device-analysis.json)。

## 复现

从项目根目录执行调用链及V2回归：

```sh
node docs/qa/2026-12-02-agents-fixes/widget-regression.cjs
node docs/qa/2026-12-02-agents-fixes/check-v2-regression.cjs
```

在独立快照目录分别构建 `entry@default` 和 `entry@ohosTest`，不能依赖同一模块逗号分隔target生成两个包。测试命令：

```sh
hdc -t 127.0.0.1:10612 install -r entry/build/default/outputs/ohosTest/entry-ohosTest-signed.hap
hdc -t 127.0.0.1:10612 shell aa test -b com.xiaohuihu.rss -m entry_test -s unittest OpenHarmonyTestRunner -s class WidgetThemeColors -s timeout 60000
# 无论用例成败，均恢复主包：
hdc -t 127.0.0.1:10612 install -r entry/build/default/outputs/default/entry-default-signed.hap
```

截图和布局树可用 [capture-ui.py](capture-ui.py) 的 `capture <名称>` 采集；默认仅操作本次专用模拟器。
