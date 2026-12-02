# 原生平板 UI 验收

2026-12-01，MatePad Pro 13 模拟器 `127.0.0.1:5561`，HarmonyOS 7.0.0.107 (SP8DEVC00E16R1P1)，2880×1920px。默认density2，即1440×960vp；普通字体、英文、浅色。只操作此模拟器，未操作真机。设备交互技能通过显式目标HDC执行；file send/recv挂起时使用shell base64收发。未重置模拟器或修改其配置文件。

**最终安装候选28**，SHA `95021b482250cfa49a77526466a41e0575f20037dfa59fbb91c54785357d7f9b`，设备端sha256sum核对后安装。冷启动成功，最终进程23348，首页30未读、无弹层/键盘/多选，原生全屏density2。证据：`c28-final-restored.png/json`及WMS/DMS文本。

专项证据按实际候选归属：9为窗口/容器/三档栏宽，18为Reader主题，19为朗读，20为Sheet键盘，21为选段，23为原文与双模式查找/文末。候选24仅增加订阅URL保存锁/失败保留；25仅将UiMetrics.minimum改为取input_min44与button_min44最大值（两者均44），布局几何不变。25→26仅UI07 FeedRow外层由Row改Flex，大字体编辑态纵排；普通态仍横排、居中、间距8。26实测两条普通订阅的标题、10/20未读计数与更多按钮完整横向排列，见`c26-feedrow-normal.png/json`。27补TagPicker 44vp按钮/关怀布局/长标签/键盘可达，28补CHECKBOX语义；订阅仅编辑键盘时增加尾部滚动距离。28仅在平板冷启动首页复核，TagPicker由手机单独验收；此前未变专项证据不冒称在28重跑。

**环境限制仍保留**：模拟器有蓝色/粉色三角残影及局部未绘制，壁纸与应用区域均出现。布局树和局部截图可证实本报告的几何、交互及修复；不能据此宣称整个平板画面无瑕视觉验收。未为消除残影重置用户模拟器。

## 1. 宽屏与断点（候选9）

SHA `4dc9942694abd3501581fec88c626b0362217f7e4be2b093af6aa5221aa18de2`。以WindowManagerService未缩放窗口宽度除以DisplayManagerService实际VirtualPixelRatio得到vp；浮窗合成缩放不参与逻辑宽度计算。

| 场景 | 实测 | 观察结果 | 证据前缀 |
| --- | --- | --- | --- |
| 全屏原生宽屏 | 2880/2=1440vp | 侧栏+列表+详情；筛选x432–1088px不跨侧栏x0–400 | `c9-home1440-clean` |
| 窗口1000下侧 | 2880/3=960vp | 双栏+底部页签，无侧栏 | `c9-window960` |
| 窗口1000上侧 | 2880/2.6625=1081.69vp | 侧栏+列表+详情 | `c9-window1082-container563` |
| 窗口600下侧 | 1432/2.6625=537.84vp | 单栏，当前详情占整个内容区 | `c9-window538` |
| 窗口600上侧 | 1432/2.325=615.91vp | 列表与详情分栏，无侧栏 | `c9-window616-active` |
| 内容容器<600 | Row x1386–2880 /2.6625=561.13vp | Col同宽，12/12 | `c9-window1082-container563` |
| 内容容器600–840 | Row x1210–2880 /2.325=718.28vp | Col x1349–2741，10/12 | `c9-container678`（历史文件名，不代表实际宽度） |
| 内容容器≥840 | Row x1121–2880 /2=879.5vp | Col x1414–2587，8/12 | `c9-container879` |
| 窄列表 | 319.57/359.5vp | Col等于Row，12/12，无二次收窄 | 同上GridRow树 |

分屏吸附1/3、1/2、2/3，系统显示大小为离散档位（density1.7/2/2.325/2.6625/3）。以上是真实阈值两侧验证，未声称测试599/600或999/1000精确边界。候选12也曾复核879.5vp仍8/12（`c12-final-container879`）；最终28原生宽屏首页见恢复证据。手机深浅色、德语、最大/关怀字体矩阵另见手机报告。

### Reader三档实际栏宽（候选9）

使用原有“社区速递168”，普通字号17px、行距1.70；按Web可访问性paragraph/heading边界测量。

| 选择 | 实际内容宽度 | 证据 |
| --- | --- | --- |
| Standard720 | x1281–2721 /2=720 CSS px | `c9-article-loaded` |
| Narrow560 | x1441–2561 /2=560 CSS px，标题由一行变两行 | `c9-reader560` |
| Wide900，1440vp窗口 | x1161–2841 /2=840 CSS px，受879.5vp详情容器和内边距限制，无横向溢出 | `c9-reader900-clamped` |
| Wide900，系统Small显示 | density1.7，x1220–2750 /1.7=900 CSS px | `c9-reader900-full` |
| 恢复Standard720 | x1373–2597 /1.7=720 CSS px | `c9-reader720-restored` |

测得实际正文宽度变化，未以按钮选中态代替排版验证。

## 2. 键盘修复前后与浮窗（候选16–20）

- 16（SHA `f98d72765b6d48cf1b904a9c3c07f2e56bc9a3edb4d6e7f7c657ed0d45517a38`）原生1440vp保存网页失败：键盘top1114px，Sheet top788px；Preview原始1068–1156却裁到1113/1114，只剩45/46px。内Scroll origBounds至1902px、可见至1114px，scrollable=false，上滑也不能露出完整按钮。`c16-native-sheet-keyboard`、`c16-native-sheet-keyboard-scroll`。
- 17（SHA `8fc2aad88f5fae76ddef8066e694ef24ea5deb9223386f0f9ce663021a4942d7`）接受键盘任一信号后仍失败：`c17-native-sheet-keyboard`。
- 18（SHA `4f6496acae292cdee367c67ef29a7bbcadf821a34fc4af74be9f72e091f6a30b`）与19（SHA `0ae63259faff7adfa32549bde5d103569896f35d1efa027ce59f47218462275d`）诊断：SafeArea inset403/top557/bottom960正确，Sheet内容top却为0，缺少SheetPage绘制位移；内Scroll仍不可滚。保留`c18-keyboard-diagnostics.log`、`c19-keyboard-diagnostics.log`、`c19-native-keyboard-after-scroll`。
- **20修复通过**（SHA `94e9c4f0de7aa3a4207bc8d62fd2c7ab933c533e681641ddc542278665052f43`）：FrameNode带transform位置测得top394vp，键盘bottom557vp，内Scroll origBounds等于可见`[1080,788][1800,1114]`且scrollable=true。上滑后输入874–962px、Preview994–1082px完整88px，键盘1114px起，余32px。`c20-native-keyboard`、`c20-native-keyboard-scrolled`。

浮窗同候选20：系统先给浮动可拖动键盘，不报告TYPE_KEYBOARD避让；切其“Full screen”后，系统将app浮窗移至x2132/y78、合成scale约0.579，输入648–699px、Preview717–768px完整，键盘1114px起，关闭可用。证据`c20-floating-full-keyboard`；过程见`c20-floating-keyboard`和`c20-keyboard-diagnostics.log`。此场景由系统缩放避让，未伪称证明非零windowOrigin下AppSheet计算分支。之后恢复原生全屏，未改变显示大小。

上述键盘试验未输入URL、未执行预览或保存、未新增订阅/文章。

## 3. 原文、主题、选段、朗读、正文首尾与查找

| 场景 / 候选 | 观察与结论 | 证据前缀 |
| --- | --- | --- |
| Reader主题 /18 | Dark黑底浅字、Sepia米色底与棕色链接均可读；恢复Follow system。字号17、行距1.70、Standard720未改 | `c18-reader-dark`、`c18-reader-sepia`、`c18-reader-theme-restored` |
| 朗读 /19 | Read aloud进度2/188→5/188；Pause/Resume/Stop条完整1640–1720px，底阅读栏1778–1838px，无重叠；暂停、停止成功。未独立录音验证音频输出 | `c19-read-aloud`、`c19-speech-paused`、`c19-speech-stopped` |
| 选段 /21，SHA `eea5c8cce8e27e3e38a1bed10e708007d74bfeb617f4d277237ad3c8abb13b2b` | 滑到真实intro首行长按选中“首页”；Highlight/Translate selection/Copy/Share selection文字1652–1685px，系统菜单854px附近，底阅读栏1778–1838px，相互分离。未点高亮保存/复制/分享 | `c21-selection-real-body` |
| 原文修复前 /20 | 少数派两行主标题重叠；站点sticky评论条1776–1856px与原生阅读栏1778–1838px相交，已上报修复 | `c20-original-loaded` |
| 原文修复后 /23，SHA `97a4f3030a5f06edaa4d8b8b2b19faffec1dd55392e23b6dc99ab79255198ad9` | 标题heading419–678px，两行清楚无重叠；关闭查找后站点评论条1608–1688px，原生栏1778–1838px，不再相交 | `c23-original-find-title-keyboard`、`c23-original-find-closed` |
| 原文查找 /23 | “社区速递”1/8→previous8/8→next1/8；首命中438–527px，末命中656–697px，均处于HDS标题与Find/键盘之间。键盘时站点条698–778px，Find858–1058px，键盘1114px起，均分离 | `c23-original-find-title-keyboard`、`c23-original-find-last`、`c23-original-find-next` |
| Reader查找 /23 | 切回Reader，1/4→previous4/4；末命中495–536px、版权段671–730px，Find858px起，未遮挡 | `c23-reader-find-keyboard`、`c23-reader-find-last` |
| Reader正文首尾 /23 | 查找首项能回到标题；末项跳到99%，关闭查找后滚到文末，最终“3位派友已充电”1532–1591px，在1778px底栏上方，全部可读 | `c23-reader-document-end` |

原文保留站点布局和字号层级，不将Reader720/900栏宽或主题强套到站点。Reader主题、选段、朗读为各自独立抽样，不宣称验证了朗读与选段同时激活的组合。

## 4. 失败记录、最终恢复与清理

早期候选6发现首页筛选跨侧栏（`1440-home`）及GridRow两断点却使用错位档位：678.28vp仍12/12（`appearance-container678`）、879.5vp仅10/12（`default-appearance-confirm`）。候选9修复并完成第1节实测。

候选8启动连续两次崩溃：loadContent前调用getUIContext抛1300002，`EntryAbility.onWindowStageCreate:100`。保留`c8-launch-jscrash.log`，此为代码问题，随后修复。候选28冷启动未新增JS崩溃；本轮最后检查faultlogger最新RSS日志仍为候选8两份。

最终恢复：系统显示Default/density2、Normal文字、英文与浅色均保持；Reader模式、Follow system主题、Standard720、17px、行距1.70；无朗读、选择、查找、键盘、弹层和多选，停留首页。测试阅读的原有文章通过“Mark as unread”恢复到初始30未读，见`c23-final-restored`、`c24-final-restored`、`c25-final-restored`、`c26-final-restored`、`c28-final-restored`。未添加/删除订阅或标签；正常阅读产生的缓存增长属于业务缓存。

清理仅本轮中间截图/树及可确认的远端传输临时文件：`rss-pad-c8.b64/hap`、`rss-pad-final.b64/hap`，以及主代理交接并确认可清理的`rss-qa.b64/hap/json/png`及原交接挂起recv命令明确属于本次的`padboot.json/png`。其余无法确认的设备历史文件未删除，未停止模拟器；模拟器保持运行以供主代理最终审计。
