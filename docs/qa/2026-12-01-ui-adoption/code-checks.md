# UI 规范迁移：代码检查

基线提交：`03a510e1ed7c06e78286ff19ad57c49e9f8ba412`。本轮代码尚未提交，安装包指纹见 [build-artifact.json](build-artifact.json)。设备截图对应的候选包版本单独记录，不将早期候选结果自动算作最终包结果。

| 检查 | 结果 | 证据与限制 |
| --- | --- | --- |
| 主包构建与ArkTS编译 | 通过 | [完整构建输出](build.txt)，CompileArkTS / PackageHap / SignHap成功；当前shell无独立arkts_check命令 |
| CodeLinter（entry/src/main/ets） | 0 error，1条既有warning | [lint.json](lint.json)：ResponsiveContent的avoid-overusing-custom-component-check；本轮修正该组件断点映射，warning与基线一致 |
| 改动资源引用 | 通过 | [静态检查结果](static-checks.json)：全部主模块.ets的app.float引用存在；文字资源显式fp，布局/图标资源不混作文字字号。UiMetrics读取带单位资源后先px2vp，再计算控件高度 |
| V2检查 | 无V1实现 | 原AGENTS正则会命中注释及V2组件内允许的BuilderParam；剔除注释并单独核对允许例外后，无禁止装饰器或容器 |
| 差异空白检查 | 通过 | git diff --check，无输出 |
| 独立代码审查 | 已处理发现项并复核通过 | 修复constraintSize覆盖、异步保存/清除锁定、二级页分组遗漏、Computed的非Trace依赖及窗口坐标换算；最新静态复核通过，设备结果另见报告 |
| 查找定位脚本 | 8项逻辑检查通过 | [执行结果](find-position-check.json)：默认/关怀键盘、无键盘、网页2倍缩放及各自无效索引；实际注入脚本经Node VM执行，DOM桩不能替代设备视觉 |
| 最终产物与清理审计 | 通过 | [最终审计](final-audit.json)：37份源码指纹无漂移、候选28 HAP与清单一致；文档链接0缺失，清理日志精确覆盖001–100且空标签页不含测试名称 |
| 设备视觉与交互 | 单独记录 | 代码检查不证明字号缩放、命中区域或布局验收通过，按设备证据逐项确认 |

## 可复现命令

项目目录下使用DevEco自带Node、SDK与JBR：

```sh
DEVECO_SDK_HOME=/Applications/DevEco-Studio.app/Contents/sdk JAVA_HOME=/Applications/DevEco-Studio.app/Contents/jbr/Contents/Home /Applications/DevEco-Studio.app/Contents/tools/node/bin/node /Applications/DevEco-Studio.app/Contents/tools/hvigor/bin/hvigorw.js --mode module -p module=entry@default -p product=default assembleHap -p buildMode=debug --no-daemon
node /Applications/DevEco-Studio.app/Contents/plugins/codelinter/run/index.js -c code-linter.json5 -f json -o /tmp/harmonyrss-ui-adoption-final-lint.json entry/src/main/ets
git diff --check
```

本轮未运行ohosTest测试HAP，未替换设备为测试变体；设备安装使用主包。UI尺寸与布局以真实交互验收，不新增只镜像尺寸常量的单元测试。
