# 序笺 · 桌面功能移植说明

> 阅读范围：前部功能、模型和业务规则已按现行代码核对；“工程验证与限制”及按日期追加的章节保留当轮事实，旧测试数量、截图与产物不代表当前 HEAD。现行功能见 [README](../README.md)，维护调用链见 [交接文档](../交接文档.md)。

本说明依据 `Planer` 的 README、AGENTS、design-qa、React 页面与组件、reducer、lib/data、store、Tauri 源码及业务测试整理。源码、资源、文档改动限定在 `PlanerHarmony`，未改动桌面 Planer 源码。移植初稿日期：2026-10-16；现行说明核对日期：2026-11-08。

2026-10-20 品牌更新：鸿蒙端应用正式名称为「序笺」，系统显示名、应用内文案和新手教程已统一。文中的 `Planer` 仍指原桌面项目或既有技术标识；应用商店介绍见 [应用商店文案](STORE-LISTING.md)。

## 阅读结论与实现计划

桌面版为 Tauri 2 + React 18 + TypeScript + Vite，业务集中在纯 reducer 与日期 / 数据工具中；Rust 负责本地 JSON 文件和 Windows 窗口能力。没有服务端和账号，主界面、设置、历史三个页面共享一份状态。核心不是按独立日期查询数据库，而是修改 `currentDate` 时迁移当日、未来与历史列表。

实现方案保持原有 Stage 脚手架和 `entry` 模块，编译 / 目标版本为 26.0.0，最低兼容版本为 6.1.1(24)：ArkTS 类定义数据，纯函数处理动作，页面持有 `@State AppData`，每次变更产生新状态。使用应用私有文件保存完整 JSON，以自然保存列表排序和历史快照。主页、打卡与设置通过同一入口的原生底部 Tabs 切换，历史作为设置子页，保留独立滚动控制器；不引入大型状态、路由或数据库依赖。

视觉统一使用桌面四套明暗配色、矩形圆角和字号层次，图标使用官方 SVG 及 SDK 系统符号。手机保留双列表结构，使用安全区、弹性高度、触控目标及原生底部半模态表单；卡片只保留编辑按钮，排序与移动通过长按拖动完成。本轮在原生页签基础上增加设置 / 历史固定标题、主题模式弹簧滑块、拖动拾起与落位反馈，并调整删除与分组提交流程；保留 API 26 原生材质且加入最低 6.1.1(24) 的版本保护。验证分为纯业务回归、持久化故障模拟、ArkTS 检查、lint、HAP 构建和设备冒烟 / 触控验收。

## 功能对齐矩阵

实现方式按现行代码整理；“已实现”只表示代码接线，不等同于全部设备验收。触控与设备覆盖按下表关联 QA 的具体轮次读取；旧 [业务验收](DEVICE-QA.md) 和 [界面验收](VISUAL-QA.md) 保留为历史证据，最新测试计数见 README。

| 电脑端实际功能 | HarmonyOS 现行实现方式 | 验证范围与证据 |
| --- | --- | --- |
| 当日 / 未来双列表 | ArkUI List；窄窗上下可调分区，窗口宽度达到 840vp 后左右分栏 | 已实现 |
| 新增、编辑、永久删除 | 原生 bindSheet 中的 TaskEditor；永久删除移至编辑表单底部并二次确认 | 编辑删除取消 / 确认已有实测，范围见 INTERACTION-QA |
| 未来起始 / 截止区间 | 起始 / 截止选择项共用一个 PlanerCalendar；起始缺省次日 | 已实现 |
| 完成、撤销完成 | 当日切换完成；未来默认勾选立即归档，可在手机设置开启保留至截止日结束（桌面卡片同步） | 已实现 |
| 完成百分比 | 编辑开关、步进滑块及快捷比例，行内进度条 | 已实现 |
| 当日未完成顺延 / 完成归档 | 日期前进状态转换，启动 / 前台 / 30 秒检查 | 自然跨午夜未完成顺延通过；已完成归档有业务回归及此前手动跨日证据 |
| 未来到期移入当日 | 仅截止日期触发，追加到当日末尾 | 已实现 |
| 选择今天及未来日期 | 日历预览及起止日期打点；预览 / 真实跨日分离，不提前归档 | 业务回归见 test-engine；后续未来浏览设备证据见 CHECKIN-FUTURE-QA，未穷尽所有组合 |
| 跨区移动保留隐藏区间 | MOVE_TASK；移至未来弹出日期表单 | 已实现 |
| 拖动排序、跨组拖动 | 识别后立即浮起、跟手及落位共用连续浮层；落位槽与相邻卡片弹簧避让，松手提交移动 | 回归计数见 README；连续浮层、排序及跨区操作见 INTERACTION-QA，复杂组边界长拖未穷举 |
| 当日 / 未来手动移动 | 长按卡片拖至另一分区；当日移至未来先确认日期，取消不提交移动 | 当日→未来取消 / 确认、未来→当日保留区间通过 |
| 分组目录、同名复用、草稿 | 模型目录 + 表单草稿；待确认名称随主添加 / 保存一并提交 | 草稿提交回归见 test-editor；直接保存归组的设备证据见 INTERACTION-QA |
| 空分组持久保留 | 目录独立于任务列表保存 | 已实现 |
| 分组标签长按删除 | 520 毫秒长按删态；两分区立即归未分组 | 标签删除并取消表单仍生效真机通过；全部两区边界未覆盖 |
| 分区删除组 / 整组排序 | 分组标题操作；整组移动纯逻辑 | 已有整组拖动设备验证，见 INTERACTION-QA 后续追加；全部边界组合未穷尽 |
| 关闭分组保留归属和自由顺序 | 设置仅控制显示与是否收敛同组 | 已实现 |
| 当日 / 未来独立自动编号 | 使用各区数组位置，从 1 开始 | 已实现 |
| 完成首项后自动定位 | Scroller + todayAnchorId | 已有实际滚动定位验收，范围见 SCROLL-FORM-QA |
| 双列表比例记忆 | 垂直拖动分割条、Settings 保存 | 已有平板全屏 / 悬浮窗验证，见 TABLET-QA；未穷尽窗口及大字体场景 |
| 历史按日期倒序 | HistoryView | 已实现 |
| 历史恢复 / 永久删除 / 清空 | RESTORE 与确认对话框 | 已实现 |
| 四配色 × 浅深主题 | Theme / Palette；模式支持点击和拖动弹簧滑块 | 真机拖动浅→深、海盐浅色 / 森林深色图标复验通过；全部组合未穷举 |
| 跟随系统主题 | 系统配置监听 → AppStorage，隔离应用手动颜色覆盖 | 上一轮恢复跟随系统浅色通过；本轮未进行真实 OS 深浅切换 |
| 页面切换及独立滚动位置 | 主页 / 打卡 / 设置同级原生 Tabs；设置 / 历史固定 HDS 标题、滚动渐变模糊；独立 Scroller | 设置标题、历史返回与 45 行内容滚动通过；全部滚动记忆组合未穷举 |
| 6.1.1(24) 至 API 26 适配 | 编译 / 目标 26.0.0，最低 6.1.1(24)，版本分支和严格兼容检查 | 静态检查及构建通过；后续已做 API 24 基础验收，见 TABLET-QA，未覆盖当前全部功能 |
| 本地优先、自动保存 | 沙箱 JSON 串行快照、临时文件替换、备份 | 已实现 |
| Windows 托盘、置顶、全屏检测、缩卡、开机启动 | 手机系统前后台；原字段仅兼容保留 | 平台专属，不模拟桌面能力 |
| 普通日程搜索 / 筛选、标签多选、提醒、重复、导入导出、网络同步 | 桌面未提供对应移植能力 | 普通日程仍无这些能力；打卡另有周期规则和今天 / 全部计划筛选，见 README |

分组为单一 `group` 字符串，每条任务只属于一个组；不是多标签系统。日期选择只调整浏览日期与可见分区，不触发真实跨日归档；`lastRolloverDate` 独立记录实际跨日进度。

## 数据模型

日期键统一使用本地时区 `YYYY-MM-DD`，时间戳使用 ISO 字符串。

| 类型 | 字段 |
| --- | --- |
| Task | `id`, `text`, `createdAt`, `scheduledDate`, `completedDate`, `group`, `startDate`, `dueDate`, `completed`, `completedAt`, `progress`, `plannedDate`, `archivedAt`, `checkInId`, `checkInKey` |
| HistoryEntry | `date`（归档分组日期）, `tasks` |
| AppData | `version=1`, `currentDate`, `lastRolloverDate`, `todayTasks`, `futureTasks`, `groups`, `history`, `checkIns`, `checkInRecords`, `settings`, `todayAnchorId` |
| Settings | `autoNumber`, `progressDefaultZero`, `autoScrollNextOnComplete`, `showGroups`, `todayPaneRatio`, `themeMode`, `colorPreset`, `retainCompletedFutureUntilDue`；兼容保留 `alwaysOnTop`, `autoHideFullscreen`, `shrinkOnBlur`, `closeAction`, `launchAtStartup` |

`scheduledDate/completedDate/group/startDate/dueDate/completedAt/plannedDate/archivedAt` 可为 `null`；`progress` 为 0–100 的整数或 `null`。读取后归一为类实例并补默认值。已有空分组保留顺序，旧数据只从当日 / 未来任务补齐分组目录，不从历史补齐。

动作通过 `new AppAction(type)` 构造。`group/startDate/dueDate/progress` 为可选字段：`undefined` 表示保留，`null` 表示清除。`SET_SETTINGS` 提交完整 Settings；`REORDER` 使用 `from` 与 `toIndex`；`MOVE_TASK` 的 `to` 表示 `today/future`，`toIndex` 为移除源任务后的目标数组位置。`MOVE_GROUP.toIndex` 则是移除整组前的数组边界。

打卡完整字段和迁移入口见 [CheckInModel.ets](../entry/src/main/ets/model/CheckInModel.ets) / [CheckInEngine.ets](../entry/src/main/ets/model/CheckInEngine.ets)；字段维护契约见 [交接文档](../交接文档.md)。

## 必须保留的业务规则（按现行代码核对）

1. 未来任务新建按截止日期升序插入，后续手动排序不会被每次保存强行重新排序。编辑未来任务会重新按截止日插入，这与桌面一致。
2. 起始日期仅展示区间与日历标记；到期迁移以截止日期为准。未来任务移入当日后不显示或编辑隐藏区间。
3. 仅真实日期推进执行跨日：已完成当日任务按 `completedDate` 归档，旧数据缺失时用此前 `realDateOf(data)`；未完成任务顺延，到期未完成未来任务追加到当日。`SELECT_DATE` 不归档，也不推进 `lastRolloverDate`。
4. 浏览日期回退不会撤销历史。仅把当日中隐藏截止日更晚的普通任务移回未来；关联打卡日程不能因此移入未来列表。
5. 设置进度 100 会置完成，低于 100 会取消完成；清除进度只清百分比。普通日程勾选不覆盖原 progress；关联打卡另经 `syncCheckInCompletion()` 同步，启用进度时完成设为 100，撤销从 100 变为 0。
6. 普通未来日程“勾选完成”默认立即归档；开启 `retainCompletedFutureUntilDue` 后，截止日未过的完成项保留至截止日结束并可撤销。编辑进度 100 不走立即归档动作，仍按 `editTask()` 的日期与保留设置决定分区。打卡未来周期不进入该列表。
7. 普通历史恢复清除完成与归档信息、保留原进度，重新记录计划日；恢复到真实今天清除 dueDate，恢复到未来浏览日的“当日”则令 dueDate 为该浏览日，startDate 保留。恢复到未来优先选定日期或原 plannedDate。关联打卡历史通过 `CHECKIN_UNDO` 恢复原周期，不能恢复为未来日程，进度遵循打卡撤销规则。
8. 删除日程是永久删除，不进入历史。历史不是所有删除记录的回收站，仅保存已完成的归档日程。
9. 分组开启时保持每组唯一连续段；若组被拆散，按每组最右成员位置重新聚拢，组内相对顺序不变。关闭分组时不聚拢、不修改隐藏组归属。
10. 显式删除组不删任务。分区标题处理当前区；表单标签删除立即依次处理两区。组目录从最后一个活动分区移除时，同时清除打卡计划及今日 / 未来周期的该组归属，避免后续生成复活标签；历史组名保留，恢复实际使用的历史任务时可重新加入目录。
11. 只有完成当前第一个未完成的当日任务才更新下一项锚点。关闭自动定位清锚点，取消完成和普通编辑不触发滚动。

## 桌面来源差异及手机适配

下表中的 README、HistoryPage 和测试数字指移植时的桌面来源，不是当前鸿蒙文档缺陷；现行规则以上节为准。

| 来源差异 | 本工程处理 |
| --- | --- |
| README 的恢复规则未写明原计划日仍在未来的情况 | 以 HistoryPage 代码为准，直接恢复原未来日期 |
| README 称任务“长按拖拽”，桌面实际在指针移动超过 6 px 时启动；标签删除才是 520 毫秒长按 | 手机采用原生长按拖动，标签删除保持 520 毫秒 |
| README 用“完成”概括未来归档，而编辑进度 100 没有立即归档 | 保留代码行为并增加回归断言 |
| 普通历史恢复保留 progress，可能出现未完成状态但 progress=100 | 普通日程保留该数据语义；关联打卡按上文独立规则处理 |
| `design-qa.md` 为较早验收快照，测试数量为 112 / 68 / 49 | 当前桌面脚本断言为 84 / 123 / 128 / 15 / 5；本移植引擎使用 84 项桌面快照与 19 项补充回归 |
| 桌面任务卡右侧编辑和删除 | 手机卡片仅保留编辑按钮，长按拖动完成排序与移动；永久删除位于编辑表单底部并二次确认，原操作面板已移除 |
| 桌面创建分组需先局部确认，直接保存日程会漏掉仍在填写的组名 | 本轮手机端补齐此交互缺口：非空待确认组名随主添加 / 保存一并提交；取消、空白及移动模式不误提交。未修改桌面代码 |
| 桌面为中央弹窗及鼠标窗口操作 | 手机为原生底部半模态、可滚动表单和系统返回手势 |
| 桌面设置通过顶部入口打开 | 手机主页 / 打卡 / 设置采用同级底部页签，历史仍由设置进入 |

## 界面架构与平台约束

- `Index.ets` 使用原生 `Tabs` / `BottomTabBarStyle`，主页、打卡与设置同级，历史从设置进入。索引采用 `index: $$this.activeTab`，`displayedTab` 在动画开始时同步图标，文字由原生选中颜色控制。`PlanerTabsModifier` 在 API 26 启用悬浮样式，旧系统使用普通底栏；内容保留底部安全间距。
- `SettingsView` 与 `HistoryView` 使用 `HdsNavigation` 的 MINI 固定标题与独立于 Scroller 的 `GRADIENT_BLUR` 空间渐变，标题不随内容消失。设置保持同级页面，无返回按钮；历史使用固定返回入口。窗口全屏布局且系统栏透明，`avoidLayoutSafeArea: true` 使标题主动避让系统栏，`enableComponentSafeArea: false` 使内容继续滚入标题及状态栏背后；Scroll 内部初始留白使用实际 safeTop + 标题高度（设置 56vp、历史另留 16vp），留白随内容滚走。MINI 标题在 `titleBar` 配置后指定。HDS 标题材质是 SDK 独立能力，不等同于把 API 26 `systemMaterial` 任意作用到普通卡片。
- `ThemeModePicker.ets` 保留三项固定文字与无障碍按钮，滑块前景通过裁切显示选中颜色。点击或水平拖动改变落点；跟随速度轻微拉伸，松手后弹簧回位；取消手势回到已保存模式。主题颜色仍采用 360 毫秒非线性缓动，位移 / 按压 / 展开采用弹簧曲线；物理弹簧不保证固定毫秒结束。
- 日程与分组的拾起、跟手和落位使用 Index 连续浮层及共享卡片视觉；早期原生预览方案已由后续改造替代。落点再转换为真实业务动作，整组仍只支持同区排序。当前结构与过程证据见 [交互验收](INTERACTION-QA.md) 的连续落位及分组展开追加章节，不照搬下方最初的预览方案。
- `TaskEditor` 的永久删除移到编辑页底部，宿主负责确认和保存；取消确认保留当前草稿。分组输入不再依赖先点击局部确认：主添加 / 保存采纳非空待确认名称，同名复用，空白名称保留已有选择；取消创建 / 整表、隐藏分组、移动模式与无效表单保持原语义。
- `Appearance.ets` 集中维护 Motion、Materials 与原生底栏兼容分支。API 26 的能力查询、材质构造、底栏属性和弹层选项均用直接 `deviceInfo.apiAvailable('26.0.0')` 保护，不能以返回 `undefined` 代替保护高版本调用。`module.json5` 的 `ohos.arkui.UIMaterial.state=enable` 作用于系统支持的组件；不支持的新能力回退到可读背景。
- 输入区、表单分区、按钮和整张半模态分别使用当前 `Appearance.ets` 工厂及共享承载组件；不再把所有控件概括为仅使用 `Materials.inset`。具体承载、分档和回退读 [退化指南](../沉浸光感退化排查与开发避坑指南.md) 与 [表单布局验收](EDITOR-LAYOUT-QA.md) 的最新追加。
- `PlanerIcon` 使用官方 SVG 和已核验系统符号；增强 SVG 解析在最低 6.1.1(24) 可用，颜色通过 `ColorMetrics` 转为 0–255 通道，交给 `drawing.ColorFilter.createBlendModeColorFilter(..., SRC_ATOP)`；这是官方 ResourceColor 重载使用的混色方式，最低兼容版本也可用，保留原始透明度及 mask 镂空。底栏 SVG 适配副本只调整根尺寸 / viewBox，原下载资源不变。
- `EntryAbility` 使用最低兼容版本可用的 `onSystemConfigurationUpdated` 订阅真实系统色，销毁时注销。全屏窗口中读取并监听系统栏、挖孔及导航指示器避让区，首页单独补顶部安全区，页签 / 历史承载层仅补底部安全区；主页面使用 `KeyboardAvoidMode.NONE`，表单按实际键盘交叠局部避让，并清理焦点与窗口监听。主机检查不能替代键盘、系统色切换或新标题的设备验收。

版本配置位于 `build-profile.json5`：`compileSdkVersion` / `targetSdkVersion` 均为 `26.0.0`，`compatibleSdkVersion` 为 `6.1.1(24)`，`app.products[].buildOption.strictMode.apiCompatibilityCheck` 为 `error`。版本写法依据本机 SDK 26 的 DevEco CLI 官方工程配置文档与 Hvigor schema；保留脚手架与签名字段。最低版本配置表示安装下限；API 24 已有基础布局实测，见 [平板验收](TABLET-QA.md)，当前功能的完整降级范围仍需逐项复验。

## 本地保存与权限

存储位置为 `UIAbilityContext.filesDir/data.json`，与桌面 `%APPDATA%` 文件没有自动同步。保存按调用顺序排队，调用时固定 JSON 快照；临时文件写入、同步和读取校验完成后才替换主文件，并保留上一份备份。首次读取失败时不进入可编辑状态，防止覆盖原数据。

业务不需要公共文件访问、网络、通知或悬浮窗权限，因此不增加相关权限。继承脚手架的 EntryBackupAbility 配置，但没有新增用户可操作的导入导出功能。后台跨日依靠返回前台时检查，不申请长期后台任务。

## 工程验证与限制（2026-10-16 历史记录）

以下仅保留该轮验收。后续 API 24 验证见 [TABLET-QA](TABLET-QA.md)，最新测试计数与打卡修复见 [README](../README.md)；不要把本节“尚未验证”理解为后续从未验证。

运行步骤以根目录 [README](../README.md) 为准，使用 `scripts/deveco.ps1` 包装 DevEco CLI。初期 CLI 检查曾产生工具默认用户日志，后续将 CLI 日志 / 缓存定向项目；未修改用户工具配置，也未删除外部工具日志。

| 验证项 | 本轮状态 |
| --- | --- |
| 纯业务回归 | `node scripts/test-engine.mjs`：103 项断言通过，实际 ArkTS 源文件内存转换 |
| 持久化契约 | `node scripts/test-storage.mjs`：18 项断言通过，实际存储服务 + 内存文件接口模拟 |
| 编辑提交回归 | `node scripts/test-editor.mjs`：31 项断言通过，真实 TaskEditor 方法 + 实际业务引擎；不验证渲染和触摸 |
| 拖动回归 | `node scripts/test-drag.mjs`：37 项断言通过，含 240 种边界组合；真实 Index 拖动方法 + 业务引擎 |
| ArkTS | 最终全工程 17 个文件通过，0 error，包含 `@State dropGroup` 修订 |
| lint | 0 error / 3 warning；组件抽取性能建议，未全局禁用规则 |
| Hypium Local Test | 本轮 5 pass / 0 failure / 0 error，BUILD SUCCESSFUL |
| debug 构建 | 最终签名构建 BUILD SUCCESSFUL |
| 安装与启动 | 最终 signed install success / Smoke: PASS；重启后原数据、未来空及分组目录核对通过 |
| 视觉与触控 | 固定标题 / 渐变模糊、滑块浅→深、图标明暗色、单卡排序 / 跨区、编辑删除 / 分组直存通过；见交互记录 |
| 自然跨午夜 | 现场 10/15→10/16 自动顺延，原三条未完成任务保留，没有手动改日期 |
| 6.1.1(24) 实机 | 尚未验证；静态版本检查不能证明运行体验 |

Hypium 5 个用例覆盖归档顺延、未来恢复、进度、空组和日期回退。命令为 `scripts/deveco.ps1 hvigor test -p module=entry -p coverage=false --no-daemon`，报告位于 `entry/.test/default/intermediates/test/coverage_data/test_result.txt`，本轮结果为 `Tests run: 5, Failure: 0, Error: 0, Pass: 5, Ignore: 0`。主机测试和内存文件模拟不能替代设备 UI / 文件系统验证。

用户已在 DevEco Studio 配置签名，调试产物路径为 `entry/build/default/outputs/default/entry-default-signed.hap`。本轮已通过启动冒烟和记录中的触控流程，固定标题与图标回归已修复并复验；最后一次落点状态修订已包含在最终检查 / 签名构建 / 安装 / 启动通过的产物中。模拟器实例和系统镜像仍未配置。

本轮中间验证发现并修复以下问题：HDS 对显式 `LengthMetrics.vp` 模糊偏移的运行时解析不接受，现省略可选偏移并使用平台默认值（0 → 8 vp）；历史标题 `stackBuilder` 需要显式保留组件 `this` 的回调，已调整以修复首次启动崩溃。此外，重复顶部安全区导致标题布局偏移，已修正 HDS 安全区设置并用截图 36 / 37、39 / 40 验收。旧颜色矩阵的单位假设造成 SVG 变白，已改用官方 Drawing SRC_ATOP 路径并在海盐浅色 / 森林深色复验；先前矩阵代数测试不能作为正确渲染证据。SDK 类型检查与主机公式测试都不能代替组件运行时和设备渲染检查。

本轮证据与数据清理详见 [交互验收](INTERACTION-QA.md)。临时任务及 45 行历史样本已删除，A / B 测试组清理完成、历史为空；用户原有「1」「2」「3」顺序和未完成状态保持，现场设置为 `showGroups=true / light / seasalt`，日期自然进入 2026-10-16。最终重启后确认当日 0/3 完成、未来为空；新增表单仅「未分组」与新建入口，随后取消并回到主页，结束截图为 [41](screenshots/41-final-clean-home.png)。过程截图只证明明确记录的局部行为；最终标题使用 36 / 37、39 / 40，图标配色使用 35 / 38。

[上一轮界面验收](VISUAL-QA.md) 与 [较早业务验收](DEVICE-QA.md) 保留历史覆盖和调试背景，不作为当前整体渲染或数据清理状态证明。

2026-10-16 后续改为全屏窗口与透明系统栏，根背景覆盖上下安全区，内容可从渐进模糊区穿过状态栏。首页控件与底栏继续避让；最终设备截图 47–52 见 INTERACTION-QA.md 末尾。`previews/PlanerPreview.ets` 提供 390×844 真实组件内存样例，入口通过 ArkTS 检查但未实际渲染。`scripts/inspect-ui.ps1` 输出可见控件文本、边界和交互属性，辅助定位，不修改应用数据，也不能代替视觉判断。

仍需覆盖 6.1.1(24) / 不支持材质设备、动画帧率、其他屏幕与大字体、真实 OS 深浅主题切换；复杂分组边界长拖、整组拖动全部组合、强杀保存以及自动定位 / 分区比例 / 滚动记忆的全部路径未完整验收。自然跨午夜已验证未完成日程顺延，同一午夜已完成归档和未来到期的组合尚未现场验证。


### 后续拖动反馈修订（2026-10-16）

- Index 使用独立 liftId / liftSection / liftIsGroup 记录长按视觉状态；在 onPreDrag 的 READY_TO_TRIGGER_DRAG_ACTION 回调即时启动上浮弹簧，不等待 onDragStart 的移动阈值。此阶段不设置真实拖动来源、不创建落点或修改业务数据。
- 继续按住到 PREVIEW_LIFT_STARTED 时交接原生浮起，保留 isLiftingDisabled=false；关闭默认按压缩小，避免与提前上浮相抵消。Up / Cancel、原生取消 / 落回、真实拖动开始 / 结束及页面退出都清理状态，按来源匹配避免旧回调误清新反馈。
- GroupDragPreview 使用当前分组的组名、数量、前两条任务与剩余数量制作主题化叠层圆角卡片，通过 dragPreview 的闭包 Builder 同时用于浮起和拖动。预览不含编辑 / 删除按钮，不叠加模糊采样；真实 MOVE_GROUP 路径保持原有校验。
- 用户自行设置的 Materials.dialog REGULAR / #40 原样保留。半模态下拉光感偏移是本轮选做未修项：官方 LightEffectOptions 只有 color，没有位置校正入口；本轮没有关闭光感来代替坐标修复。


## 2026-10-16：拾起绘制边界、连续边缘滚动与编辑避让

- List 视口向两侧各扩 16vp，再以等量内边距维持卡片原横坐标与宽度；`clipContent(ContentClipMode.BOUNDARY)` 将内边距纳入绘制范围，上下各预留 12vp。拾起放大与阴影可在留白内绘制，同时保留纵向列表边界。
- 源卡的 `shadow` 与 `dragPreviewOptions.modifier` 使用同一个 `liftShadow`，显式设置中性颜色、半径与偏移。预览不再启用默认阴影；静止卡片显式透明，避免 API 26 零半径阴影行为造成残留。原生与自定义拾起仍以系统 `onPreDrag` 阶段交接。
- 分组标签的选择态采用实心轻色与实线轮廓，新建入口为加号虚线按钮；删除态的叉号固定在右上角，标签本体以小角度往返弹簧动画提醒。关闭、提交、取消删除态和组件销毁时清理摇摆计时器。
- 页面与半模态均使用 NONE 键盘模式，避免全页缩放或重复避让。TaskEditor 通过主窗口 `keyboardHeightChange` 与初次 TYPE_KEYBOARD 区域读取，计算当前弹层底边同键盘顶部的交叠，只更新自身底部内边距；中间 Scroll 收缩、固定按钮抬起。根节点与输入框统一使用 `getPositionToWindowWithTransform()`，包含半模态位移；普通 Area/globalPosition 的 y 在真机为 0，不能用于此处的可见底边。关闭时注销相同回调，阻断迟到异步；布局变化后局部滚动聚焦的输入框。未改用户当前 `Materials.dialog`（REGULAR / #40）及普通 inset 的 #65 通透度。

- 边缘滚动使用官方 FrameCallback / postFrameCallback，一个待处理帧按代次取消，按帧时间推进 Scroller.scrollBy。距上下边缘采用对称平滑速度，最大 420vp/s；滚动后按可见节点几何重算落点，不靠手指继续移动触发。标题、卡片、落位槽与列表空隙都跟踪指针；取消、非法跨区、边界、页面离开与弹层打开时停止。末尾节点必须有有效可见几何；松手时补算最后一次滚动，父子重复 Drop 不会重复提交。

本节记录实现方案，真机结果与主机回归范围见 `INTERACTION-QA.md` 最新追加章节。


## 2026-10-22 手机端补充能力

本节教程数量及版本策略是当轮状态；当前配置见 `TutorialConfig.ets` 和 README「新手教程」。

- `Settings.retainCompletedFutureUntilDue` 为布尔值，默认 `false`，旧数据缺失时按关闭读取。开启后未来完成项保留至截止日当天结束，次日按截止日期归档；关闭时已保留项立即归档。完成 / 取消与跨日归档均由共享引擎执行，卡片写回读取同一文件中的设置。未完成未来日程到期转入当日的规则保持。
- 新手说明为原生 `bindSheet` 近全屏底部面板，使用既有主题材质、六项配置及逐条弹簧入场。首次标记版本维持兼容，已关闭教程的用户更新后不强制重看。


## V1.1.0 收尾（2026-10-22）

- `currentDate` 继续表示当前浏览日；新增 `AppData.lastRolloverDate` 记录真实跨日进度，日历只发 `SELECT_DATE`，真实前台日期检查发 `ROLLOVER_TO`。停在未来页也不会漏掉午夜归档。
- `Task.scheduledDate` 保存原计划日，`Task.completedDate` 保存完成操作对应的真实日；字段均向后兼容，JSON 版本仍为 1。浏览未来新增的当日安排带所选计划日期，回到真实今天时回归未来分区。
- 实际延期按日历天差显示，未来预览以“预计延期”区别；旧任务没有计划日时只使用可确认的日期迁移。手动重新安排 / 历史恢复重新记录计划日，普通自动顺延不重置。
- 主应用分组与操作按钮使用 `PlanerControlModifier` 统一版本 / 能力回退，不叠加额外模糊。桌面卡片的完整 ImmersiveMaterial 构造路径经编译仍被拒绝，当轮保持原半透明背板；之后改为主题渐变，见 [主题渐变验收](WIDGET-GRADIENT-QA.md)。
- 详见 [V1.1.0 收尾记录](V110-FINAL-QA.md)。
