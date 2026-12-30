# 早期实现笔记

摘自旧交接文档，保留打卡周期、状态复制、存储和卡片接口的设计背景。章节编号、名称及实现细节沿用原记录，文中约束只说明当时的适用条件。现行入口见[维护地图](../交接文档.md)，协作约定见 [AGENT.md](../AGENT.md)。

## 4. 核心调用链与状态所有权

### 4.1 主应用启动、动作、落盘

```text
EntryAbility.prepareWindow()
  → loadContent('pages/Index')
Index.aboutToAppear() → load()
  → PlanerStorage.load(context)
  → normalizeData(raw) → normalizeCheckIns(data, raw)
  → data = 模型实例；ready = true
  → checkDate() → 必要时 ROLLOVER_TO
  → CHECKIN_SYNC → restoreAnchor / initializeTutorial / syncForm

组件 onAction(AppAction)
  → Index.dispatch(action)
  → 先处理真实跨日 → 校验打卡动作
  → animateTo(... this.data = reduce(this.data, action))
  → updatePalette / persist / 必要的 restoreAnchor
  → PlanerStorage.save(context, data)
  → 最新保存成功回调 → FormSync.sync(...)
```

`Index.data` 是主业务状态。组件可以维护输入草稿、滚动位置和临时反馈，但不应自建第二份业务文件或直接改父状态列表。`reduce` 的新引用同时驱动视图更新。`Index.persist()` 用 `saveRevision` 忽略过期保存结果；界面派发成功与异步文件保存成功是两个时点，不能把同步回调的空字符串当作已经持久化。

系统桥接见 `EntryAbility` 与 `Index` 的 `@StorageProp`：`systemDark` 表示真实系统颜色；`planerSafeTop/planerSafeBottom` 为 vp 安全区；`planerForeground/planerBackground` 是生命周期时间戳。它们不是 `AppData` 的持久化字段。新增监听要同时检查注销及离场回调。

### 4.2 打卡编辑为什么能更新两个页面

```text
CheckInEditor.onSave(item, progress?)
  → CheckInView.saveItem() → CHECKIN_SAVE → Index.dispatch()
  → PlanerEngine.reduce() 克隆状态
  → applyCheckInAction()
      saveItem() → syncCheckIns() → saveProgress()
  → syncCheckInCompletion() → settle() → 返回新 AppData
  → CheckInView.dataChanged()
      overallStats + refreshSelectedDerived()
      selectedStats / selectedTimeline / selectedFutureTimeline
```

定位“改名、改期后未刷新”要沿整条链检查，不能在某个 Builder 临时替换显示文本。`CheckInView` 的 `selectedId`、`timelineLimit`、`futureLimit` 变化也会触发派生刷新。进度草稿与目标日期的联动另查 `CheckInEditor.progressTargetChanged()`、`progressDirty`，不要用外部更新覆盖已经手改的草稿。

### 4.2.1 结束 / 历史打卡 / 恢复

```text
CheckInView.managementSection「结束打卡」→ confirmAction('CHECKIN_END')
  → Index.dispatch → validateCheckInAction → reduce → applyCheckInAction
  → endCheckIn(): endedDate=今天、paused=true、补开放暂停区间
      → 移除未完成的当日 / 未来关联日程（已完成保留），周期快照不动
  → CheckInView 关闭弹层；结束计划不再进入 active()/paused() 分区

Index.navigate(4) → CheckInHistoryView（设置 → 数据与历史 → 历史打卡）
  恢复 → Index.confirmRestoreCheckIn → previewCheckInRestore()
      → 弹窗显示恢复日与下一期名称 → CHECKIN_RESTORE
      → restoreCheckIn(): 清 endedDate、暂停闭合到恢复日、syncCheckIns()
  永久删除 → Index.confirmDeleteEndedCheckIn → CHECKIN_DELETE → purgeCheckIn()
  清空 → Index.clearCheckInHistory → CHECKIN_CLEAR_ARCHIVE → purgeEndedCheckIns()
```

编号连续性依赖暂停区间：[结束日, 恢复日) 不占周期，`countPeriods()` 跳过该段，`rangeAfterPeriods()` 从最后生成名称继续。不要把结束实现成只改 `paused` 而不补区间，否则恢复后会按日历天跳号；也不要把结束实现成 `deleted` 墓碑，归一化会 purge 掉全部记录。

### 4.2.2 从某期日程设置本期进度

```text
Index.openEditor(section, task)  // task 带 checkInId / checkInKey
  → checkInRequestedKey = task.checkInKey → CheckInView.requestedKey
  → openRequestedItem(): openDetail(item) 之后 progressKey = requestedKey
  → CheckInView.editSelected() → CheckInEditor.progressKey
  → CheckInEditor.progressRecordFor(): 该期已有非 pending 快照且不晚于真实今天时取该期，否则回退 checkInEditableRecord
  → onSave(item, progress, progressKey) → CHECKIN_SAVE 的 key
  → saveProgress(progressKey): 只写该期快照及其关联日程，不补造过去快照
```

`openDetail()` 会先清空 `progressKey`，因此从列表或新建入口进入时仍按今天 / 下一有效周期；只有请求入口会在 `openRequestedItem()` 中重新设置。不要把该 key 用于计划本身（名称、节律、暂停）的写入。

### 4.2.3 每周 / 每月配额模式

2026-11-11 的展示 / 置顶调整取代第 2 节 2026-11-10 快照中的主页目标卡行为；旧验证记录保留，不作为新入口的验收证明。

- `CheckInItem.quota`（0 = 固定星期 / 日期；每周 1–6、每月 1–28）、`carryOver`、`quotaPinned`；`CheckInSchedule` 只同步保存配额计算需要的 `quota` / `carryOver` 供历史窗口使用。`quotaPinned` 缺省 `true`，显式 `false` 保留；旧 `showQuotaCard` 退役，不映射为置顶值。
- 配额记录按天聚合：`CheckInRecord.count` + `entries: CheckInEntry[]`，同一天可多次完成；固定模式记录保持原字段，`entries` 为空。
- 窗口：周一开始的 7 天或自然月。`quotaStatus()` 从当前连续配额版本逐窗口计算 `target = base + debtIn`，`debtOut = carryOver ? max(0, target - completed) : 0`，欠账不封顶。
- 完成 / 撤销：`CHECKIN_QUOTA_ADD`、`CHECKIN_QUOTA_REMOVE`；后者只允许撤销当天最后一条，且计划名称必须仍是该条的下一名称。固定动作对配额计划一律拒绝。
- 命名：`item.name` 表示下一次完成，`+1` 成功时使用该名称并调用 `nextCheckInName()` 前进一次；漏做的次数、欠账窗口都不占编号。
- 生成隔离：`syncCheckIns()`、`checkInFutureTimeline()`、`checkInTimeline()`、`checkInEditableRecord()` 均跳过或拒绝配额计划；次数配额只在打卡页由 item + 窗口派生，不写入 `todayTasks` / `futureTasks`，首页不再有配额卡片。固定日期打卡的日程联动保持原样。
- 统计：`checkInQuotaStats()` 按窗口基础配额累计，单周可超过基础目标，总完成率封顶 100%；已结束计划的历史窗口只要有完成就仍计入。
- 展示与排序：`CheckInView.active()` / `paused()` 在各分区内将开启 `quotaPinned` 的次数配额稳定前置，`todayItems()` / `otherDays()` 再按原有规则过滤；不改写 `data.checkIns` 顺序，取消置顶恢复存储相对顺序。编辑器随 `CHECKIN_SAVE` 保存置顶；详情「置顶显示」单独走 `CHECKIN_QUOTA_PIN`（`id` + 布尔 `quotaPinned`），不重解析旧编号或触发周期同步；`+1` / `−` 仍走 `dispatch()`。当日完成不重排，暂停 / 非今日项不越区，已结束项只进历史。具体边界与验收项见 [配额设计](CHECKIN-QUOTA-DESIGN.md)。

### 4.3 桌面卡片是另一个写入来源

```text
WidgetCard.postCardAction(message)
  → EntryFormAbility.onFormEvent() → handleEvent()
  → CardWriter.toggleToday() / completeFuture()
  → CardSnapshot.load() → reduce() → 写回 data.json
  → refresh(当前卡片) → refreshAll()

EntryAbility.onForeground()
  → planerForeground → Index.foregroundChanged()
  → 若 saving：foregroundSyncPending，延后处理
  → await adoptExternalChange()
  → checkDate() → CHECKIN_SYNC → syncForm()
```

**前台恢复必须先采纳磁盘，再做跨日、打卡生成和推送。** `adoptedRaw` 用于变更比较，不是锁；保存或拖动期间不直接采纳外部状态。增加新的后台写入源时，需要重新评估并发策略，不能仅复制一次读改写。

## 5. 内部接口与系统接口契约

### 5.1 业务与组件接口

完整字段定义查 `PlanerModel.ets`、`CheckInModel.ets`，基础动作约定查 `PORTING.md`。下面只补当前打卡及跨模块调用契约。

| 真实接口 | 输入 / 输出与调用注意 |
| --- | --- |
| `PlanerEngine.reduce(state: AppData, action: AppAction): AppData` | 统一业务入口，通常克隆后返回新状态；必须接住返回值。底层打卡辅助函数会原地修改传入的克隆，UI 不直接调用它们代替 reducer。 |
| `validateCheckInAction(data, action): string` | 空字符串表示校验通过，其余为用户错误文本。`applyCheckInAction` 内还会校验，但非法动作直接返回，不抛异常替 UI 提示。 |
| `parseCheckInName(name): CheckInNamePattern` | 使用 `valid/error/mode` 判断结果；模板还包含前后缀、分隔符及数字宽度。不要另写正则丢掉前导零语义。 |
| `nextCheckInName(item): string` | 编辑器下期提示，失败为空；不适合推算任意指定日期。 |
| `isCheckInDate(item, key): boolean` | 按该日期有效节律和暂停区间判断；星期编码是 JS `getDay()`，周日为 0。 |
| `previewCheckInRecord(data, itemId, key): CheckInRecord \| undefined` | 只读副本；读取既有快照或投影，不能把返回值当作已保存记录。 |
| `checkInTimeline(data, itemId, limit=180)` / `checkInFutureTimeline(..., limit=30)` | 返回周期数组；前者倒序、后者正序。视图实际先取 60 条历史，再用 `slice().reverse()` 拼接未来；不要混淆引擎顺序与屏幕顺序。 |
| `checkInEditableRecord(data, source)` | 返回编辑草稿节律对应的周期或 `undefined`；进度适用日期和提交校验共用，不自行从 UI 当前选中日推断。 |
| `checkInStats(data, itemId='', through=actualDate(data))` | 返回 `CheckInStats`；`rate` 使用 0–100 单位。视图缓存失效时重新计算。整体查询（`itemId` 为空）排除已结束计划及其记录，按 `itemId` 查询仍返回该计划自己的历史统计。 |
| `previewCheckInRestore(data, itemId): CheckInRecord \| undefined` | 已结束计划的恢复预览：返回恢复当天或之后第一个有效周期会生成的记录（含名称）。与真实恢复共用 `restoredCheckIn()` + `checkInEditableRecord()`；不是已保存记录，也不是任意未来日期的投影。 |
| `CheckInEditor.onSave(item, progress?): string` | 同步业务反馈，空串允许表单继续收尾；异步保存失败由根页面反馈。 |
| `CheckInBackfill.onComplete(key, name): string` / `onAdvance(key): string` | 同样返回同步错误文本；组件捕获异常并在提交调用期间防重，后续 Prop 更新重算日历，不等待异步落盘。 |
| `TaskEditor.onAction(action): void` | 新建、编辑和移动共用；永久删除确认由宿主处理。改变接口时同时查三种表单模式。 |

打卡动作扩展点：`CHECKIN_SAVE` 传 `checkIn` 和可选 `progress`；再传 `key`（有效、不晚于真实今天且已有非 `pending` 快照）时，`progress` 只写入该期而不是今天 / 下一有效周期，没有快照的过去日期不会补造。完成、撤销、补卡、提前打卡传计划 `id` 与周期 `key`；暂停、恢复暂停、删除、结束传 `id`；`CHECKIN_RESTORE`（从历史打卡恢复）传 `id`；`CHECKIN_SYNC` 与 `CHECKIN_CLEAR_ARCHIVE`（清空历史打卡）无额外参数。配额计划另用 `CHECKIN_QUOTA_ADD` / `CHECKIN_QUOTA_REMOVE`（`id` + 当天），独立置顶用 `CHECKIN_QUOTA_PIN`（`id` + 布尔 `quotaPinned`），`CHECKIN_SAVE` 携带 `quota` / `carryOver` / `quotaPinned`；配额计划不接受完成 / 补卡 / 提前打卡动作。具体可用日期、重复操作、缺失历史内容的错误规则直接读 `validateCheckInAction()`，不要在新入口复制一份不同校验。注意 `CHECKIN_RESUME` 是“恢复暂停”，`CHECKIN_RESTORE` 是“从历史打卡恢复”，两者语义与暂停区间处理不同。

仍存在 `CHECKIN_GENERATE` 是为数字溢出等导致 `pending` 的本期内容修正服务，不等于默认逐期确认仍启用；`CHECKIN_SKIP` 则被明确拒绝。UI 调用示意如下，`state` 必须已加载、`item` 必须是准备好的草稿；实际页面继续经过 `Index.dispatch()`：

```ts
const action = new AppAction('CHECKIN_SAVE');
action.checkIn = item;
action.progress = 50;
const message = validateCheckInAction(state, action);
if (!message) state = reduce(state, action);
```

### 5.2 文件与卡片接口的失败语义

| 接口 | 失败与返回约定 |
| --- | --- |
| `PlanerStorage.load(context): Promise<AppData>` | 失败 reject；成功加载前禁止 save。具体保护流程已在 README / PORTING，不能改成捕获错误后保存空状态。 |
| `PlanerStorage.save(context, data): Promise<void>` | 失败 reject；主页面保留内存修改并显示重试，不等于自动回滚 UI。 |
| `PlanerStorage.readRaw(context): Promise<string>` | 缺失或读取失败返回空串；空串不能证明原来没有用户数据。 |
| `CardSnapshot.load(context): AppData` | 只读、按今天在内存规整；失败回退 `freshData()`。这与主应用加载失败的保护契约不同。 |
| `CardWriter.toggleToday(context, id)` / `completeFuture(context, id): Promise<boolean>` | 未命中目标为 false；写失败 reject。调用者应刷新过期卡片。 |
| `FormSync.sync(context, data, dark): Promise<void>` | 固定克隆快照后排队推送；内部吸收并记录卡片错误，因此 resolve 不保证每张卡片都刷新成功。 |
| `buildCardData(data, size, dark): Record<string, Object>`（`ets/services/CardData.ets` 的命名导出函数） | 扁平视图载荷；改键必须同步 `WidgetCard` 的 `@LocalStorageProp` 及默认值，考虑旧宿主缓存。 |

`FormBoard` 以 **application context** 访问 Preferences 的 `planer_forms/records`；用 Ability context 可能把不同进程的登记写到不同位置。教程 Preferences 是另一份存储，接口与版本规则见 `TutorialStorage.ets`、`TutorialConfig.ets`。改教程版本会影响老用户是否重新看到教程，不能作为普通文案修改的随手操作。

## 6. 数据模型与 UI 维护容易误判的点

这里只列现有字段表之外的维护含义；日期行为与用户规则仍按 README 和对应 QA 阅读。

| 代码位置 / 字段 | 修改前必须知道 |
| --- | --- |
| `AppData.version` | 数据格式仍为 1，与应用版本号无关；不能随应用发布同步递增它。 |
| `AppData.clone()`、各模型 `copy()`、`normalizeData()` | 新持久化字段至少检查这三处及卡片投影；直接把 `JSON.parse()` 对象赋给状态会丢失 `.clone()` 等类方法。 |
| `currentDate` / `lastRolloverDate` / `realDateOf()` | 浏览日与业务真实日是两条轴。测试夹具需要同时正确设置两者，不能只改浏览日来模拟真实跨日。 |
| `CheckInRecord(itemId, key)` / `Task.checkInId, checkInKey` | 联结依赖 ID 与周期日，不能用名称匹配。`taskId` 不是独立历史快照的唯一存在条件。 |
| `CheckInItem.name`、`rangeUpdatedFor`、`nameAnchorDate` | 名称会随实际当期生成推进，不永远代表首次输入；两个锚点区分已生成基准与待生成首期。修改开始日 / 数字应研究 `saveItem()` 和 `advanceCurrentName()`。 |
| `schedules[].effectiveFrom`、`pauses` | 节律有版本；暂停区间是 `[from,to)`，空 `to` 表示持续暂停。整表覆盖会破坏历史判断。结束打卡也复用该区间：`[结束日, 恢复日)` 不占周期，改动会直接造成恢复后跳号。 |
| `CheckInItem.endedDate` | 空串表示进行中；非空表示已收入历史打卡。结束必须同时 `paused=true` 且补开放暂停区间。编辑表单不能清除该字段（`saveItem()` 从旧对象回填）。已结束计划仍保留在 `data.checkIns` 中，靠 `endedDate` 区分，不要新增第二份计划数组。 |
| `CheckInRecord.progress`、`saveProgress()` | 参数 `undefined` 保持、`null` 只清百分比；清百分比本身不自动撤销完成。不要把“关闭进度显示”误当成撤销打卡。 |
| `goal/notes/deleted/confirmNext/incrementMode` 等旧字段 | 存在兼容字段不代表当前有对应 UI。读取 / 保存时存在归一处理，具体查 `copy()`、`normalizeCheckIns()`、`saveItem()`。 |
| `skipCheckInTask()` | 名字遗留，当前是解除关联日程显示、设置 `taskDetached`；不是跳过周期。不要因名称改回旧业务含义。 |
| `normalizeCheckIns()` | 不只补默认值，还迁移名称、去重、处理旧删除状态并修正关联任务；无效内容可能过滤。变更迁移逻辑必须用原始旧格式夹具验证，不能只测新模型实例。 |
| `syncCheckInCompletion()` | 会遍历包含历史在内的关联 Task，反向更新周期状态与进度；新字段要检查计划→周期→日程和日程→周期两条方向。 |

UI 特有连接点：

- `EditorMaterialRefresh.register(context, id, viewportId)` 默认视口是 `task-editor-scroll`。新页面要显式传自己的滚动节点 ID；只复用卡片外观而漏传视口会影响可见材质刷新。
- `CheckInView.showModal/animateModal/cancelNavigation` 以及 `modalBody` 是二级转场入口。维护它们的当前方案与原因直接读最新转场 QA，不重新照搬旧优化。
- `MaterialSection` 的测高、背板、阴影和回调代次是一个整体；`MaterialButtonScope` 的标题宿主承担真实材质作用域。删除看似冗余的层前读表单布局 QA 与材质指南。
- 键盘局部避让依赖窗口像素尺寸与节点 vp 几何转换。改高度、Scroller 或底部按钮布局时，检查编辑器和补卡页各自的焦点定位 / 监听清理，不仅测无键盘静态布局。
