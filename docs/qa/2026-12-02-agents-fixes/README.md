# AGENTS 排查问题修复与验证

日期：2026-12-02。基线：`f83ae1a957c85c983588291a23b510f0b62bdf03`，本记录随修复一并提交；日志已去除终端颜色码与行尾空白。

## 卡片登记与主题推送

- 在 RssWidgetAbility.refresh 公共入口先登记卡片，覆盖新增、周期及消息刷新；已有卡片下次刷新即可补登记。登记在数据库读取之前执行。
- 复用 WidgetFormStore，写入后等待 flush；add/remove 的完整读改写操作串行执行，list 等待已排队操作，防止多卡片并发补登记相互覆盖。
- 新增 WidgetFormStore.test.ets 并接入 List.test，测试仅使用唯一前缀的临时 ID，finally 中精确移除。

| 验证 | 结果与证据 |
| --- | --- |
| 原缺陷复现 | 基线源码执行 [调用链回归脚本](widget-regression.cjs)，失败于新增卡片登记断言，见 [修复前输出](widget-before.txt) |
| 调用链回归 | 执行真实 ETS 类转译后的代码，对 SDK/数据库提供桩；新增、旧卡补登记、消息刷新、去重、空 ID、主题推送、移除持久化、并发新增及登记/移除交错均通过，见 [修复后输出](widget-after.txt) |
| 模拟器真实偏好库 | Codex_Rss_Acceptance，HarmonyOS 7.0.0/API 26，`127.0.0.1:10612`；Tests run: 4, Failure: 0, Error: 0, Pass: 4，见 [设备结果](device-tests.txt) |
| 测试变体恢复 | 测试安装成功，结束后重装主包成功，解锁后主包 EntryAbility 启动成功，且 bundle 信息包含 RssWidgetAbility / ShareAbility，见 [测试包安装](install-test.txt)、[主包恢复](restore-main.txt)、[启动记录](startup.txt) |

调用链桩测试不等于真实桌面卡片视觉验收。本轮没有通过桌面添加卡片并人工切换主题色；已验证登记与推送调用链、真实偏好库重载及并发行为。存储队列保护同一进程内操作，不宣称提供跨进程分布式锁。

## V2 自查命令

- AGENTS 初筛使用 PCRE2，跳过注释与字符串；允许 V2 中的 BuilderParam，单独列出组件/BuilderParam 供上下文复核。
- 明确无匹配时 rg 退出码为1；静态初筛不能识别所有别名、模板插值及第三方实现，因此不再以空输出承诺完全符合V2。
- [回归脚本](check-v2-regression.cjs) 从当前 AGENTS 提取实际命令，扫描项目并验证12组正反例；全部通过，见 [输出](v2-check.txt)。当前两个 BuilderParam 分别属于 AppSheet 和 ResponsiveContent，均为 ComponentV2。

## 构建与静态检查

- 主包及 ohosTest HAP 构建通过，本轮主包及测试包 ArkTS 编译均成功，见 [主包构建日志](build-main-final.txt)及[测试包构建日志](build-final.txt)。构建保留既有 ArkTS/API 警告；独立 arkts_check 和 devecocli 不在 PATH，使用 DevEco 自带 Hvigor。
- CodeLinter：0 error、1 warn，为 ResponsiveContent 的既有 avoid-overusing-custom-component-check，见 [结果](lint-final.json)。
- check-i18n、check-discover-catalog、git diff --check 均通过。独立源码复审通过，并发覆盖发现项已修复复审。
- [安装包 SHA-256](artifacts.json) 对应本轮测试与恢复的实际文件。

## 复现命令

从项目根目录执行：

```sh
node docs/qa/2026-12-02-agents-fixes/widget-regression.cjs
node docs/qa/2026-12-02-agents-fixes/check-v2-regression.cjs

DEVECO_SDK_HOME=/Applications/DevEco-Studio.app/Contents/sdk JAVA_HOME=/Applications/DevEco-Studio.app/Contents/jbr/Contents/Home /Applications/DevEco-Studio.app/Contents/tools/node/bin/node /Applications/DevEco-Studio.app/Contents/tools/hvigor/bin/hvigorw.js --mode module -p module=entry@default -p product=default assembleHap -p buildMode=debug --no-daemon
DEVECO_SDK_HOME=/Applications/DevEco-Studio.app/Contents/sdk JAVA_HOME=/Applications/DevEco-Studio.app/Contents/jbr/Contents/Home /Applications/DevEco-Studio.app/Contents/tools/node/bin/node /Applications/DevEco-Studio.app/Contents/tools/hvigor/bin/hvigorw.js --mode module -p module=entry@ohosTest -p product=default assembleHap -p buildMode=debug --no-daemon

hdc -t 127.0.0.1:10612 install -r entry/build/default/outputs/ohosTest/entry-ohosTest-signed.hap
hdc -t 127.0.0.1:10612 shell aa test -b com.xiaohuihu.rss -m entry_test -s unittest OpenHarmonyTestRunner -s class WidgetFormStore -s timeout 60000
# 无论测试成功或失败，都必须恢复主包：
hdc -t 127.0.0.1:10612 install -r entry/build/default/outputs/default/entry-default-signed.hap
```

调用链脚本默认使用本机 DevEco 的 TypeScript 转译器，可通过 HARMONYRSS_TYPESCRIPT_PATH 指定其他安装路径；通过 HARMONYRSS_SOURCE_ROOT 可指向基线源码快照复现修复前失败。V2 回归需 rg 支持 PCRE2。
