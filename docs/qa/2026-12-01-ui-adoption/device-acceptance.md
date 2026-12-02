# UI 落地设备验收

2026-12-01。结论限定于已操作的场景；没有设备证据的维度保持待验。未操作物理设备，未执行Git暂存/提交。

## 环境、配置与构建

手机为Pura X View模拟器`127.0.0.1:5555`，HarmonyOS 7/API26，1320×2232px，密度3，440×744vp。使用明确目标的HDC、uitest布局树、截图与坐标交互。PC26模拟器`127.0.0.1:5557`为3120×2080px/密度1.9；RSS只进入手机兼容窗口，最大化仍按手机缩放，不能作为原生宽屏证据。PC窗口已恢复并停止本次启动的模拟器。原有30未读保留，见[兼容窗口](pc-start.png)、[恢复窗口](pc-window-restored.png)。平板由独立验收人维护，见[平板报告](tablet/report.md)。

初始手机系统浅色、简体中文、普通桌面；普通字体2=标准1.0、粗细1.0、显示缩放1。RSS主题/语言跟随系统、蓝色、材质自适应，沉浸光感与点光开启，阅读字号1.0/行高1.7/标准栏宽、列表标准密度。系统旋转锁定初始蓝色开启。初次前台为无关微博页面，其截图已移除；RSS基线为[恢复的保存网页面板](baseline-home.png)。

- 普通字体页最高5“特大”：App正文单行由56→82px，约1.45倍；[普通最大配置](font-max.png)。
- 系统提示还有关怀模式。关怀模式放大滑块0–6，最大6对应普通字体页新增8“特大三档”，App正文单行约180px，即3.2倍，粗细自动1.25；[关怀最大配置](care-max6.png)、[扩大后的字体范围](care-restore-current.png)。未选简易桌面。
- “已在1.45通过”不等于设备最大通过；3.2复验与遗留分开记录。

| 候选 | 主包SHA256 | 验证用途 |
| --- | --- | --- |
| 3 | `b03aee7fc51a693e87f7fb11a56e2655ba5c50de45e7277d9e45ad3e4da76a32` | fp后实际缩放，复现1.45底栏/菜单问题 |
| 5 | `39fa161ed6a4e96f35c9d2bc600268a8e7c8cd19ca9f4d78461818bcd1b04cd9` | 1.45底栏/菜单修复、保存网页加载锁 |
| 6 | `550d21369c56a2326e9d0c3b58d3d02103aafb3b178c375621265605964255cd` | 3.2复现、阅读偏好/密度/主题 |
| 9 | `4dc9942694abd3501581fec88c626b0362217f7e4be2b093af6aa5221aa18de2` | 3.2导航/输入/发现修复；候选8启动崩溃已修复 |
| 11 | `c5900c9849143ac59af2305b6c2644284b292d366b5cfbddfe02176223c46c9d` | 3.2库入口、分组、首页、完整多行提示复验 |
| 12 | `dbd22855ae2d996483c5fe28b2cff3fdf3be92e918886b93ec99832e3b3eddc0` | 键盘策略历史失败；后由20显式视口修复 |
| 20 | `94e9c4f0de7aa3a4207bc8d62fd2c7ab933c533e681641ddc542278665052f43` | 保存网页含transform/候选栏键盘通过 |
| 24 | `e681dbe94030db4bd79c7850b18bc1f0ee3b9daaff3afbc3bc752cd4f29221e4` | 继承23查找/选段、SaveFolder；新增URL异步锁 |
| 26 | `36189f3b8d77cbf9ca4920772a3f1eb6cb789cb4f8263ace0df23887f26851a9` | care订阅编辑全宽、URL锁失败保留、选段无遮挡 |
| 27 | `3f9ce46fe98ee27068160180a037f676d2a3ec0d2b035423ba17dea73df4742c` | TagPicker大字纵排/完整名称/键盘滚动；编辑尾部避键盘 |
| 28 | `95021b482250cfa49a77526466a41e0575f20037dfa59fbb91c54785357d7f9b` | 最终候选：27几何不变，补TagPicker checkbox语义 |

每个PNG保留同名JSON布局树。字体/主题默认→普通最大→关怀最大是真实系统设置，不以静态尺寸代替。

## 按任务ID记录

| ID | 已执行操作、结果与限制 | 证据 |
| --- | --- | --- |
| UI-01/V-01 | 默认中文与德语设置主页、外观、材质页；1.45主文案自然换行，取值完整。3.2设置行增高仍能阅读、滚动，不缩字号；独有表单按下列实际操作记录。 | [1.45设置](candidate3-max-settings.png)、[3.2设置及导航](candidate9-care-start.png) |
| UI-02/03/07/V-05 | 保存网页/添加订阅标题与输入边缘对齐；1.45长URL+键盘初始遮提交，拖系统把手展开后可达。候选11的3.2多行提示完整、展开后粘贴和提交可达；14/20已修复3.2键盘可滚输入与提交，具体历史与复验见下。 | [1.45键盘](candidate3-keyboard-add.png)、[展开](candidate3-keyboard-expanded.png)、[3.2完整提示](candidate11-care-addhint.png)、[展开操作](candidate11-care-add-expanded.png) |
| UI-04/08 | 默认/1.45德语发现“订阅”与“更多”均44vp高；更多命中区左上2px点击打开菜单，无误触订阅。3.2标题/来源/状态与订阅按钮改为上下排列，完整可见。 | [默认发现](discover-german.png)、[边缘命中](discover-more-edge.png)、[3.2发现行](candidate9-care-discover-rows.png) |
| UI-06 | 1.45德语文内查找输入/关闭均44vp，wireshark显示1/1并高亮；键盘出现后栏在键盘上方，关闭区域左上3px可关闭并收键盘。24关怀3.2输入DiscImageStudio得到1/1，命中高亮y422–482在查找栏y618以上；键盘显示/隐藏及关闭可操作。选段四动作两列完整换行，点预览可关闭系统复制浮条而保留四动作，未触发分享/翻译。 | [查找](reader-find-max.png)、[键盘与匹配](reader-find-keyboard.png)、[边缘关闭](reader-find-close-edge.png)、[3.2命中](final24-care-find-keyboard.png)、[无遮挡选段](final26-selection-popup-dismissed.png) |
| UI-09/11 | 语义资源由主代理代码检查负责；设备仅验证对应控件实际尺寸/字体缩放。 | 见同目录代码检查报告 |
| UI-10 | 1.45德语库入口可读；3.2初版固定84vp裁切，候选11两列自然高后Entdecken、Smarte Ordner完整；组头计数换到下一行后不越界。通过公共UI创建独立前缀001–100共100标签，普通/关怀3.2三位数徽标完整，设备无障碍名称Tags/描述100。开启系统读屏后单击入口有完整绿色焦点框；仅验证焦点/语义，没有录音证明实际播音。读屏与本次启用的快捷键随后均恢复关闭。 | [修复前](care-max-feeds.png)、[两列库入口](candidate11-care-library.png)、[分组完整](candidate11-care-group.png)、[100默认](tags100-default.png)、[100关怀](tags100-care-maximum.png)、[读屏焦点](tags100-screenreader-focus.png) |
| V-02 | 3.2初版搜索框44vp与筛选40/32vp裁字；候选9搜索约88vp、筛选随字体增高，字形完整，分类横滚；添加/保存页签横滑可完整查看并切换。 | [裁切前](care-max-discover.png)、[修复后](candidate9-care-discover.png)、[保存页签横滚到底](candidate9-care-save-tab-last.png) |
| V-03 | 1.45初版阅读菜单多项含义省略；修复后完整多行，内部滚到末项Teilen。3.2首项8行、约1440px，内部快速滚动再微滚仍可完整访问末项；不缩字。 | [省略前](reader-grid-menu-max.png)、[1.45完整末项](candidate5-menu-final.png)、[3.2菜单](candidate9-care-reader-menu.png)、[3.2末项](candidate9-care-menu-final.png) |
| V-04 | 本地20秒延迟HTTP经hdc rport，保存网页Loading时TextInput与清空Row均enabled=false；点击清空区域URL不变；失败后按钮恢复、输入保留。无保存测试文章。26订阅URL编辑用20秒非feed响应验证busy锁：输入/保存/取消禁用，点击清空仍保留URL；失败恢复可操作且保留draft，取消恢复原订阅。未保存有效URL，原2feeds/126未读保留。 | [加载禁用](slow-save-loading.png)、[点击清空后](slow-save-clear-attempt.png)、[失败保留](slow-save-complete.png)、[URL锁](final26-care-url-busy.png)、[URL失败保留](final26-care-url-result.png)、[取消恢复](final26-url-cancelled-restored.png) |
| V-06 | 1.45初版底栏设置标签第二行漏出，修复后胶囊增高。3.2改完整标签横滚与独立44vp加号，可滚到设置并选择，无重叠。候选11首页“全部已读”纵向重排完整。选段四动作完整，朗读/正文端点与原文验证另见平板报告。 | [1.45漏出](candidate3-max-feeds.png)、[1.45修复](candidate5-phone-start.png)、[3.2导航横滚](candidate9-care-nav-scrolled.png)、[3.2首页](candidate11-care-start.png) |
| V-07 | PC为手机兼容窗口，不能证明600/1000与容器600/840断点。手机CLI旋转返回成功、解除旋转锁后仍无横屏画面，未把命令成功算通过。原生宽屏以平板报告为准。 | [PC兼容](pc-start.png)、[旋转实验](phone-landscape-unlocked.png) |
| V-08 | 默认/1.45德语深色可读；默认字体浅/深色及自定义浅色#CAD0F9可读，随后恢复蓝色。材质None/Immersive实际切换且文字可读，最终Adaptive；光感关→开与原状态一致。另自定义深色#102033在浅/深主题的实心白字、强调字、选中底抽样可读，随后激活色恢复Blue；初始隐藏customHex未记录，不猜原值，隐藏自定义历史值保留本次最后测试色。证据：[深色主题预览](final28-custom-dark-preview.png)、[浅色主题预览](final28-custom-darkcolor-lighttheme.png)。 | [深色](dark-appearance.png)、[自定义浅色](custom-light-appearance.png)、[自定义深色](custom-dark-appearance.png)、[无材质](material-keins.png)、[沉浸材质](material-immersive.png)、[材质恢复](material-adaptive-restored.png) |

## TagPicker、长计数与公共UI数据

- 初始标签0（[基线](tags-baseline-zero.png)）、无远端账号连接与云访问（[远端](tags-safety-remote.png)、[云访问](tags-safety-cloud.png)、[云同步](tags-safety-cloudsync.png)）；仅通过公开UI创建`UI-QA-20261201-001`至`-100`。99→100真实边界、默认/3.2徽标和读屏焦点均已验证；没有通过数据库写入或修改配额。
- 26 TagPicker初版普通按钮40vp；关怀3.2新建输入被横排按钮挤压，100同前缀标签都省略为UI-…。27修复后标签全宽最多4行、计数下一行，完整样本001可区分；输入/新建/应用纵排且各最低88vp，键盘内滚到Apply y978–1242完整。仅填临时draft并取消，未创建/应用标签关联。证据：[26缺陷](final26-tagpicker-care.png)、[27完整名称](final27-tagpicker-care.png)、[27键盘](final27-tagpicker-care-keyboard.png)。
- 28普通按钮132px=44vp；从001滚到完整末项100。001临时选择并撤销，设备实际`checkable=true`、`checked=false→true→false`，全程未按应用。证据：[末项100](final28-tagpicker-last100.png)、[勾选状态](final28-tagpicker-checkbox-states.json)。
- 将系统Sheet把手拖到紧凑挡，顶部约1317px；点输入弹键盘后系统上移顶部约510px。新建输入/按钮y942–1074、应用1110–1242均完整在键盘1290以上，关闭入口y560–680可达，点击关闭退出并丢弃draft。证据：[紧凑挡](final28-tagpicker-compact.png)、[紧凑挡键盘](final28-tagpicker-compact-keyboard.png)。

## 阅读偏好、密度与状态

- 紧凑/标准/宽松同一已读文章卡片实际高287/311/335px，标题均56px，边距随密度变化而字体不变；最终恢复Standard。证据：[紧凑](density-compact-home.png)、[标准](density-standard-home.png)、[宽松](density-relaxed-home.png)、[恢复设置](density-restored-setting.png)。
- 阅读字号最小0.8=13.6 CSS px、最大1.6=27.2 CSS px，行高1.2/2.2真实变化，预览与Web正文重新排版。证据：[最小设置](typography-min-current.png)、[最大设置](typography-max-both.png)、[最小正文](typography-min-narrow-reader.png)、[最大正文](typography-max-reader.png)。三档栏宽可选择，但手机正文约400 CSS px，小于最窄560，不能从手机证明三档栏宽差异。
- “恢复默认”后字号1=17px、行高1.7、标准栏宽、系统字体、左对齐、无缩进、阅读主题跟随系统，与原始偏好一致：[恢复阅读偏好](typography-restored-default.png)。
- 无效域名查找失败时错误文案换行、输入保留：[请求错误](add-request-state.png)。

## 历史缺陷与后续复验

- 候选11/12关怀3.2键盘遮挡添加订阅提交是真实历史失败；14显式可滚视口后已通过输入/提交滚动。保存网页受系统Sheet绘制偏移47vp及候选栏影响，19仍失败，20使用含transform的真实屏幕坐标后通过，不能保留为当前失败。证据：[历史添加失败](candidate11-care-keyboard-scroll2.png)、[历史12失败](final12-care-keyboard-content-scroll.png)、[14添加提交可达](final14-care-keyboard-submit.png)、[19保存网页仍裁切](final19-saveweb-keyboard-clipped.png)、[20保存网页键盘通过](final20-saveweb-keyboard.png)。
- 20关怀Find命中曾被查找栏覆盖、选段条横向溢出（[Find历史失败](final20-care-find-keyboard.png)、[选段历史失败](final20-care-selection.png)）；24/26复验已修复。
- 24搜索44vp图标提交→100结果；SaveFolder关怀3.2展开与键盘滚动后输入/取消/保存完整位于键盘上方。仅填临时名称再取消，无新增文件夹；本次唯一HelloGitHub搜索历史已清除、查询已清空。证据：[提交](final24-care-search-submitted.png)、[保存文件夹键盘](final24-care-savefolder-keyboard.png)、[历史清理](final24-search-history-cleared.png)。
- 24订阅重命名被外层取消挤压到83.3vp是真实失败；26信息区全宽后输入354vp，保存/取消均可在键盘上方访问，长draft取消后保持原名。证据：[失败](final24-care-rename.png)、[26修复](final26-care-rename-keyboard.png)。26分组取消底部38px受键盘裁切；27增加编辑尾部留白后二次滚动Save/Cancel的origBounds与visibleBounds一致，Cancel y581–845完整位于键盘1290以上，点击取消未创建分组。证据：[27组编辑键盘](final27-care-group-keyboard.png)。
- 翻译原无APIKey；临时假key显示掩码与系统安全键盘，清空后draft为空；未保存Key、未启用翻译、未发送翻译请求。证据：[掩码](final24-translation-secret-draft.png)、[清空](final24-translation-secret-cleared.png)。
- 手机真实横屏仍受模拟器环境限制；精确断点与原生宽屏以平板报告实测值为准。无录音证明读屏实际播音，不把语义树等同音频证据。

## 恢复与清理状态（已完成）

最终主包为候选28，SHA256 `95021b482250cfa49a77526466a41e0575f20037dfa59fbb91c54785357d7f9b`。重新安装后已做关怀/普通字体实际交互；最终强停再冷启动验证中文、浅色和默认底栏，普通最大1.45设置/阅读菜单也已回归抽样。证据：[1.45设置](final28-ordinary-max-start.png)、[1.45菜单](final28-max145-reader-menu.png)、[最终首页](final28-final-home.png)。

- **临时标签剩余0**：公共UI逐项核对同名删除对话框，删除001–100共100个唯一测试名；没有数据库写入、没有关联原文章。空页与资料库标签描述0均已验证。[清理空页](final28-tags-cleaned-zero.png)、[资料库0与原订阅](final28-feeds-restored-zero.png)、[100项精确清理记录](tags-public-ui-cleanup.json)。
- 系统恢复浅色/简体中文、关怀关闭、字体2=标准1.0/粗细1.0/显示缩放1、旋转锁定蓝色开启。系统读屏及无障碍快捷键主开关均关闭；控制中心显示未在播放，没有启动文章朗读。[标准字体最新值](final-system-font-restored.png)、[关怀关闭](final-care-off.png)、[读屏关闭](screenreader-off-confirmed.png)、[快捷键关闭](screenreader-shortcut-restored-off.png)、[旋转锁开启](final-rotation-lock-on.png)。
- RSS主题与语言跟随系统、蓝色、材质Adaptive/沉浸光感Adaptive，光感与点光开关恢复原状态；全局背景默认、经典图标未改。[外观恢复](final28-appearance-restored-chinese.png)、[材质恢复](final28-material-restored-chinese.png)。初始隐藏customHex未记录，无法证明其历史值恢复；激活色已恢复Blue，隐藏自定义记录为本次最后测试色#102033，不猜原值。
- 阅读偏好与列表密度均已恢复原值；没有新增智能文件夹、分组、订阅或保存测试网页。搜索仅本次HelloGitHub历史已清除，查询与各编辑/密码draft清空或取消。原HelloGitHub128文章本来已读，阅读位置由约5%变为12%，未改其已读状态；自然访问缓存保留。
- 没有删除原有订阅/文章。URL失败测试时2个订阅/126未读保留；最终冷启动自动同步20:07新增HN文章2条，结果**128未读（HN29 + HelloGitHub99）**，这是真实同步增长，未删除新文强行回数。
- 保存网页与订阅URL两轮慢HTTP进程均已停止；最终`hdc -t 127.0.0.1:5555 fport ls`为空。PC兼容窗口恢复原大小后停止本次启动的模拟器；平板恢复见独立报告。未操作物理设备，未Git暂存/提交。

## 明确限制

手机CLI旋转及解除旋转锁未产生横屏视口；最终再查CUA应用库存无Harmony模拟器窗口，DevEco Studio访问返回`cgWindowNotFound`，无可操作GUI旋转按钮。没有修改manifest或启动新模拟器绕过。手机横屏保留环境限制，原生宽屏/横屏与断点两侧、Reader560/720/900实测以[平板报告](tablet/report.md)为准。读屏焦点与完整名称/计数语义已实测，但没有录音验证实际播音。
