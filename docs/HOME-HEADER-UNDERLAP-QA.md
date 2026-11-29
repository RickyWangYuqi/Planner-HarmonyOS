# 首页弹性标题与下穿模糊回归（2026-11-11）

> 下文首轮实现中“平滑视觉比例、每个文字弹簧、动态 List 留白”已被文末的跟手修订取代。当前代码以文末补充为准，首轮构建与截图仅保留历史记录。

## 首轮变更范围与调用链

使用行为见 README「日程」。本次仅调整 `entry/src/main/ets/pages/Index.ets` 的首页呈现及相关回归脚本，不修改数据模型、业务动作、持久化和版本配置。

- `homeHeaderLayoutProgress()` 保留 0–60vp 原始滑动比例，用于 112→52vp 的布局收放；`homeHeaderProgress()` 用平滑曲线处理视觉比例。`homeHeader()` 中品牌、日期与概况使用共享 `Motion.spring()` 控制透明度、位移和缩放；日期字号保持固定，通过 scale 缩放，避免随滑动逐帧修改字号。`settleHomeHeader()` 也使用同一弹簧。
- 窄屏 `mainPage()` 使用 HdsNavigation 原生 `GRADIENT_BLUR` 和 ADAPTIVE 材质，`enableComponentSafeArea: false` 允许内容下穿。`homeHeaderStyle()` 随实际标题和提示高度扩展渐变范围。宽屏分支仍保留原双栏布局。
- 当日 List 绘制区向上扩到屏幕顶部，`homeContentInset('today')` 通过原生 `contentStartOffset` 预留状态栏、首页标题、提示及当日分区标题高度；不新增 ListItem，保持拖拽索引不变。未来列表及分隔条维持独立布局。
- `homeListScroll()` 将 `Scroller.currentOffset().yOffset + homeContentInset(section)` 归一为逻辑顶部距离，再分配下拉剩余量。原生 List 起点是负值，不能直接把原始 offset 当作已到顶。
- HDS `enableScrollEffect: false` 固定启用原生空间渐变模糊，而非等待默认滚动 0–8 阈值；否则负起点使模糊出现过晚。无卡片下穿时仅采样页面背景，不叠加自制不透明色块。
- 顶部实际文字及按钮在 `home-underlap-header` 叠层；使用 `HitTestMode.Default` 阻止触摸后方日程，允许日历与新增子按钮响应。不要改成 Block：SDK 定义会一并阻止子节点，真机已发现并修正此问题。
- `dragBounds('today')` 从操作范围排除标题覆盖区，保留原底边；`moreTasksBelow()` 仍以原 List 顶部计算末卡坐标，避免裁掉操作区后错误增加标题高度。

## 工具与验证

参考 npm `@deveco/deveco-cli 1.3.9` 的 HdsNavigation 文档（`API参考/UI_Design_Kit_UI设计套件/ArkTS组件/HdsNavigation_导航根视图容器/ui-design-hdsnavigation`），并核对本机 SDK 的 List contentStartOffset 与 HitTestMode 类型定义。工具均通过项目 `scripts/deveco.ps1` 调用。

1. `test-home-header.mjs` 35、`test-drag.mjs` 210、`test-scroll-form.mjs` 27、`test-tablet.mjs` 26、`test-index-sheets.mjs` 22，共 320 项断言通过。覆盖视觉比例、原生留白、负偏移、手势隔离、标题命中接线、拖动有效范围与底部渐隐坐标；静态接线断言不能代替 ArkUI 渲染验证。
2. `check arkts` 检查 45 文件无错误；release 签名构建成功。保留既有输入控制器设备能力与混淆警告。
3. HUAWEI Mate 80 Pro Max / API 26 覆盖安装并启动，Smoke PASS。真机截图确认：收起后日程经过日期、当日标题与状态栏区域时渐变模糊；下拉能恢复展开标题；最终修正后日历及新增日程页均可打开。验证用新增表单未填写、未提交，随后关闭。
4. 未卸载或清空应用。未完成本轮数据文件前后比较：自动审批拒绝把设备完整私密日程数据复制到本地项目，理由为缺少明确导出授权，因此停止该额外检查。不能据此宣称数据逐项一致。

最终产物：`entry/build/default/outputs/default/entry-default-signed.hap`，V1.3.0 / 1300000，SHA-256 `137DB32CB1BE97534CDD50A0957A61F8FD34442C9D8B023AC9C8D090AE474129`。

本机证据目录 `.tooling/home-underlap-20261111/`：`final-underlap.png`、`final-return.png` 为渐变与回顶截图；`calendar-verified.png`、`add-verified.png` 为最终命中修正后的入口验证。`final-motion.mp4` 记录视觉阶段，早于最后的命中模式修正，不作为最终触摸行为证明。早期 `calendar.png` 为失败复现，不是通过证据。文件包含用户界面信息，仅供本机回归，不作为公开素材。

## 待验证边界

未测量逐帧帧率，不能承诺 120fps；弹性幅度仍需用户触摸体验反馈。本轮未完成深色模式、API 24、平板、大字体和空数据的真机回归，相关宽屏与手势隔离自动化不代替这些设备检查。列表仍各自滚动，没有新增第三个无限外层滚动区。


## 慢滑跟手与未来区域固定修订（同日）

用户反馈慢上滑时先缩字后移动日程、下滑展开阻尼过大，且当日滑动会带动未来区。原因是每次触摸更新会重新启动文字属性弹簧，原生 contentStartOffset 随状态变化又可能调整内容位置；共享分栏的可用高度也随标题变化。

当前实现：

- `homeHeaderProgress()` 直接返回布局比例，`homeHeader()` 移除三个文字 `.animation()`，文字与日程使用同一个 `homeHeaderOffset`。仅 `settleHomeHeader()` 显式使用 `Motion.quick()`（0.24 秒响应的共享短弹簧）；不是取消松手弹性。
- `homeExpandedTopHeight()` 固定展开态分栏基准，主布局占位不再随收放变高 / 变矮。未来列表的顶点、高度和滚动偏移都不因当日收放改变。
- `homeContentInset()` 保持展开态固定值。当日 List 的绘制容器按 `homeListLift()` 上移并等量增高，底边固定，收起释放的空间全部归当日区。这样标题和列表在同一次状态更新中移动，不等待原生留白重排。
- 保留 `homeListScroll()` 的滚动量分配、负起点归一、手势隔离、原生渐变模糊与标题命中策略。

参考 npm DevEco CLI 的属性动画文档 `API参考/ArkUI_方舟UI框架/ArkTS组件/动画/属性动画_animation/ts-animatorproperty`。验证：首页脚本 38 处 assert 调用，包含 6 个位移参数，运行 43 项；另 210 + 27 + 26 + 22 项，共 328 项通过。45 个 ArkTS 文件检查无错误，release 构建及手机覆盖安装 Smoke PASS。

真机慢滑使用 CLI 最低速度 200：当日上滑 250px、下滑 300px，分隔条 bounds 始终为 `[54,1744,1266,1825]`；上滑前后未来标题 bounds 均为 `[54,1868,270,1931]`。截图 `follow-up-checked.png` / `follow-down-checked.png` 显示当日标题和卡片收放、未来区位置与可见内容不变。`follow-collapsed.png` 实际是首次滑动参数被 CLI 拒绝后的展开截图，不作收起证据。

最终 HAP SHA-256：`9C2C36C2D00B84A117CDEE809BD49B77B86261F7C93FD63C9B6B7B2081A5A075`；版本保持 V1.3.0。仅验证滚动，没有提交数据操作，也未再次尝试导出设备数据。静态截图与坐标核对不证明逐帧跟手延迟；实际触感仍需用户确认，本轮未重做深色 / 平板 / API 24 真机验收。


## 快速下拉回顶仍收缩修复（同日后续）

问题：旧代码仅接受 DRAG / FLING 的剩余位移，进入 EDGE_EFFECT 回弹后不再展开；恰好回顶没有剩余量时也没有展开触发。最后按半程阈值归位，可能把少量展开重新收起。

`Index.ets` 新增 `homeScrollReturnSection` 保存真实向下手势所属列表；`homeListScroll()` 在正向上滑、程序滚动、拖拽等隔离状态清理意图，系统回弹仅保留意图，不累计回弹位移。`onDidScroll` 调用 `expandHomeHeaderAtTop()`，以实际 currentOffset 加固定留白判断到顶（含 1vp 误差和越界），自动用短弹簧展开到 0；`stopHomeListScroll()` 在停止时兜底，然后清理意图。另一个列表、初始布局、程序归零不会借机展开标题。

参考 npm CLI FAQ `FAQ/UI框架/组件使用/Scroll滚动回弹获取偏移位置不准确/faqs-arkui-1428`。首页回归增加 11 处断言，现为 49 处 assert 调用、运行 54 项；另四脚本 210 / 27 / 26 / 22 项，合计 339 项通过。45 文件 ArkTS 检查通过，release 构建、手机覆盖安装 Smoke PASS。

手机验证：先上划收起标题，bounds 为 `[54,132,1266,307]`；以速度 5500 快速下划回顶后为 `[54,132,1266,509]`，恢复完整高度；另测 70px 短距离快速下拉，同样恢复完整标题。截图 `.tooling/home-underlap-20261111/fast-return-fixed.png` 已核对。测试仅操作滚动，不提交日程数据；未测逐帧延迟，其他设备与模式覆盖范围不变。

最新 HAP SHA-256：`451D9EFF09311648A177D91750B076842390EA4CC1C2E8EEF9A2063E9A9961AC`；版本未变。


## 慢滑到顶触发感修复（同日最后修订）

前轮快速回顶兜底没有区分手指是否仍按住，导致慢滑到达边界时也立即启动自动展开。现新增 `homeTouchSection` 和 `homeListTouch(section, event)`：List 的普通 `onTouch` 只观察 Down / Up / Cancel，不拦截事件、不新增竞争手势。Down 清理旧下滑意图；按住期间 `expandHomeHeaderAtTop()` 和 `stopHomeListScroll()` 均不吸附，文字与列表完全沿用位移分配，因此到顶、停顿和反向都连续跟手。Up 后才检查是否需要补完展开；Cancel 清理触摸和下滑意图，不强制展开。尚未到顶时松手不展开，由之后惯性到顶继续完成原有兜底。

参考 npm CLI 的 TouchEvent / onTouch 文档检索。新增 10 处回归断言，首页脚本现为 59 处 assert 调用、运行 64 项；五个相关脚本共 349 项通过。ArkTS 检查 45 文件无错误，release 构建及 HUAWEI Mate 80 Pro Max / API 26 覆盖启动 Smoke PASS。

真机最低速度 200 慢速下拉录屏 `.tooling/home-underlap-20261111/touch-phase-motion.mp4`，抽帧确认日期缩放和概况显现经过多个中间状态；抬手后恢复完整高度。之后速度 5500 快速回顶，标题 bounds `[54,132,1266,509]`，完整展开未退化。录屏帧率不代表应用实际刷新率，本轮未量化触摸延迟，触感仍以用户实机反馈为准。没有提交日程操作或导出数据。

最新 HAP SHA-256：`01B299093FD990D2F9A099741FA2FF7799948B55A8ED218F7C3A2EBA6AAE43F5`；版本保持 V1.3.0。固定未来区布局及原生渐变模糊代码未改。


## 最大 / 最小文字端点回弹（同日新增）

用户要求保留连续跟手，在端点增加灵动感。`homeTextPulse` 是独立渲染缩放：品牌、日期、完成概况和当日日程标题应用该值；按钮、未来标题、布局尺寸和 List 位移不使用它。日期额外包一层 Column，使基础跟手 scale 与关键帧 scale 位于不同节点，避免动画争用同一属性。

`pulseHomeHeaderEndpoint()` 在最大端点 +2.5%、最小端点 −2.5%，以 70 / 90 / 120ms 三段关键帧轻微越过、反向回落、回到零，总计 280ms。端点去重，离开至少 8vp 才重新武装。直接拖到端点即时触发；松手归位由 `animateHomeHeaderTo()` 的 onFinish 触发，新位移通过 `homeMotionRevision` 作废旧完成回调；页面隐藏 / 销毁也使旧回调失效。初次布局不播放。品牌和概况在最小态原本隐藏，保持隐藏，不为回弹重新显现。

参考 npm CLI 文档 `API参考/ArkUI_方舟UI框架/ArkTS组件/动画/关键帧动画_keyframeAnimateTo/ts-keyframeanimateto`。首页脚本 69 处 assert 调用、运行 74 项，覆盖端点、中途不触发、防抖、再次到达、归位时序及打断。五脚本合计 359 项通过；45 文件 ArkTS 检查通过，release 构建和手机覆盖启动 Smoke PASS。

手机慢速上下滑验证端点高度回到紧凑 / 展开状态，录屏 `.tooling/home-underlap-20261111/endpoint-bounce.mp4` 已抽帧检查文字正常显示与回正。没有逐帧帧率或输入延迟测量，其他设备 / 模式仍待验收。未修改日程数据。

最新 HAP SHA-256：`B33F01EBE66DA4621516B84D76F0B558CD821510B7174AF86FE6093186C864A6`，版本保持 V1.3.0。


## 与卡片原生回弹同步（同日最新实现，替代固定端点动画）

用户希望幅度随卡片回弹力度变化，且快速下拉停止后不再补播。已删除 `pulseHomeHeaderEndpoint()`、关键帧、端点重武装与归位完成回调。`animateHomeHeaderTo()` 仅保留原有标题收放归位，不再启动第二段文字动画。

`syncHomeListBounce(section)` 在 `onDidScroll` 读取该列表真实 `currentOffset()`：顶边以负 contentStartOffset 归一；底边取尾部 ListItem（索引为任务数量）的 rect，加当前 offset、实际底部 padding，再减物理列表高度，计算正常最大偏移；短列表以起点作为底边下限。正值为顶部越界，负值为底部越界，普通区间为零。无有效几何或列表尚未绑定则恢复中性。`homeBounceSection` 隔离两列表回调，程序滚动、拖拽、停止及页面隐藏清理残留。

`homeTextScale()` 使用 `1 + clamp(越界vp, -72, 72) / 900`，即 18vp 为 2%，普通拉动范围内幅度成比例，极端越界限幅 8% 防止文字溢出。没有独立时钟或额外缓动，原生弹簧的速度差异通过实际位移自然反映到文字，原生回正时文字同时回正。布局位置、按钮、未来区域位置均不使用此缩放。

参考 npm CLI 的 List / Scroller 回弹及 onDidScroll 文档检索。首页脚本 72 处 assert 调用、运行 77 项；保留慢滑及快速回顶隔离，新增比例、上下边界、回落、归零、来源和清理验证。五脚本共 362 项通过，45 文件 ArkTS 检查、release 构建及手机覆盖启动 Smoke PASS。

手机录屏 `.tooling/home-underlap-20261111/native-bounce.mp4` 覆盖轻拉、两次上甩触底、快速下甩触顶；抽帧核对文字随回弹伸缩，最后恢复正常显示，完整标题 bounds `[54,135,1266,509]`。没有逐帧时延测量，不以录屏编码帧率证明应用帧率。未提交日程操作；其他设备和模式的覆盖限制不变。

最终 HAP SHA-256：`054CD9C3042D4438DA3DF1F532BA78277B2756FD79DA9F9A1CFD7E773A637D62`，版本保持 V1.3.0。


## 数量徽标与纵向非线性回弹补充

当日数量 Text 节点连同 padding、背景及圆角复用同一缩放。随后新增 `homeTextTranslate()`，把原生越界距离 d 映射为 `-12*d/(60+abs(d))` vp：触顶向上、触底向下，方向按用户要求；30vp 对应4vp，60vp 对应6vp，大幅拉动渐趋12vp。日期、品牌、完成概况、当日标题及数量徽标共用此平移，仍仅改变渲染位置，不影响列表、按钮或未来分栏的布局。没有增加动画时钟或结束回调，回正与原生位移同步。

新增6处位移断言，首页脚本现78处 assert调用、运行83项，通过；本轮未重复运行其它业务脚本。45文件ArkTS检查、release构建及手机覆盖启动 Smoke PASS。手机执行上下滑后标题恢复完整高度；本轮未另做录屏逐帧测量。README与交接说明已同步，版本未变。


## 纵向方向按用户真机反馈反转

用户反馈上一版实际纵向运动与预期相反，本轮将 `homeTextTranslate()` 从 `-12*d/(60+abs(d))` 改为 `12*d/(60+abs(d))`，保留幅度、曲线、缩放及归零时序。前一节的公式仅为历史实现。测试改为明确验证正 / 负回弹信号映射，避免把合成信号测试当作真机触底 / 触顶方向的证明；实际方向仍需按用户观察核对。


## 右侧按钮加入同款回弹

当日添加按钮与日历按钮各增加独立44vp Stack外层，clip(false)，复用 homeTextScale / homeTextTranslate。保留 IconButton 内部的按压缩放与材质，不把两个缩放写到同一节点，避免覆盖按压反馈；未来添加按钮仍不参与首页标题回弹。之前关于“按钮不参与”的描述为历史范围，已被本次用户要求取代。

45文件ArkTS检查和release构建通过，手机覆盖启动Smoke PASS。按真实按钮ID打开日历和添加当日日程，查到相应页面标题后关闭，点击入口正常，未填写或提交内容。本轮仅组件呈现接线，未新增或重复运行逻辑测试。


## 未来区域同款回弹与双向隔离（最新）

未来标题、数量徽标及添加按钮接入同款缩放和平移，`paneHeading(section)` 按自身分区取值。新增 `futureNativeOverscroll` / `futureBounceActive` / `futureTouchActive`，当日状态独立保留；`setListOverscroll` / `setListBounceActive` 只写对应区域。两个列表的滚动、停止和程序定位不会清空或覆盖对方的回弹。

未来 `homeListScroll` 在记录自身回弹来源后直接返回全部位移，不再消费顶部标题高度；未来触摸 / 停止 / 归位回调不处理当日标题状态，未来分区标题空白手势也不再控制日期栏。日期、概况及日历仅使用默认 today 状态。原有当日慢滑、回顶与按钮材质逻辑保持。

首页脚本新增10处隔离断言，当前88处 assert 调用、运行93项；覆盖未来上下滑、上下边界、同时回弹、停止 / 程序定位单区清理和三个节点接线。五脚本共378项通过，45文件ArkTS检查、release构建及手机覆盖启动Smoke PASS。

真机录屏 `.tooling/home-underlap-20261111/independent-future-bounce.mp4` 抽帧确认未来列表与对应标题 / 徽标 / 按钮响应时，当日内容及上方日期栏保持静止，未来滚动后顶部仍为完整高度。录屏状态胶囊引起的顶部安全区像素变化不是标题收放。未提交业务操作；未做帧率测量或其它设备回归。

最新HAP SHA-256：`AF63DF9348EEB78474736D94248942FA0BCA7DD002DC02AA161190E7D79F13FA`，版本未变。本文此前“未来驱动共享顶部标题”及“未来按钮不参与回弹”的记录均已被本节替代。
