# AGENTS.md

## 项目
HarmonyOS (ArkTS) RSS 阅读器，使用 UI Design Kit（HDS）组件 + ArkUI 状态管理 V2。
模块：`entry`（主应用）、`entry/src/main/ets/form`（桌面服务卡片）。

## 开发约定

1. **先检索，优先复用**：实现前检索项目已有组件、工具函数、服务和依赖；满足需求时直接复用，需要增强时优先组合或扩展。复用必须符合本项目纯状态管理 V2 等硬性约束。
2. **按职责拆分，保持可测试与可扩展**：将可复用逻辑从页面、视图和流程中抽离，尽量分离业务逻辑与 UI、网络、存储等外部依赖；通过清晰的输入输出和必要的依赖注入，使核心逻辑可独立测试。拆分和扩展点以实际需求为依据，避免过度抽象及无关重构。
3. **遵循统一规范**：沿用项目已有架构、目录、命名、编码风格、设计系统、错误处理和测试约定；同类问题采用一致的解决方式，复用统一配置与检查工具。修改规范时同步更新对应文档，避免另建并行规范。
4. **同一功能维护一份实现**：相同业务语义的重复逻辑应收敛到职责明确的公共实现，由各调用方复用；修复或扩展时检查相关调用路径，避免只修改其中一处导致行为分歧。不因代码外形相似而强行合并不同业务逻辑。

## Git 提交约定

1. **自主决定提交内容与时机**：在当前任务授权范围内完成实现和必要验证后，可自行确定相关提交内容、提交信息及提交时机，无需用户二次确认。用户明确要求暂不提交或只检查时，遵循用户指示。
2. **提交前同步远端**：先检查仓库、分支、工作区及暂存区，在暂存前执行 `git pull --ff-only`；若无法快进、存在冲突或工作区阻塞，停止暂存并报告原因，不自动改用 merge 或 rebase。
3. **只提交当前任务相关改动**：按文件或补丁精确暂存，保留已有及无关改动；不得使用 `git add .` 或 `git add -A` 批量带入无关内容。同一文件含其他任务改动时，按补丁区分提交范围。
4. **检查后提交**：暂存后检查 `git diff --cached --stat`、`git diff --cached --name-status` 和 `git diff --cached --check`，确认范围与内容；提交前暂存区发生变化时重新检查。提交信息使用与实际改动相符的 Conventional Commit 类型和中文标题，正文说明具体改动与实际验证结果。
5. **遵守校验与推送边界**：Git hooks 失败时修复问题并重新检查，不使用 `--no-verify` 绕过。用户说“提交”或“提交代码”默认包含 `git add` 和 `git commit`，不包含 `git push`；推送需有用户明确授权。

## UI 规范：新增或修改 UI 前必读

开始修改页面、公共组件、视觉资源或布局前，必须阅读：

- [UI 规范](docs/ui-guidelines.md)：字体、间距、圆角、颜色、组件状态与适配规则。
- [UI 落地清单](docs/ui-adoption-checklist.md)：已实现规则、保留例外、待统一差异及验收要求。

实施要求：

1. 字体、间距、圆角、颜色及点击区域遵循 UI 规范；区分“已实现”“统一目标”和“保留例外”，不得把目标误认为已完成的行为。
2. 优先复用现有样式资源和公共组件（如 `ClearInputButton`、`AppMenu`、`AppSheet`、`FilterCapsule`、`ResponsiveContent`），避免散落的硬编码尺寸。资源按用途选取，不因数值相同而复用不相关的语义资源。
3. 修改已有页面时，同步处理与本次需求直接相关的规范差异；不得据此扩大为无关页面或全 App 改造。非 UI 任务无需附带样式迁移。
4. 保留规范明确登记的例外、用户阅读排版偏好及纯状态管理 V2 约束。服务卡片、系统/HDS组件和 Web 正文按各自能力适配，不机械套用普通原生页面尺寸。
5. 新增例外必须在 UI 规范或落地清单中记录用途、原因、实际尺寸、修改入口及验收方式；完成已有迁移后同步更新对应清单和证据。
6. 按改动范围检查深浅色、默认/大字体、中文/长文本、手机/宽屏及相关交互状态。静态检查或构建成功不能替代视觉验收；未经设备验证，不得将“待视觉确认”项目标为通过。

## 硬性约束：只允许状态管理 V2

本工程**只支持纯状态管理 V2**，不接受任何 V1 写法。

### 允许（V2）
`@ComponentV2`、`@ObservedV2` + `@Trace`、`@Local`、`@Param`、`@Once`、`@Event`、
`@Monitor`、`@Computed`、`@Require`、`@Provider` / `@Consumer`、`@Builder`、`@BuilderParam`(仅在 V2 组件内传 builder)、
`@ReusableV2`（列表项复用；禁止 V1 的 `@Reusable`）。

### 禁止（V1）
`@Component`、`@State`、`@Prop`、`@Link`、`@Provide`、`@Consume`、`@Observed`、`@ObjectLink`、
`@Watch`、`@Track`、`@StorageLink`、`@StorageProp`、`@LocalStorageLink`、`@LocalStorageProp`、
`@Entry(storage)`、`AppStorage`、`LocalStorage`、`PersistentStorage`。

### 迁移对照
| V1 | V2 |
| --- | --- |
| `@Component` | `@ComponentV2` |
| `@State` | `@Local`（需外部初始化的用 `@Param` / `@Param` + `@Once`） |
| `@Prop` | `@Param` |
| `@Link` | `@Param` + `@Event` |
| `@Observed` / `@ObjectLink` / `@Track` | `@ObservedV2` + `@Trace` |
| `@Provide` / `@Consume` | `@Provider` / `@Consumer` |
| `@Watch` | `@Monitor` |
| `AppStorage` | `AppStorageV2` |
| `PersistentStorage` | `PersistenceV2` |
| `LocalStorage` | `@ObservedV2` / `@Trace`（或 V2 状态容器） |
| `@Reusable` | `@ReusableV2`（配合 `.reuse({ reuseId })`） |
| 无 | `@Computed`（计算属性） |

### 第三方 / 系统组件的 V1 陷阱
引用外部组件前先确认它是不是 V1 `@Component`：

- **禁止 `HdsListItem`**（HDS，V1 `@Component`，内部用 `@BuilderParam`）。用它不仅违反纯 V2，
  且当它作为 `List` 直接子节点时 `customItemBuilder` 回调里的 `this` 会丢失
  （`this.article` 为 undefined，启动即崩溃）。
  列表行请用 **自绘 `@ComponentV2`**，横滑用 ArkUI 原生 `ListItem.swipeAction({ end: ... })`。
- 已确认可用（非 V1）：`HdsActionBar`（`@ComponentV2`）、`HdsSnackBar` / `HdsVisualComponent`（纯 API）。

### 服务卡片（form）
卡片入口组件使用 `@Entry @ComponentV2`，**不要**创建 / 传入 `LocalStorage`。
卡片提供方仍用 `updateForm` 推送数据，V2 下**按变量名匹配**字段 —— 因此
`@Local` 的变量名必须与 `updateForm` 数据里的 key 完全一致（如 `unread` / `t1` / `t2` / `t3`）。

### 自查命令
```sh
rg -n -U --pcre2 --glob '!**/build/**' --glob '*.ets' \
  '(?s:/\*.*?\*/)(*SKIP)(*F)|//[^\n]*(*SKIP)(*F)|"(?:\\.|[^"\\])*"(*SKIP)(*F)|\x27(?:\\.|[^\x27\\])*\x27(*SKIP)(*F)|`(?:\\.|[^`\\])*`(*SKIP)(*F)|@(Component|State|Prop|Link|Provide|Consume|Observed|ObjectLink|Watch|Track|Reusable|StorageLink|StorageProp|LocalStorageLink|LocalStorageProp)\b|@Entry\s*\(|\b(AppStorage|LocalStorage|PersistentStorage|HdsListItem)\b' \
  entry/src/main/ets AppScope keyboard-kit/src
```
此命令跳过注释和字符串，检查禁止的装饰器、状态容器及组件；无匹配时无输出，`rg` 退出码为1。
这是静态初筛，不能单凭空输出认定完全符合V2：模板字符串插值、别名及第三方组件定义仍需结合源码与ArkTS编译复核。

`@BuilderParam` 在V2组件中允许使用，单独列出并确认所属组件为 `@ComponentV2`，不要求本命令输出为空：

```sh
rg -n --glob '!**/build/**' --glob '*.ets' '^\s*@(ComponentV2|BuilderParam)\b' \
  entry/src/main/ets AppScope keyboard-kit/src
```

## 常用命令
- 静态检查（.ets）：`arkts_check`
- 构建：`devecocli build`
- 部署运行：`devecocli run --skip-build --device "<device>"`
- 截图确认 UI：`devecocli ui screenshot --device "<device>" --path <file.png>`
  （`verify_ui` 在未配置多模态模型时不可用，改用截图 + 人工读图）
- 设备日志 / 崩溃：`devecocli log --device "<device>" --crash`
- CodeLinter（项目配置 `code-linter.json5`）：
  `node /Applications/DevEco-Studio.app/Contents/plugins/codelinter/run/index.js -c code-linter.json5 -f json -o /tmp/lint.json .`
  说明：`hp-arkui-use-reusable-component` 已在配置里关闭 —— 该规则只认 V1 `@Reusable`，本工程用 `@ReusableV2`。

## 单元测试（ohosTest）
测试放在 `entry/src/ohosTest/ets/test/`，由 `entry/src/ohosTest/ets/test/List.test.ets` 聚合；
用例通过 `TestAbility` + `OpenHarmonyTestRunner` 在设备上执行，在 `entry/build-profile.json5`
的 `targets` 里必须保留 `ohosTest` 目标，否则不生成测试任务。

```sh
# 注意：工程目录名含非 ASCII 时 hvigor 会拒绝，需在 ASCII 路径下构建（见下）
export DEVECO_SDK_HOME="<DevEco SDK 目录>"
export JAVA_HOME="<DevEco 自带 JBR/Contents/Home>"
# 1) 构建测试 HAP
hvigorw --mode module -p module=entry@ohosTest -p product=default assembleHap -p buildMode=debug
# 2) 安装测试 HAP（entry/build/default/outputs/ohosTest/entry-ohosTest-signed.hap）
hdc -t <device> install -r <entry-ohosTest-signed.hap>
# 3) 运行用例（模块名 entry_test，runner 固定为 OpenHarmonyTestRunner）
hdc shell aa test -b com.xiaohuihu.rss -m entry_test -s unittest OpenHarmonyTestRunner -s timeout 60000
```

结果看 `OHOS_REPORT_RESULT: stream=Tests run: N, Failure: M ...`。

**注意：测试 HAP 会覆盖主包。** `install -r entry-ohosTest-signed.hap` 会把设备上的应用替换成测试变体，
其 `module.json` 不含主模块的 `extensionAbilities`（如 `ShareAbility`）等配置 —— 表现为
「改了配置却毫无效果」（例如分享面板里看不到应用）。**跑完用例后必须重装主包**：

```sh
hdc -t <device> install -r entry/build/default/outputs/default/entry-default-signed.hap
```

**路径约束**：hvigor CLI 拒绝含非 ASCII 的工程路径（报 `00306003 Invalid project path`）。
当前工作目录为 `HarmonyRss`（ASCII）可直接构建；若把仓库检出到含中文的目录（例如旧名 `解析`），
需软/硬拷贝到纯 ASCII 路径后再跑 hvigor（或改用 DevEco Studio 构建）。
