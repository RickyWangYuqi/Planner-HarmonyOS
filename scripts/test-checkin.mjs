// 打卡领域真实引擎回归：日期、递增、历史与日程联动，不写入真实应用数据。
// 运行：node scripts/test-checkin.mjs；TypeScript 可由 TYPESCRIPT_PATH 指定。
import { createRequire } from 'node:module';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import vm from 'node:vm';
const project = path.dirname(path.dirname(fileURLToPath(import.meta.url)));
const require = createRequire(import.meta.url);
let ts;
const locations = [process.env.TYPESCRIPT_PATH, 'typescript', path.join(project, '../Planer/node_modules/typescript'),
  'D:/Software/DevEco Studio/tools/node_modules/typescript',
  'D:/Software/DevEco Studio/sdk/default/openharmony/ets/build-tools/ets-loader/node_modules/typescript'];
for (const location of locations.filter(Boolean)) {
  try { ts = require(location); break; } catch { /* 尝试下一个已安装工具链 */ }
}
if (!ts) throw new Error('请安装 TypeScript 或设置 TYPESCRIPT_PATH 指向已有 TypeScript 模块。');
const cache = new Map();
function load(name) {
  if (cache.has(name)) return cache.get(name);
  const source = readFileSync(path.join(project, 'entry/src/main/ets/model', `${name}.ets`), 'utf8');
  const output = ts.transpileModule(source, { compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 }, reportDiagnostics: true });
  const errors = (output.diagnostics || []).filter(diagnostic => diagnostic.category === ts.DiagnosticCategory.Error);
  if (errors.length) throw new Error(ts.formatDiagnosticsWithColorAndContext(errors, { getCurrentDirectory: () => project, getCanonicalFileName: file => file, getNewLine: () => '\n' }));
  const module = { exports: {} };
  vm.runInThisContext(`(function(require,module,exports){${output.outputText}\n})`, { filename: `${name}.ets` })(
    request => load(path.basename(request)), module, module.exports);
  cache.set(name, module.exports);
  return module.exports;
}
const { AppData, AppAction, Task, HistoryEntry } = load('PlanerModel');
const { CheckInItem, CheckInRecord } = load('CheckInModel');
const { reduce, normalizeData, taskDelayText } = load('PlanerEngine');
const { validateCheckIn, validateCheckInAction, parseCheckInName, formatCheckInName, nextCheckInName, isCheckInDate, checkInStats, checkInTimeline, previewCheckInRecord, checkInFutureTimeline, checkInEditableRecord, previewCheckInRestore, quotaStatus, checkInQuotaTimeline, checkInQuotaStats, removedCheckInProgress, removedQuotaSwitchTasks } = load('CheckInEngine');
let passed = 0;
function assert(condition, message) { if (!condition) throw new Error(message); passed++; console.log('  ✓ ' + message); }
function fresh(date = '2026-08-24') { const data = new AppData(); data.currentDate = date; data.lastRolloverDate = date; return data; }
function item(patch = {}) { return Object.assign(new CheckInItem(), { id: 'word', name: '背单词289-298', startDate: '2026-08-24', step: 10 }, patch); }
function action(type, patch = {}) { return Object.assign(new AppAction(type), patch); }
function run(data, type, patch = {}) { return reduce(data, action(type, patch)); }
function save(data, config = item(), progress) { return run(data, 'CHECKIN_SAVE', { checkIn: config, progress }); }
function record(data, key, id = 'word') { return data.checkInRecords.find(value => value.itemId === id && value.key === key); }
function task(data, key, id = 'word') { return data.todayTasks.find(value => value.checkInId === id && value.checkInKey === key); }
function next(data, key) { return run(data, 'ROLLOVER_TO', { key }); }
function error(data, type, patch = {}) { return validateCheckInAction(data, action(type, patch)); }

console.log('1) 名称数字识别及下一期内容');
const words = parseCheckInName('背单词289-298');
assert(words.valid && words.mode === 'range' && words.start === 289 && words.end === 298 && words.step === 10, '单词范围识别289至298，共10个数');
assert(nextCheckInName(item()) === '背单词299-308', '下一期固定10个数为299-308，不多算一个');
assert(nextCheckInName(item({ step: 5 })) === '背单词299-303', '范围允许手改每期数量');
const lesson = parseCheckInName('看网课第10节');
assert(lesson.valid && lesson.mode === 'single' && lesson.start === 10 && lesson.step === 1 && lesson.suffix === '节', '唯一单值识别并默认增加1');
assert(nextCheckInName(item({ name: '看网课第10节', step: 1 })) === '看网课第11节', '单值下一期直接更新名称');
assert(nextCheckInName(item({ name: '看网课第10节', step: 3 })) === '看网课第13节', '单值允许手改增量');
assert(nextCheckInName(item({ name: '课第009节', step: 1 })) === '课第010节', '单值递增保留前导零');
assert(nextCheckInName(item({ name: '词009-018', step: 10 })) === '词019-028', '范围两端分别保留前导零');
assert(formatCheckInName(parseCheckInName('阅读 1 至 10 页'), 11, 20) === '阅读 11 至 20 页', '保留名称前后缀及原分隔符');
assert(!parseCheckInName('2026年背词289-298').valid && !parseCheckInName('课程第2章第10节').valid, '多个数字存在歧义时不擅自选择');
assert(parseCheckInName('2026年背词289-298').error === '名称中有多组数字，若要开启自动递增/接续功能，请只保留一处数字或范围' &&
  parseCheckInName('课程第2章第10节').error === '名称中有多组数字，若要开启自动递增/接续功能，请只保留一处数字或范围', '多组数字的两种歧义路径都说明开启递增或接续的条件');
assert(!parseCheckInName('打卡').valid && !parseCheckInName('练习-10').valid && !parseCheckInName('跑步1.5公里').valid, '无数字、负数和小数不自动推断');
assert(!parseCheckInName('阅读10-1').valid && !parseCheckInName('页9007199254740992').valid, '拒绝倒序范围和非安全整数');
assert(nextCheckInName(item({ name: '第9007199254740991节', step: 1 })) === '', '下一期溢出不生成错误名称');
assert(new CheckInItem().autoIncrement === false && validateCheckIn(item({ name: '今天认真读书' })) === '', '自动递增默认关闭，普通文字名称可保存');
assert(validateCheckIn(item({ name: '今天认真读书', autoIncrement: true })) && validateCheckIn(item({ autoIncrement: true, step: 0 })), '开启自动递增后校验唯一数字和正整数数量');

console.log('2) 周期自动生成及历史快照');
let fixed = save(fresh()); fixed = next(fixed, '2026-08-25');
assert(record(fixed, '2026-08-25').name === '背单词289-298' && record(fixed, '2026-08-25').status === 'ready', '默认关闭递增，次日沿用完整名称');
let state = save(fresh(), item({ autoIncrement: true }));
assert(task(state, '2026-08-24').text === '背单词289-298' && state.futureTasks.length === 0, '首期只生成完整名称，不附独立目标或范围');
const original = state;
state = run(state, 'CHECKIN_SYNC');
assert(state.checkInRecords.length === 1 && state.todayTasks.length === 1, '重复前台同步保持周期唯一');
state = run(state, 'SELECT_DATE', { key: '2026-09-01' });
assert(state.lastRolloverDate === '2026-08-24' && state.checkInRecords.length === 1, '未来预览不会生成未来打卡');
state = run(state, 'SELECT_DATE', { key: '2026-08-24' }); state = next(state, '2026-08-25');
assert(record(state, '2026-08-25').name === '背单词299-308' && record(state, '2026-08-25').status === 'ready', '开启递增即确认规则，次日自动生成完整名称');
assert(state.checkIns[0].name === '背单词299-308' && task(state, '2026-08-25'), '真实次日自动推进名称数值并产生任务');
assert(taskDelayText(task(state, '2026-08-24'), state.currentDate, state.lastRolloverDate) === '延期 1 天', '未完成旧任务按原周期延期');
assert(!error(state, 'CHECKIN_COMPLETE', { id: 'word', key: '2026-08-25' }), '自动生成后的周期可直接完成，无逐期确认步骤');
state = run(state, 'CHECKIN_SYNC');
assert(task(state, '2026-08-25').text === '背单词299-308' && state.checkIns[0].rangeStart === 299 && state.todayTasks.filter(value => value.checkInKey === '2026-08-25').length === 1, '重复同步不再次递增或生成重复任务');
assert(record(state, '2026-08-24').name === '背单词289-298' && original.checkIns[0].name === '背单词289-298', '下一期生成不重写旧记录和旧状态');
assert(error(state, 'CHECKIN_GENERATE', { id: 'word', key: '2026-08-25' }), '重复确认有明确错误');
state = run(state, 'CHECKIN_COMPLETE', { id: 'word', key: '2026-08-25' }); state = next(state, '2026-08-26');
assert(state.history.some(entry => entry.tasks.some(value => value.checkInKey === '2026-08-25' && value.text === '背单词299-308')), '完成归档保留当期完整名称');
assert(record(state, '2026-08-26').name === '背单词309-318', '下一建议只基于最后确认名称');
state = run(state, 'CHECKIN_BACKFILL', { id: 'word', key: '2026-08-24', text: '补记背单词269-278' });
assert(record(state, '2026-08-24').backfilled && task(state, '2026-08-24').text === '补记背单词269-278', '补卡手改当期名称并同步原关联任务');
assert(state.checkIns[0].name === '背单词309-318' && record(state, '2026-08-26').name === '背单词309-318', '补卡不推进或回退当前名称数值');
assert(error(state, 'CHECKIN_BACKFILL', { id: 'word', key: '2026-08-24' }) && error(state, 'CHECKIN_BACKFILL', { id: 'word', key: '2026-08-27' }), '禁止重复和未来补卡');
let automatic = save(fresh(), item({ name: '看网课第10节', autoIncrement: true, confirmNext: false, step: 1 })); automatic = next(automatic, '2026-08-25');
assert(record(automatic, '2026-08-25').name === '看网课第11节' && record(automatic, '2026-08-25').status === 'ready', '单值名称随真实周期自动递增，无需逐期确认');
let overflow = save(fresh(), item({ name: '第9007199254740991节', autoIncrement: true, confirmNext: false, step: 1 })); overflow = next(overflow, '2026-08-25');
assert(record(overflow, '2026-08-25').status === 'pending' && !task(overflow, '2026-08-25') && error(overflow, 'CHECKIN_GENERATE', { id: 'word', key: '2026-08-25' }), '溢出停止自动生成且不可直接确认');
overflow = run(overflow, 'CHECKIN_GENERATE', { id: 'word', key: '2026-08-25', text: '第1节' });
assert(record(overflow, '2026-08-25').name === '第1节' && task(overflow, '2026-08-25'), '溢出后可手改合法名称恢复');

console.log('3) 编辑、共享日程入口与节律');
let edit = save(fresh(), item({ autoIncrement: true }));
edit = save(edit, item({ ...edit.checkIns[0], name: '复习单词289-298' })); edit = next(edit, '2026-08-25');
assert(record(edit, '2026-08-24').name === '复习单词289-298' && record(edit, '2026-08-25').name === '复习单词299-308', '仅改名称前后缀立即刷新未完成今日名称，下一期仍正常递增');
edit = save(edit, item({ ...edit.checkIns[0], name: '自己安排复习', autoIncrement: false }));
assert(record(edit, '2026-08-25').status === 'ready' && task(edit, '2026-08-25').text === '自己安排复习', '关闭递增并改名同步刷新已经生成但未完成的今日周期');
edit = next(edit, '2026-08-26');
assert(task(edit, '2026-08-26').text === '自己安排复习', '关闭递增后的后续周期使用手填名称');
let shared = save(fresh()); const id = shared.todayTasks[0].id;
shared = run(shared, 'TOGGLE_TODAY', { id });
assert(record(shared, '2026-08-24').status === 'completed' && record(shared, '2026-08-24').completedAt === shared.todayTasks[0].completedAt, '普通和卡片完成共享记录和时间');
shared = run(shared, 'TOGGLE_TODAY', { id });
assert(record(shared, '2026-08-24').status === 'ready', '普通取消完成同步撤销');
shared = run(shared, 'EDIT_TASK', { id, text: '错误改名', dueDate: '2027-01-01', progress: 100 });
assert(shared.todayTasks[0].text === '背单词289-298' && record(shared, '2026-08-24').status === 'completed', '普通编辑只接受进度，不改打卡快照');
shared = run(shared, 'MOVE_TASK', { id, to: 'future', dueDate: '2027-01-01' });
assert(shared.futureTasks.length === 0 && shared.todayTasks[0].checkInKey === '2026-08-24', '领域层拒绝移入未来破坏周期');
shared = next(shared, '2026-08-25'); shared = run(shared, 'RESTORE', { id, entryDate: '2026-08-24', target: 'future' });
assert(task(shared, '2026-08-24') && record(shared, '2026-08-24').status === 'ready' && shared.futureTasks.length === 0, '历史恢复仍是原周期撤销');
shared = run(shared, 'DELETE_TASK', { id }); shared = run(shared, 'CHECKIN_SYNC');
assert(record(shared, '2026-08-24').status === 'ready' && record(shared, '2026-08-24').taskDetached && !task(shared, '2026-08-24'), '删除关联日程仅解除显示，周期仍未完成且不自动重建');
let pause = save(fresh()); pause = run(pause, 'CHECKIN_PAUSE', { id: 'word' }); pause = next(pause, '2026-08-26');
assert(!record(pause, '2026-08-25') && !task(pause, '2026-08-24') && checkInStats(pause).total === 0, '暂停回收未完成日程，暂停日期不生成也不计分母');
pause = run(pause, 'CHECKIN_RESUME', { id: 'word' });
assert(record(pause, '2026-08-26').status === 'ready' && checkInStats(pause).total === 1, '恢复后当期继续生成');
assert(isCheckInDate(item({ frequency: 'weekly', weekdays: [1, 3] }), '2026-08-24') && !isCheckInDate(item({ frequency: 'weekly', weekdays: [1, 3] }), '2026-08-25'), '周节律仅指定星期有效');
assert(!isCheckInDate(item({ frequency: 'monthly', monthDays: [31], startDate: '2026-01-01' }), '2026-02-28'), '月31日不会迁移至短月月末');
let schedule = save(fresh('2026-10-26'), item({ startDate: '2026-10-20' })); schedule = save(schedule, item({ ...schedule.checkIns[0], startDate: '2026-10-01' }));
assert(!isCheckInDate(schedule.checkIns[0], '2026-10-10') && checkInStats(schedule).total === 7, '编辑开始日期不重写过去节律');

console.log('4) 永久删除及旧数据迁移');
let deletion = save(save(fresh()), item({ id: 'keep', name: '保留的计划' }));
deletion = run(deletion, 'ADD_TASK', { text: '背单词289-298' });
deletion = run(deletion, 'CHECKIN_COMPLETE', { id: 'word', key: '2026-08-24' }); deletion = next(deletion, '2026-08-25');
const misplaced = Task.copy(task(deletion, '2026-08-25')); misplaced.id += '-future'; deletion.futureTasks.push(misplaced);
const beforeDeletion = deletion; deletion = run(deletion, 'CHECKIN_DELETE', { id: 'word' });
assert(!deletion.checkIns.some(value => value.id === 'word') && !deletion.checkInRecords.some(value => value.itemId === 'word'), '永久删除条目及全部独立记录，不留tombstone');
assert(!deletion.todayTasks.some(value => value.checkInId === 'word') && !deletion.futureTasks.some(value => value.checkInId === 'word') && !deletion.history.some(entry => entry.tasks.some(value => value.checkInId === 'word')), '永久删除清理当日、未来及历史所有关联任务');
assert(deletion.checkIns.some(value => value.id === 'keep') && deletion.todayTasks.some(value => !value.checkInId && value.text === '背单词289-298'), '永久删除保留其他计划及同名普通任务');
assert(beforeDeletion.checkIns.length === 2 && beforeDeletion.checkInRecords.some(value => value.itemId === 'word'), '删除仍遵循不可变状态，不污染原对象');
assert(error(deletion, 'CHECKIN_UNDO', { id: 'word', key: '2026-08-24' }) && checkInTimeline(deletion, 'word').length === 0, '删除后无历史展示或撤销恢复入口');
const rawDeleted = JSON.parse(JSON.stringify(beforeDeletion)); rawDeleted.checkIns.find(value => value.id === 'word').deleted = true;
const cleanDeleted = normalizeData(rawDeleted);
assert(!cleanDeleted.checkIns.some(value => value.id === 'word') && !cleanDeleted.checkInRecords.some(value => value.itemId === 'word') && !cleanDeleted.todayTasks.some(value => value.checkInId === 'word') && !cleanDeleted.futureTasks.some(value => value.checkInId === 'word') && !cleanDeleted.history.some(entry => entry.tasks.some(value => value.checkInId === 'word')), '旧deleted迁移彻底清理计划、记录和三处分区');
assert(cleanDeleted.checkIns.some(value => value.id === 'keep') && cleanDeleted.todayTasks.some(value => !value.checkInId), '旧deleted清理不影响其他用户数据');
const legacy = JSON.parse(JSON.stringify(save(fresh(), item({ name: '读书' }))));
legacy.checkIns[0].nameVersion = 0; legacy.checkIns[0].useRange = true; legacy.checkIns[0].rangeStart = 11; legacy.checkIns[0].rangeEnd = 20; legacy.checkIns[0].count = 10; legacy.checkIns[0].autoIncrement = true; legacy.checkIns[0].incrementMode = 'shift';
legacy.checkInRecords[0].nameVersion = 0; legacy.checkInRecords[0].useRange = true; legacy.checkInRecords[0].rangeStart = 1; legacy.checkInRecords[0].rangeEnd = 10; legacy.checkInRecords[0].goal = '旧目标';
const migrated = normalizeData(legacy);
assert(migrated.checkIns[0].name === '读书 11-20' && migrated.checkIns[0].step === 10 && migrated.checkIns[0].incrementMode === 'segment', '旧独立范围嵌入名称，旧整体平移统一迁移为下一段数量');
assert(migrated.checkInRecords[0].name === '读书 1-10' && migrated.checkInRecords[0].rangeStart === 1 && migrated.todayTasks[0].text === '读书 1-10', '历史与关联任务使用自己的原范围快照，不受当前计划影响');
assert(JSON.stringify(normalizeData(JSON.parse(JSON.stringify(migrated)))) === JSON.stringify(migrated), '二次加载迁移幂等，不重复附数字');
const embedded = JSON.parse(JSON.stringify(save(fresh()))); delete embedded.checkIns[0].nameVersion; delete embedded.checkInRecords[0].nameVersion;
const same = normalizeData(embedded);
assert(same.checkIns[0].name === '背单词289-298' && same.checkInRecords[0].name === '背单词289-298', '已有唯一数字范围的旧名称不重复追加范围');
const clone = migrated.clone(); clone.checkIns[0].nameVersion = 9; clone.checkInRecords[0].name = '改动';
assert(migrated.checkIns[0].nameVersion === 1 && migrated.checkInRecords[0].name === '读书 1-10', 'clone隔离名称与迁移版本字段');

console.log('5) 时间线、统计和持久化');
let missed = save(fresh(), item({ startDate: '2026-08-20' })); const beforeTimeline = JSON.stringify(missed);
assert(checkInTimeline(missed, 'word', 3).length === 3 && JSON.stringify(missed) === beforeTimeline, '时间线补齐过去未生成周期但不落盘或生成任务');
missed = run(missed, 'CHECKIN_BACKFILL', { id: 'word', key: '2026-08-22', text: '旅行时复习单词' });
assert(record(missed, '2026-08-22').name === '旅行时复习单词' && record(missed, '2026-08-22').backfilled && missed.todayTasks.length === 1, '过去未生成周期可补实际完整名称且不增加当日任务');
assert(checkInStats(missed).completed === 1 && checkInStats(missed).total === 5 && checkInStats(missed).rate === 20, '补卡计入历史完成率，未完成有效日期计分母');
let streak = save(fresh(), item({ frequency: 'weekly', weekdays: [1, 3] })); streak = run(streak, 'CHECKIN_COMPLETE', { id: 'word', key: '2026-08-24' }); streak = next(streak, '2026-08-26');
assert(checkInStats(streak).currentStreak === 1, '今天尚未完成与休息日不打断此前连续');
streak = run(streak, 'CHECKIN_COMPLETE', { id: 'word', key: '2026-08-26' });
assert(checkInStats(streak).currentStreak === 2 && checkInStats(streak).longestStreak === 2, '连续统计按有效周期累计');
streak = next(streak, '2026-09-02');
assert(checkInStats(streak).currentStreak === 0 && checkInStats(streak).longestStreak === 2, '过去漏卡中断当前连续但保留最长');
const loaded = normalizeData(JSON.parse(JSON.stringify(state)));
assert(loaded.checkIns[0] instanceof CheckInItem && loaded.checkIns[0].name === '背单词309-318' && loaded.checkIns[0].rangeUpdatedFor === '2026-08-26' && record(loaded, '2026-08-26').status === 'ready', '跨启动保留已自动生成的名称及周期状态');
const oldData = normalizeData({ currentDate: '2026-08-24', todayTasks: [{ id: 'normal', text: '普通日程' }], history: [], settings: {} });
assert(oldData.checkIns.length === 0 && oldData.todayTasks[0].text === '普通日程', '不含打卡字段的旧数据保持兼容');
assert(!parseCheckInName('跑步.5公里').valid && !parseCheckInName('做题+5').valid && !parseCheckInName('做题－5').valid && !parseCheckInName('做题＋5').valid && !parseCheckInName('做题- 5').valid, '省略整数位的小数、正负号及其全角形式不被识别为无符号整数');
let oldPending = save(fresh(), item({ autoIncrement: true })); oldPending = next(oldPending, '2026-08-25'); oldPending = next(oldPending, '2026-08-26');
// 模拟上版未确认的两条周期，确认历史遗留仍可手动处理且不回退当前配置。
record(oldPending, '2026-08-25').status = 'pending'; record(oldPending, '2026-08-26').status = 'pending';
oldPending.todayTasks = oldPending.todayTasks.filter(value => value.checkInKey === '2026-08-24');
oldPending = save(oldPending, item({ ...oldPending.checkIns[0], name: '新计划999-1008', startDate: '2026-09-01' }));
oldPending = run(oldPending, 'CHECKIN_GENERATE', { id: 'word', key: '2026-08-25', text: '旧计划299-308' });
assert(task(oldPending, '2026-08-25').text === '旧计划299-308' && oldPending.checkIns[0].name === '新计划999-1008' && oldPending.checkIns[0].rangeUpdatedFor === '' && !record(oldPending, '2026-08-26'), '改为未来开始后确认旧pending只生成原周期任务，不回退当前名称或标记');
oldPending = next(oldPending, '2026-09-01');
assert(record(oldPending, '2026-09-01').name === '新计划999-1008' && record(oldPending, '2026-09-01').status === 'ready' && oldPending.checkIns[0].rangeUpdatedFor === '2026-09-01', '新开始日期真正到来后首期生成当前名称并正常推进标记');
console.log('6) 旧逐期确认设置兼容与幂等同步');
let oldConfirm = save(fresh(), item({ autoIncrement: true })); oldConfirm = run(oldConfirm, 'CHECKIN_COMPLETE', { id: 'word', key: '2026-08-24' }); oldConfirm = next(oldConfirm, '2026-08-25');
const oldConfirmRaw = JSON.parse(JSON.stringify(oldConfirm)); oldConfirmRaw.checkIns[0].confirmNext = true;
oldConfirmRaw.checkIns[0].name = '背单词289-298'; oldConfirmRaw.checkIns[0].rangeStart = 289; oldConfirmRaw.checkIns[0].rangeEnd = 298; oldConfirmRaw.checkIns[0].rangeUpdatedFor = '2026-08-24';
const pendingToday = oldConfirmRaw.checkInRecords.find(value => value.key === '2026-08-25'); pendingToday.status = 'pending'; pendingToday.generatedAt = ''; pendingToday.taskId = '';
oldConfirmRaw.todayTasks = oldConfirmRaw.todayTasks.filter(value => value.checkInKey !== '2026-08-25');
const pendingPast = { ...pendingToday, key: '2026-08-23', name: '背单词279-288' }; oldConfirmRaw.checkInRecords.push(pendingPast);
oldConfirm = normalizeData(oldConfirmRaw);
assert(new CheckInItem().confirmNext === false && oldConfirm.checkIns[0].confirmNext === false, '新旧计划均迁移为开启规则后自动执行，不保留逐期确认开关');
const completedBefore = JSON.stringify(record(oldConfirm, '2026-08-24')); oldConfirm = run(oldConfirm, 'CHECKIN_SYNC');
assert(record(oldConfirm, '2026-08-25').status === 'ready' && task(oldConfirm, '2026-08-25').text === '背单词299-308' && oldConfirm.checkIns[0].name === '背单词299-308', '旧版今日合法pending在启动同步后自动生成');
assert(record(oldConfirm, '2026-08-23').status === 'pending' && JSON.stringify(record(oldConfirm, '2026-08-24')) === completedBefore, '兼容同步不批量生成过去周期，也不修改历史完成快照');
const synchronized = JSON.stringify(oldConfirm); oldConfirm = run(oldConfirm, 'CHECKIN_SYNC');
assert(JSON.stringify(oldConfirm) === synchronized, '兼容自动生成再次同步完全幂等，不多递增或重复任务');
console.log('7) 未来只读预览和按有效周期投影');
let projected = save(fresh(), item({ autoIncrement: true })); const projectionBefore = JSON.stringify(projected);
assert(previewCheckInRecord(projected, 'word', '2026-08-27').name === '背单词319-328', '未来第3个有效周期按日期投影编号，而非始终只显示下一期');
const futureRows = checkInFutureTimeline(projected, 'word', 3);
assert(futureRows.map(value => value.key).join(',') === '2026-08-25,2026-08-26,2026-08-27' && futureRows[1].name === '背单词309-318', '未来时间线升序逐期投影，limit控制可扩展数量');
assert(checkInFutureTimeline(projected, 'word', 5).slice(0, 3).map(value => value.name).join('|') === futureRows.map(value => value.name).join('|') && checkInFutureTimeline(projected, 'word', 0).length === 0, '扩大时间线保留已有前缀且零数量返回空');
futureRows[0].name = '只改展示副本'; const existingPreview = previewCheckInRecord(projected, 'word', '2026-08-24'); existingPreview.name = '不准写入';
assert(JSON.stringify(projected) === projectionBefore, '预测、未来列表和已有快照均返回副本，不修改记录、当前名称或任务');
assert(!previewCheckInRecord(projected, 'missing', '2026-08-27') && !previewCheckInRecord(projected, 'word', '2026-02-30'), '缺失计划与非法日期没有预测');
let singles = save(fresh(), item({ name: '第009节', step: 2, autoIncrement: true }));
assert(previewCheckInRecord(singles, 'word', '2026-08-27').name === '第015节', '单值未来投影按步长与周期数计算并保留前导零');
let rangeStep = save(fresh(), item({ name: '读1-10页', step: 3, autoIncrement: true }));
assert(previewCheckInRecord(rangeStep, 'word', '2026-08-27').name === '读17-19页', '范围未来投影从上一段终点接续，后续每段用配置数量');
let weekly = save(fresh(), item({ frequency: 'weekly', weekdays: [1, 3], autoIncrement: true }));
assert(!previewCheckInRecord(weekly, 'word', '2026-08-25') && previewCheckInRecord(weekly, 'word', '2026-09-02').name === '背单词319-328', '每周预测只计算选中星期，休息日无记录');
assert(checkInFutureTimeline(weekly, 'word', 3).map(value => value.key).join(',') === '2026-08-26,2026-08-31,2026-09-02', '每周未来列表跳过非计划日期');
let monthly = save(fresh('2026-01-31'), item({ startDate: '2026-01-31', frequency: 'monthly', monthDays: [31], autoIncrement: true }));
assert(previewCheckInRecord(monthly, 'word', '2026-05-31').name === '背单词309-318' && checkInFutureTimeline(monthly, 'word', 2).map(value => value.key).join(',') === '2026-03-31,2026-05-31', '月末短月不占周期，也不虚构二月或四月31日');
let leap = save(fresh('2028-02-28'), item({ startDate: '2028-02-28', name: '第1节', step: 1, autoIncrement: true, frequency: 'monthly', monthDays: [29] }));
assert(previewCheckInRecord(leap, 'word', '2028-02-29').name === '第1节' && previewCheckInRecord(leap, 'word', '2028-03-29').name === '第2节', '尚未到首期时闰日为首个编号，下月才递增');
assert(previewCheckInRecord(fixed, 'word', '2026-09-30').name === '背单词289-298', '关闭自动递增的所有未来周期沿用完整名称');
let futureStart = save(fresh(), item({ startDate: '2026-09-01', autoIncrement: true }));
assert(!previewCheckInRecord(futureStart, 'word', '2026-08-31') && previewCheckInRecord(futureStart, 'word', '2026-09-01').name === '背单词289-298' && previewCheckInRecord(futureStart, 'word', '2026-09-03').name === '背单词309-318', '未来开始日用初始名称，其后按实际周期接续');
let pauses = save(fresh(), item({ autoIncrement: true })); pauses = next(pauses, '2026-08-25'); pauses = run(pauses, 'CHECKIN_PAUSE', { id: 'word' });
assert(!checkInTimeline(pauses, 'word').some(r => r.key === '2026-08-25') && !previewCheckInRecord(pauses, 'word', '2026-08-25'), '暂停当日隐藏未完成快照');
const resumedToday = run(pauses, 'CHECKIN_RESUME', { id: 'word' });
assert(checkInTimeline(resumedToday, 'word')[0].key === '2026-08-25', '同日恢复重现本期');
assert(!previewCheckInRecord(pauses, 'word', '2026-08-26') && checkInFutureTimeline(pauses, 'word').length === 0, '暂停中不生成任意未来建议或死循环扫描');
pauses = next(pauses, '2026-08-28'); pauses = run(pauses, 'CHECKIN_RESUME', { id: 'word' });
assert(record(pauses, '2026-08-28').name === '背单词299-308' && previewCheckInRecord(pauses, 'word', '2026-08-29').name === '背单词309-318', '暂停区间不消耗编号，恢复日继续下一有效周期');
const pastPreview = previewCheckInRecord(missed, 'word', '2026-08-21');
assert(pastPreview.name === '' && pastPreview.status === 'ready' && !pastPreview.generatedAt && checkInTimeline(missed, 'word').filter(value => !value.generatedAt && value.status !== 'completed').every(value => value.name === ''), '过去没有快照的周期只显示空内容，不伪造历史名称');
assert(error(missed, 'CHECKIN_BACKFILL', { id: 'word', key: '2026-08-21' }), '过去无快照补卡必须填写真实当期内容');
let futureOverflow = save(fresh(), item({ name: '第9007199254740990节', step: 1, autoIncrement: true }));
assert(previewCheckInRecord(futureOverflow, 'word', '2026-08-25').name === '第9007199254740991节' && previewCheckInRecord(futureOverflow, 'word', '2026-08-26').name === '' && previewCheckInRecord(futureOverflow, 'word', '2026-08-26').status === 'pending', '未来安全整数边界精确，溢出返回空待处理预测');
assert(error(futureOverflow, 'CHECKIN_ADVANCE', { id: 'word', key: '2026-08-26' }) && !record(run(futureOverflow, 'CHECKIN_ADVANCE', { id: 'word', key: '2026-08-26' }), '2026-08-26'), '溢出提前完成被拒绝且不保存损坏快照');

console.log('8) 提前完成隔离、到期同步及重启');
let early = run(projected, 'CHECKIN_ADVANCE', { id: 'word', key: '2026-08-27' }); const earlySnapshot = record(early, '2026-08-27');
assert(earlySnapshot.name === '背单词319-328' && earlySnapshot.status === 'completed' && earlySnapshot.advanced && earlySnapshot.completedAt && !earlySnapshot.backfilled, '提前完成保存所选日期的准确名称和真实完成时间');
assert(early.todayTasks.length === 1 && early.futureTasks.length === 0 && early.history.length === 0 && early.checkIns[0].name === '背单词289-298' && early.checkIns[0].rangeUpdatedFor === '2026-08-24', '提前完成不创建任何日程，不推进当前名称或日期标记');
assert(JSON.stringify(checkInStats(early)) === JSON.stringify(checkInStats(projected)) && checkInStats(early, '', '2026-12-31').rate <= 100, '提前完成不进入今天的累计、分母和完成率，未来through仍限制到真实今天');
assert(checkInTimeline(early, 'word').every(value => value.key <= '2026-08-24') && checkInFutureTimeline(early, 'word', 3)[2].advanced, '过去时间线不泄漏未来快照，未来列表显示已提前完成');
assert(error(early, 'CHECKIN_ADVANCE', { id: 'word', key: '2026-08-27' }) && !error(early, 'CHECKIN_UNDO', { id: 'word', key: '2026-08-27' }) && error(early, 'CHECKIN_COMPLETE', { id: 'word', key: '2026-08-27' }), '未来已完成允许撤销但不可重复确认，普通完成入口也不能绕过');
const repeatEarly = run(early, 'CHECKIN_ADVANCE', { id: 'word', key: '2026-08-27' });
assert(JSON.stringify(repeatEarly) === JSON.stringify(early), '重复提前完成reducer完全幂等，不更新时间或重复记录');
assert(error(projected, 'CHECKIN_ADVANCE', { id: 'word', key: '2026-08-24' }) && error(weekly, 'CHECKIN_ADVANCE', { id: 'word', key: '2026-08-25' }) && error(projected, 'CHECKIN_ADVANCE', { id: 'word', key: '2026-08-25', text: '伪造未来内容' }), '今天、非有效周期和绕过规则手改未来名称均拒绝提前完成');
let browsing = run(early, 'SELECT_DATE', { key: '2026-09-20' }); browsing = run(browsing, 'CHECKIN_SYNC');
assert(browsing.currentDate === '2026-09-20' && browsing.lastRolloverDate === '2026-08-24' && browsing.todayTasks.length === 1 && browsing.futureTasks.length === 0 && browsing.checkIns[0].name === '背单词289-298', '选择远期日历并前台同步不把未来打卡带入today或future');
browsing = run(browsing, 'SELECT_DATE', { key: '2026-08-24' });
assert(JSON.stringify(browsing) === JSON.stringify(early), '从未来浏览返回今天不改变提前快照或真实周期');
let restartedEarly = normalizeData(JSON.parse(JSON.stringify(early))); restartedEarly = run(restartedEarly, 'CHECKIN_SYNC');
assert(record(restartedEarly, '2026-08-27').advanced && record(restartedEarly, '2026-08-27').name === earlySnapshot.name && restartedEarly.checkIns[0].nameAnchorDate === '2026-08-24' && restartedEarly.todayTasks.length === 1, '重启保留提前标记、名称与投影锚点，未来任务仍隔离');
let arriving = next(restartedEarly, '2026-08-25');
assert(record(arriving, '2026-08-25').name === '背单词299-308' && arriving.checkIns[0].name === '背单词299-308', '提前完成远期后次日仍生成自己的编号，不跳过前面周期');
arriving = next(arriving, '2026-08-27');
assert(task(arriving, '2026-08-27').completed && task(arriving, '2026-08-27').completedDate === '2026-08-27' && task(arriving, '2026-08-27').completedAt === earlySnapshot.completedAt && arriving.checkIns[0].name === '背单词319-328', '真实到期日才投放已完成日程，保留提前时间且当前进度对齐');
const arrivalBefore = JSON.stringify(arriving); arriving = run(arriving, 'CHECKIN_SYNC');
assert(JSON.stringify(arriving) === arrivalBefore && arriving.todayTasks.filter(value => value.checkInKey === '2026-08-27').length === 1, '到期重复同步不双重递增或重复任务');
arriving = next(arriving, '2026-08-28');
assert(record(arriving, '2026-08-28').name === '背单词329-338' && arriving.history.some(entry => entry.date === '2026-08-27' && entry.tasks.some(value => value.checkInKey === '2026-08-27')), '提前完成到期后的下一日继续接续，并按原周期归档');
let gap = next(restartedEarly, '2026-08-30');
assert(record(gap, '2026-08-30').name === '背单词349-358' && !record(gap, '2026-08-25') && gap.history.some(entry => entry.date === '2026-08-27' && entry.tasks.some(value => value.checkInKey === '2026-08-27')), '多日未打开仍按日期对齐，当中提前完成归历史，不伪造漏开的记录');
assert(!gap.todayTasks.some(value => value.checkInKey === '2026-08-27') && gap.futureTasks.length === 0 && checkInStats(gap).completed === 1, '跨过到期日不再挂完成任务到今天，统计从真实到期后纳入一次');
let several = run(early, 'CHECKIN_ADVANCE', { id: 'word', key: '2026-08-25' }); several = run(several, 'CHECKIN_ADVANCE', { id: 'word', key: '2026-08-29' }); several = next(several, '2026-08-30');
assert(record(several, '2026-08-30').name === '背单词349-358' && several.history.filter(entry => entry.tasks.some(value => value.checkInId === 'word')).length === 3, '无序提前完成多个日期，跨日后各归原周期且不影响编号次数');
let arrivedUndo = next(early, '2026-08-27'); arrivedUndo = run(arrivedUndo, 'CHECKIN_UNDO', { id: 'word', key: '2026-08-27' });
assert(record(arrivedUndo, '2026-08-27').status === 'ready' && !record(arrivedUndo, '2026-08-27').advanced && task(arrivedUndo, '2026-08-27') && !task(arrivedUndo, '2026-08-27').completed, '到期当天允许普通撤销并清除提前标识，保留原周期名称');

console.log('9) 未来编辑快照、迁移与日程防泄漏');
let changed = save(early, item({ ...early.checkIns[0], name: '新单词100-109' }));
assert(record(changed, '2026-08-24').name === '新单词100-109' && previewCheckInRecord(changed, 'word', '2026-08-25').name === '新单词110-119' && previewCheckInRecord(changed, 'word', '2026-08-26').name === '新单词120-129' && previewCheckInRecord(changed, 'word', '2026-08-27').name === '背单词319-328', '手动重设立即刷新今日未完成项，已提前完成的未来快照保持');
changed = next(changed, '2026-08-27');
assert(task(changed, '2026-08-27').text === '背单词319-328' && changed.checkIns[0].name === '新单词130-139' && previewCheckInRecord(changed, 'word', '2026-08-28').name === '新单词140-149', '旧未来快照到期仍显示旧名，当前规则继续推进且不回退到旧数字');
let renamed = save(early, item({ ...early.checkIns[0], name: '复习单词289-298', step: 5 }));
assert(previewCheckInRecord(renamed, 'word', '2026-08-26').name === '复习单词304-308' && record(renamed, '2026-08-27').name === '背单词319-328', '只改前缀或数量影响未确认预测，不重写任何已确认快照');
renamed = save(renamed, item({ ...renamed.checkIns[0], autoIncrement: false }));
assert(previewCheckInRecord(renamed, 'word', '2026-08-26').name === '复习单词289-298' && previewCheckInRecord(renamed, 'word', '2026-08-27').name === '背单词319-328', '关闭递增后预测固定名称，已有提前快照优先');
let scheduleEdit = save(early, item({ ...early.checkIns[0], frequency: 'weekly', weekdays: [1] }));
assert(!previewCheckInRecord(scheduleEdit, 'word', '2026-08-26') && previewCheckInRecord(scheduleEdit, 'word', '2026-08-27').advanced && checkInFutureTimeline(scheduleEdit, 'word', 2)[0].key === '2026-08-27', '编辑频率后保留已提前确认的非新节律日期，其余只读预测重算');
let pausedEarly = run(early, 'CHECKIN_PAUSE', { id: 'word' });
assert(checkInFutureTimeline(pausedEarly, 'word').length === 1 && previewCheckInRecord(pausedEarly, 'word', '2026-08-27').advanced, '暂停隐藏新预测但保留已确认未来内容供查看');
pausedEarly = next(pausedEarly, '2026-08-27');
assert(task(pausedEarly, '2026-08-27').completed && pausedEarly.checkIns[0].name === '背单词289-298', '暂停期间已确认未来快照仍到期归位，不推进暂停计划当前名称');
let deletedEarly = run(early, 'CHECKIN_DELETE', { id: 'word' });
assert(deletedEarly.checkInRecords.length === 0 && deletedEarly.checkIns.length === 0 && deletedEarly.todayTasks.length === 0, '永久删除同时清理提前完成的独立未来记录');
const oldSkipped = JSON.parse(JSON.stringify(projected)); oldSkipped.checkInRecords[0].status = 'skipped'; oldSkipped.todayTasks = [];
let unskipped = normalizeData(oldSkipped); unskipped = run(unskipped, 'CHECKIN_SYNC');
assert(record(unskipped, '2026-08-24').status === 'ready' && record(unskipped, '2026-08-24').taskDetached && unskipped.todayTasks.length === 0, '旧跳过迁移为未完成，保留已移除日程状态，不重建任务');
assert(error(unskipped, 'CHECKIN_SKIP', { id: 'word', key: '2026-08-24' }) && JSON.stringify(run(unskipped, 'CHECKIN_SKIP', { id: 'word', key: '2026-08-24' })) === JSON.stringify(unskipped), '移除跳过领域动作，直接调用也不改变状态');
unskipped = run(unskipped, 'CHECKIN_COMPLETE', { id: 'word', key: '2026-08-24' });
assert(record(unskipped, '2026-08-24').status === 'completed' && checkInStats(unskipped).completed === 1, '旧跳过现在可直接完成独立周期，不必恢复或改名');
const contaminated = JSON.parse(JSON.stringify(early)); const leaked = { ...contaminated.todayTasks[0], id: 'leaked', checkInKey: '2026-08-27', dueDate: '2026-08-27' }; contaminated.todayTasks.push(leaked); contaminated.futureTasks.push({ ...leaked, id: 'leaked-future' }); contaminated.history.push({ date: '2026-08-27', tasks: [{ ...leaked, id: 'leaked-history' }] });
const isolated = normalizeData(contaminated);
assert(!isolated.todayTasks.some(value => value.checkInKey > isolated.lastRolloverDate) && isolated.futureTasks.length === 0 && !isolated.history.some(entry => entry.tasks.some(value => value.checkInKey > isolated.lastRolloverDate)) && record(isolated, '2026-08-27').advanced, '加载清理误存的未来打卡任务但保留独立提前快照，三处分区都不泄漏');
assert(JSON.stringify(normalizeData(JSON.parse(JSON.stringify(isolated)))) === JSON.stringify(isolated), '未来隔离与跳过迁移在重复加载时保持幂等');

console.log('10) 分段计数、极远日期与再次完成标识');
let ordinaryUndo = next(early, '2026-08-27'); const arrivedTaskId = task(ordinaryUndo, '2026-08-27').id;
ordinaryUndo = run(ordinaryUndo, 'TOGGLE_TODAY', { id: arrivedTaskId }); ordinaryUndo = run(ordinaryUndo, 'TOGGLE_TODAY', { id: arrivedTaskId });
assert(record(ordinaryUndo, '2026-08-27').status === 'completed' && !record(ordinaryUndo, '2026-08-27').advanced && !record(ordinaryUndo, '2026-08-27').backfilled, '普通日程撤销后当天重完不再标为提前打卡');
let undoBackfill = run(next(early, '2026-08-28'), 'CHECKIN_UNDO', { id: 'word', key: '2026-08-27' }); undoBackfill = run(undoBackfill, 'CHECKIN_BACKFILL', { id: 'word', key: '2026-08-27' });
assert(record(undoBackfill, '2026-08-27').backfilled && !record(undoBackfill, '2026-08-27').advanced && record(undoBackfill, '2026-08-27').name === earlySnapshot.name, '提前完成到期撤销后补卡只保留补卡标记，名称快照不改');
assert(record(next(weekly, '2026-09-02'), '2026-09-02').name === '背单词319-328' && record(next(monthly, '2026-05-31'), '2026-05-31').name === '背单词309-318', '每周与每月多日未开应用的真实生成和只读预测完全一致');
let changedSchedule = save(projected, item({ ...projected.checkIns[0], frequency: 'weekly', weekdays: [1, 3] })); changedSchedule = next(changedSchedule, '2026-09-02');
changedSchedule = save(changedSchedule, item({ ...changedSchedule.checkIns[0], frequency: 'monthly', monthDays: [5, 15] }));
assert(previewCheckInRecord(changedSchedule, 'word', '2026-10-15').name === '背单词349-358' && record(next(changedSchedule, '2026-10-15'), '2026-10-15').name === '背单词349-358', '节律切换从新的首个有效周期接续，不把被移除的今日周期重复计数');
const hugeStart = save(fresh(), item({ startDate: '9999-01-01', autoIncrement: true }));
const NativeDate = globalThis.Date; let dateCreations = 0;
class CountingDate extends NativeDate { constructor(...args) { super(...args); dateCreations++; } }
let farRows; let farPreview;
try { globalThis.Date = CountingDate; farRows = checkInFutureTimeline(hugeStart, 'word', 3); farPreview = previewCheckInRecord(projected, 'word', '9999-01-01'); } finally { globalThis.Date = NativeDate; }
assert(farRows.map(value => value.key).join(',') === '9999-01-01,9999-01-02,9999-01-03' && farRows[2].name === '背单词309-318' && dateCreations < 100, '远年开始直接跳到开始日期，日频投影常数计数而非扫描数百万天');
assert(farPreview.name && farPreview.name !== projected.checkIns[0].name, '远年日频投影仍返回按周期计算的正确非初始内容');
const inconsistentPause = projected.clone(); inconsistentPause.checkIns[0].paused = false; inconsistentPause.checkIns[0].pauses.push({ from: '2026-08-25', to: '' });
assert(checkInFutureTimeline(inconsistentPause, 'word', 3).length === 0, '兼容暂停布尔值不一致但未闭合暂停区间，及时结束未来查询');
let monthlyRows; dateCreations = 0;
try { globalThis.Date = CountingDate; monthlyRows = checkInFutureTimeline(monthly, 'word', 30); } finally { globalThis.Date = NativeDate; }
assert(monthlyRows.length === 30 && dateCreations < 5000 && monthlyRows[29].name === '背单词589-598', '稀疏月频时间线只算一次起点，后续增量接续而不反复从头计数：' + dateCreations + '/' + monthlyRows[29].name);


console.log('11) 未来提前完成撤销及再次到期');
const earlyBeforeUndo = JSON.stringify(early);
let futureUndone = run(early, 'CHECKIN_UNDO', { id: 'word', key: '2026-08-27' });
assert(record(futureUndone, '2026-08-27').status === 'ready' && !record(futureUndone, '2026-08-27').advanced && !record(futureUndone, '2026-08-27').completedAt && record(futureUndone, '2026-08-27').name === earlySnapshot.name, '提前撤销清完成状态与时间，保留该日期名称快照');
assert(JSON.stringify(futureUndone.todayTasks) === JSON.stringify(early.todayTasks) && !futureUndone.futureTasks.length && !futureUndone.history.length && futureUndone.checkIns[0].name === early.checkIns[0].name && JSON.stringify(early) === earlyBeforeUndo, '提前撤销不产生日程、不改当前进度且不污染源数据');
assert(error(futureUndone, 'CHECKIN_UNDO', { id: 'word', key: '2026-08-27' }) && error(projected, 'CHECKIN_UNDO', { id: 'word', key: '2026-08-26' }), '未完成未来周期或重复撤销有错误提示');
let repeatAdvance = run(futureUndone, 'CHECKIN_ADVANCE', { id: 'word', key: '2026-08-27' });
assert(record(repeatAdvance, '2026-08-27').advanced && record(repeatAdvance, '2026-08-27').status === 'completed' && record(repeatAdvance, '2026-08-27').name === earlySnapshot.name && repeatAdvance.checkInRecords.filter(v => v.key === '2026-08-27').length === 1, '撤销后可再次提前打卡，复用独立周期不重复记录');
futureUndone = normalizeData(JSON.parse(JSON.stringify(futureUndone)));
assert(record(futureUndone, '2026-08-27').status === 'ready' && !record(futureUndone, '2026-08-27').taskId && futureUndone.todayTasks.length === 1, '提前撤销后重启保留待完成快照，仍不泄漏未来日程');
let undoArrival = next(futureUndone, '2026-08-27');
assert(task(undoArrival, '2026-08-27') && !task(undoArrival, '2026-08-27').completed && undoArrival.checkIns[0].name === earlySnapshot.name, '提前撤销的周期真实到期后正常生成未完成日程并推进对应名称');
const undoArrivalBefore = JSON.stringify(undoArrival); undoArrival = run(undoArrival, 'CHECKIN_SYNC');
assert(JSON.stringify(undoArrival) === undoArrivalBefore, '提前撤销周期到期同步幂等，不重复日程');
const undoGap = next(futureUndone, '2026-08-30');
assert(task(undoGap, '2026-08-27') && !task(undoGap, '2026-08-27').completed && taskDelayText(task(undoGap, '2026-08-27'), '2026-08-30', '2026-08-30').includes('3'), '跳过到期日打开时，已确认后撤销的周期保留为延期未完成日程');
let undoPaused = run(early, 'CHECKIN_PAUSE', { id: 'word' }); undoPaused = run(undoPaused, 'CHECKIN_UNDO', { id: 'word', key: '2026-08-27' }); undoPaused = next(undoPaused, '2026-08-27');
assert(record(undoPaused, '2026-08-27').status === 'ready' && !task(undoPaused, '2026-08-27'), '暂停后仍能撤销提前完成，停用周期不因此生成日程');
const fakeFuture = early.clone(); record(fakeFuture, '2026-08-27').advanced = false;
assert(error(fakeFuture, 'CHECKIN_UNDO', { id: 'word', key: '2026-08-27' }) && error(early, 'CHECKIN_UNDO', { id: 'word', key: '2026-08-27', text: '改名' }), '非提前完成的未来脏数据和携带改名的撤销请求均拒绝');

console.log('12) 打卡分组保存、日程衔接和历史保护');
let grouped = save(fresh(), item({ autoIncrement: true, group: '  学习  ' }));
assert(grouped.checkIns[0].group === '学习' && grouped.groups.join(',') === '学习' && task(grouped, '2026-08-24').group === '学习' && record(grouped, '2026-08-24').group === '学习', '创建计划原子保存trim后的分组与目录，今日任务及快照同步归组');
const groupedBeforeInvalid = JSON.stringify(grouped);
assert(JSON.stringify(save(grouped, item({ id: 'bad', name: '', group: '不应创建' }))) === groupedBeforeInvalid, '计划校验失败时不独立创建分组');
grouped = save(grouped, item({ id: 'another', name: '运动', group: '学习' }));
assert(grouped.groups.filter(v => v === '学习').length === 1 && grouped.checkIns.length === 2, '多个打卡计划复用同名目录');
const groupedClone = grouped.clone(); groupedClone.checkIns[0].group = '副本'; record(groupedClone, '2026-08-24').group = '记录副本';
assert(grouped.checkIns[0].group === '学习' && record(grouped, '2026-08-24').group === '学习' && normalizeData(JSON.parse(JSON.stringify(grouped))).checkIns[0].group === '学习', '分组字段参与复制和持久化，副本不回写原数据');
const legacyGroup = JSON.parse(JSON.stringify(grouped)); delete legacyGroup.checkIns[0].group; delete legacyGroup.checkInRecords[0].group;
assert(normalizeData(legacyGroup).checkIns[0].group === '' && record(normalizeData(legacyGroup), '2026-08-24').group === '学习', '旧计划默认未分组，已有日程的历史归属可回填到其独立周期');
grouped = run(grouped, 'CHECKIN_ADVANCE', { id: 'word', key: '2026-08-27' });
grouped = save(grouped, item({ ...grouped.checkIns[0], group: '阅读' }));
assert(task(grouped, '2026-08-24').group === '阅读' && record(grouped, '2026-08-27').group === '阅读' && grouped.groups.includes('阅读'), '编辑计划归属同步当前关联任务和未来周期，但不改未来名称');
grouped = run(grouped, 'CHECKIN_COMPLETE', { id: 'word', key: '2026-08-24' }); grouped = next(grouped, '2026-08-25');
grouped = save(grouped, item({ ...grouped.checkIns[0], group: '复习' }));
assert(task(grouped, '2026-08-25').group === '复习' && grouped.history.find(v => v.date === '2026-08-24').tasks.find(v => v.checkInId === 'word').group === '阅读' && record(grouped, '2026-08-24').group === '阅读', '变更分组保留已归档历史的归属，只改变当前和后续周期');
const groupedArrival = next(grouped, '2026-08-27');
assert(task(groupedArrival, '2026-08-27').group === '复习' && task(groupedArrival, '2026-08-27').completed, '提前完成周期到期日程采用当前计划设置的分组');
let groupedBackfill = save(fresh(), item({ startDate: '2026-08-20', group: '阅读' }));
groupedBackfill = run(groupedBackfill, 'CHECKIN_BACKFILL', { id: 'word', key: '2026-08-21', text: '当时阅读' });
groupedBackfill = run(groupedBackfill, 'CHECKIN_UNDO', { id: 'word', key: '2026-08-21' });
assert(task(groupedBackfill, '2026-08-21').group === '阅读', '历史补卡快照保留组别，撤销回到日程时归入该组');
let groupRemoved = run(grouped, 'DELETE_GROUP', { group: '复习', section: 'today' }); groupRemoved = next(normalizeData(JSON.parse(JSON.stringify(groupRemoved))), '2026-08-27');
assert(!groupRemoved.groups.includes('复习') && groupRemoved.checkIns[0].group === '' && task(groupRemoved, '2026-08-27').group === null && record(groupRemoved, '2026-08-24').group === '阅读', '删除最后分区的目录解除计划及未来快照归属，重启或到期不会复活组，历史不回写');
let futureGroupOnly = save(fresh(), item({ startDate: '2026-09-01', group: '未来组' })); futureGroupOnly = run(futureGroupOnly, 'DELETE_GROUP', { group: '未来组', section: 'today' }); futureGroupOnly = next(futureGroupOnly, '2026-09-01');
assert(!futureGroupOnly.groups.includes('未来组') && task(futureGroupOnly, '2026-09-01').group === null, '没有当前日程的未来计划也能解除已删除目录，首期不会复活组');
let sharedGroup = save(fresh(), item({ group: '共享' })); sharedGroup = run(sharedGroup, 'ADD_TASK', { section: 'future', text: '普通安排', group: '共享', dueDate: '2026-08-30' });
sharedGroup = run(sharedGroup, 'DELETE_GROUP', { group: '共享', section: 'today' });
assert(sharedGroup.groups.includes('共享') && sharedGroup.checkIns[0].group === '共享' && task(sharedGroup, '2026-08-24').group === null && record(sharedGroup, '2026-08-24').group === '', '只删一个分区且另一分区仍使用目录时，当前任务解除分组，计划后续归属保留');
let restoreRemoved = run(grouped, 'DELETE_GROUP', { group: '阅读', section: 'today' }); restoreRemoved = run(restoreRemoved, 'CHECKIN_UNDO', { id: 'word', key: '2026-08-24' });
assert(task(restoreRemoved, '2026-08-24').group === null && !restoreRemoved.groups.includes('阅读'), '撤销历史记录不会使已经删除的组目录复活');
const clearedGroup = save(grouped, item({ ...grouped.checkIns[0], group: '' }));
assert(clearedGroup.checkIns[0].group === '' && task(clearedGroup, '2026-08-25').group === null && record(clearedGroup, '2026-08-27').group === '', '显式取消计划分组同步当前与未来，但保留可复用空目录');

console.log('13) 编辑立即刷新、重新定位起始周期');
let shifted = save(fresh(), item({ name: '看网课第10节', step: 1, autoIncrement: true }));
shifted.todayAnchorId = task(shifted, '2026-08-24').id;
const shiftedOriginal = JSON.stringify(shifted);
shifted = save(shifted, item({ ...shifted.checkIns[0], startDate: '2026-08-25' }));
assert(!record(shifted, '2026-08-24') && !task(shifted, '2026-08-24') && checkInTimeline(shifted, 'word').length === 0 && !previewCheckInRecord(shifted, 'word', '2026-08-24'), '今日开始改为明日，旧今日快照、日程和时间线立即清除');
assert(shifted.checkIns[0].rangeUpdatedFor === '' && shifted.checkIns[0].nameAnchorDate === '2026-08-25' && previewCheckInRecord(shifted, 'word', '2026-08-25').name === '看网课第10节', '开始日期后移重置旧生成标记，明日首期仍是第10节');
assert(checkInStats(shifted).total === 0 && shifted.todayAnchorId === null && shifted.futureTasks.length === 0 && JSON.parse(shiftedOriginal).todayTasks.length === 1, '重新安排清除今日统计、自动定位锚点和未来日程，也不污染输入状态');
const restartedShift = normalizeData(JSON.parse(JSON.stringify(shifted)));
assert(record(next(restartedShift, '2026-08-25'), '2026-08-25').name === '看网课第10节' && previewCheckInRecord(restartedShift, 'word', '2026-08-26').name === '看网课第11节', '重启及跨日首次生成与未来投影使用同一正确编号');
shifted = save(shifted, item({ ...shifted.checkIns[0], startDate: '2026-08-26' }));
shifted = save(shifted, item({ ...shifted.checkIns[0], startDate: '2026-08-24', name: '复习网课第20节' }));
assert(record(shifted, '2026-08-24').name === '复习网课第20节' && shifted.todayTasks.length === 1 && shifted.checkIns[0].schedules.length === 1 && previewCheckInRecord(shifted, 'word', '2026-08-26').name === '复习网课第22节', '同日多次改期再改回来只有一个节律版本和一个今日周期');
let futureStartEdit = save(fresh(), item({ startDate: '2026-08-28', autoIncrement: true }));
futureStartEdit = save(futureStartEdit, item({ ...futureStartEdit.checkIns[0], startDate: '2026-08-25' }));
assert(record(next(futureStartEdit, '2026-08-28'), '2026-08-28').name === '背单词319-328', '修改尚未到来的原开始日期后，旧未来版本不会重新覆盖新节律');
let historyProtected = save(fresh(), item({ autoIncrement: true }));
historyProtected = run(historyProtected, 'CHECKIN_COMPLETE', { id: 'word', key: '2026-08-24' });
const completedSnapshot = JSON.stringify(record(historyProtected, '2026-08-24'));
historyProtected = save(historyProtected, item({ ...historyProtected.checkIns[0], name: '新课第10节', step: 1, startDate: '2026-08-25' }));
assert(JSON.stringify(record(historyProtected, '2026-08-24')) === completedSnapshot && previewCheckInRecord(historyProtected, 'word', '2026-08-25').name === '新课第10节', '编辑起始日期和名称保留真正完成的历史快照，新节律从新首期开始');
historyProtected = next(next(historyProtected, '2026-08-25'), '2026-08-26');
const pastPendingName = record(historyProtected, '2026-08-25').name;
historyProtected = save(historyProtected, item({ ...historyProtected.checkIns[0], name: '改名第50节' }));
assert(record(historyProtected, '2026-08-25').name === pastPendingName && task(historyProtected, '2026-08-25').text === pastPendingName && task(historyProtected, '2026-08-26').text === '改名第50节', '编辑刷新今天但不回写过去未完成延期条目的原内容');
let futureUndoneEdit = save(futureUndone, item({ ...futureUndone.checkIns[0], name: '新单词100-109' }));
assert(record(futureUndoneEdit, '2026-08-27').name === '新单词130-139' && !futureUndoneEdit.futureTasks.length, '未来提前完成撤销后再次编辑按新计划刷新尚未完成的该期内容');

let completedFrequency = save(fresh(), item({ name: '看网课第10节', step: 1, autoIncrement: true }));
completedFrequency = run(completedFrequency, 'CHECKIN_COMPLETE', { id: 'word', key: '2026-08-24' });
completedFrequency = save(completedFrequency, item({ ...completedFrequency.checkIns[0], frequency: 'weekly', weekdays: [1, 3] }));
assert(previewCheckInRecord(completedFrequency, 'word', '2026-08-26').name === '看网课第11节', '已完成今日仍属于新节律时保留消耗的编号，下个有效周期不重复第10节');
completedFrequency = save(completedFrequency, item({ ...completedFrequency.checkIns[0], startDate: '2026-08-20' }));
assert(previewCheckInRecord(completedFrequency, 'word', '2026-08-26').name === '看网课第11节' && record(completedFrequency, '2026-08-24').status === 'completed', '开始日期前移但已完成今日仍有效时，不回退下一期编号');

console.log('14) 周期进度、编辑完成状态与日程同步');
{
  let ordered = save(save(fresh(), item(), 25), item({ id: 'other', name: '散步' }));
  const ids = ordered.todayTasks.map(t => t.id);
  const first = task(ordered, '2026-08-24').id;
  ordered.todayAnchorId = first;
  ordered = run(ordered, 'CHECKIN_COMPLETE', { id: 'word', key: '2026-08-24' });
  ordered = run(ordered, 'CHECKIN_UNDO', { id: 'word', key: '2026-08-24' });
  assert(ids.length === 2 && ids[0] === first && ordered.todayTasks.map(t => t.id).join() === ids.join(),
    '从打卡页撤销时当日关联项仍在原位，后续日程不前移');
  assert(ordered.todayAnchorId === first && !ordered.todayTasks[0].completed && ordered.todayTasks[0].progress === 25 && record(ordered, '2026-08-24').progress === 25,
    '撤销重建关联项保留原定位并回到25%');
}
{
  const key = '2026-08-24';
  for (const original of [null,0,25,95]) {
    for (const fromHome of [false,true]) {
      let state = save(fresh(), item(), original);
      const id = task(state, key).id;
      state = fromHome ? run(state, 'TOGGLE_TODAY', {id}) : run(state,'CHECKIN_COMPLETE',{id:'word',key});
      assert(record(state,key).progress === (original === null ? null : 100) && task(state,key).completed, '从任一入口完成有进度/无进度打卡');
      state = normalizeData(JSON.parse(JSON.stringify(state)));
      state = fromHome ? run(state,'CHECKIN_UNDO',{id:'word',key}) : run(state,'TOGGLE_TODAY',{id});
      assert(task(state,key).progress === original && record(state,key).progress === original && !task(state,key).completed &&
        record(state,key).status === 'ready' && checkInStats(state).completed === 0,'重启改从另一入口撤销，状态、统计和原始进度一致');
    }
  }
  // 进度编辑用真实完成时间记账，跨日用例与本机日期对齐，不改动系统时钟。
  const now = load('PlanerEngine').todayKey();
  const tomorrow = load('PlanerEngine').addDays(now,1);
  let state = save(fresh(now), item({startDate:now}), 30);
  state = save(state, state.checkIns[0], 100);
  state = next(normalizeData(JSON.parse(JSON.stringify(state))), tomorrow);
  const archived = state.history.find(entry=>entry.date===now).tasks.find(t=>t.checkInKey===now);
  state = run(state,'RESTORE',{id:archived.id,entryDate:now,target:'today'});
  assert(task(state,now).progress===30 && record(state,now).progress===30 &&
    record(state,tomorrow).progress===null, '历史恢复只还原原日期30%，不会给今天写入百分比');
  const nextKey = '2026-08-26';
  state = save(fresh(), item({startDate:nextKey}), 80);
  state = run(state,'CHECKIN_ADVANCE',{id:'word',key:nextKey});
  state = run(normalizeData(JSON.parse(JSON.stringify(state))),'CHECKIN_UNDO',{id:'word',key:nextKey});
  assert(record(state,nextKey)?.progress===80 && !state.todayTasks.length, '提前完成撤销后保留未来80%进度且不生成日程');
}
let progressState = save(fresh(), item({ autoIncrement: true }), 45);
assert(task(progressState, '2026-08-24').progress === 45 && record(progressState, '2026-08-24').progress === 45 && record(progressState, '2026-08-24').status === 'ready', '保存本期进度同时写入独立周期和当日日程');
const editable = checkInEditableRecord(progressState, progressState.checkIns[0]); editable.progress = 99;
assert(record(progressState, '2026-08-24').progress === 45 && checkInEditableRecord(progressState, progressState.checkIns[0]).key === '2026-08-24', '编辑器读取的是独立周期副本，不在拖动过程中修改应用数据');
progressState = save(progressState, item({ ...progressState.checkIns[0], name: '复习单词289-298', group: '学习' }));
assert(record(progressState, '2026-08-24').progress === 45 && task(progressState, '2026-08-24').progress === 45 && task(progressState, '2026-08-24').text === '复习单词289-298', '只改名称或分组不覆盖本期已有进度');
progressState = save(progressState, progressState.checkIns[0], 100);
assert(record(progressState, '2026-08-24').status === 'completed' && task(progressState, '2026-08-24').completed && task(progressState, '2026-08-24').progress === 100 && checkInStats(progressState).completed === 1, '进度达到100同步完成状态、完成时间和统计');
progressState = save(progressState, progressState.checkIns[0], null);
assert(record(progressState, '2026-08-24').progress === null && task(progressState, '2026-08-24').progress === null && record(progressState, '2026-08-24').status === 'completed', '清除百分比沿用普通日程语义，保留完成状态');
progressState = save(progressState, progressState.checkIns[0], 60);
assert(record(progressState, '2026-08-24').status === 'ready' && !task(progressState, '2026-08-24').completed && !record(progressState, '2026-08-24').completedAt && task(progressState, '2026-08-24').progress === 60, '已完成周期改为低于100时取消完成并保留新进度');
progressState = run(progressState, 'CHECKIN_COMPLETE', { id: 'word', key: '2026-08-24' });
progressState = run(progressState, 'CHECKIN_UNDO', { id: 'word', key: '2026-08-24' });
assert(record(progressState, '2026-08-24').progress === 60 && task(progressState, '2026-08-24').progress === 60 && !task(progressState, '2026-08-24').completed, '完成后撤销还原60%，周期与重建日程进度一致');
progressState = run(progressState, 'EDIT_TASK', { id: task(progressState, '2026-08-24').id, progress: 75 });
const progressReloaded = normalizeData(JSON.parse(JSON.stringify(progressState)));
assert(record(progressReloaded, '2026-08-24').progress === 75 && checkInEditableRecord(progressReloaded, progressReloaded.checkIns[0]).progress === 75, '普通日程入口修改进度后周期和编辑器读取最新值，重启不丢失');
const progressNext = next(progressReloaded, '2026-08-25');
assert(record(progressNext, '2026-08-25').progress === null && task(progressNext, '2026-08-25').progress === null && record(progressNext, '2026-08-24').progress === 75, '新周期不继承上一期百分比，旧周期保持原进度');
{
  // 将保存前的确认内容与实际保存后消失的未完成进度逐一比对，防止提示过多或漏报。
  const partial = save(fresh(),item(),25);
  const sources = [partial, save(fresh(),item(),0), save(fresh(),item(),100),
    run(partial,'CHECKIN_PAUSE',{id:'word'}),
    save(fresh(), item({startDate:'2026-08-25'}), 40),
    save(next(partial,'2026-08-25'),item(),60)];
  const rules = [{name:'只改名称'}, {startDate:'2026-08-28'}, {frequency:'weekly',weekdays:[1,4]},
    {frequency:'weekly',weekdays:[2]}, {frequency:'monthly',monthDays:[31]}, {frequency:'weekly',quota:3}];
  let checked=0;
  for(const before of sources) for(const rule of rules){
    const candidate = Object.assign(before.checkIns[0].clone(),rule);
    const snapshot = JSON.stringify(before);
    const warnings = removedCheckInProgress(before,candidate).map(r=>[r.key,r.progress]);
    const impacted = removedQuotaSwitchTasks(before,candidate);
    if (snapshot!==JSON.stringify(before)) throw new Error('预览进度影响时改变了数据');
    const after = save(before,candidate);
    const stillThere = new Set([...after.todayTasks,...after.futureTasks].map(t=>t.id));
    const removedTasks = [...before.todayTasks,...before.futureTasks].filter(t=>t.checkInId===candidate.id&&!stillThere.has(t.id));
    if(impacted!==(candidate.quota>0?removedTasks.length:0))throw new Error('切换次数时日程提醒与实际结果不一致');
    const dropped = before.checkInRecords.filter(r=>r.status!=='completed' && r.progress>0 &&
      !after.checkInRecords.some(value=>value.itemId===r.itemId && value.key===r.key && value.progress===r.progress))
      .map(r=>[r.key,r.progress]);
    if(JSON.stringify(warnings)!==JSON.stringify(dropped)) throw new Error(JSON.stringify({rule,warnings,dropped}));
    checked++;
  }
  assert(checked===36, '36 种规则编辑的影响预告与实际移除结果一致，涵盖过去、今天、未来、暂停与已完成');
}
const untouchedFuture = save(fresh(), item({ startDate: '2026-08-25' }), null);
assert(!untouchedFuture.checkInRecords.length && !untouchedFuture.todayTasks.length,
  '未来计划只清空进度时不制造空记录和日程');
const invalidPeriod = run(progressState, 'CHECKIN_SAVE', {checkIn:progressState.checkIns[0], progress:90,key:'2026-02-30'});
assert(record(invalidPeriod, '2026-08-24').progress===75 && task(invalidPeriod, '2026-08-24').progress===75,
  '无效周期日期不能误写今天的进度');
let futureProgress = save(progressState, item({ ...progressState.checkIns[0], startDate: '2026-08-25' }), 50);
assert(!record(futureProgress, '2026-08-24') && record(futureProgress, '2026-08-25').progress === 50 && record(futureProgress, '2026-08-25').name === '复习单词289-298' && !futureProgress.todayTasks.length && !futureProgress.futureTasks.length, '改为明日开始并设置50%只写新首期进度，今天清除且不泄漏未来日程');
futureProgress = save(futureProgress, futureProgress.checkIns[0], 100);
assert(record(futureProgress, '2026-08-25').status === 'completed' && record(futureProgress, '2026-08-25').advanced && checkInStats(futureProgress).completed === 0 && !futureProgress.todayTasks.length && !futureProgress.futureTasks.length, '未来首期100%记为提前完成，不提前进入今日统计和日程');
const arrivedProgress = next(normalizeData(JSON.parse(JSON.stringify(futureProgress))), '2026-08-25');
assert(task(arrivedProgress, '2026-08-25').completed && task(arrivedProgress, '2026-08-25').progress === 100 && task(arrivedProgress, '2026-08-25').text === '复习单词289-298', '未来进度重启到期后正确落入当日日程');
const clearedArrivedProgress = save(arrivedProgress, arrivedProgress.checkIns[0], null);
assert(record(clearedArrivedProgress, '2026-08-25').advanced && task(clearedArrivedProgress, '2026-08-25').completedDate === '2026-08-25' && task(clearedArrivedProgress, '2026-08-25').progress === null, '到期后清除提前完成项百分比仍保留提前标记及原周期归档日期');
futureProgress = save(futureProgress, futureProgress.checkIns[0], 25);
assert(!record(futureProgress, '2026-08-25').advanced && record(futureProgress, '2026-08-25').status === 'ready' && record(futureProgress, '2026-08-25').progress === 25 && !futureProgress.todayTasks.length, '降低未来周期进度会取消提前完成且仍不生成未来日程');
futureProgress = next(futureProgress, '2026-08-25');
assert(task(futureProgress, '2026-08-25').progress === 25 && previewCheckInRecord(futureProgress, 'word', '2026-08-26').progress === null, '未来未完成进度到期保留，下一期投影仍独立');
assert(error(progressState, 'CHECKIN_SAVE', { checkIn: progressState.checkIns[0], progress: Number.NaN }) && error(progressState, 'CHECKIN_SAVE', { checkIn: progressState.checkIns[0], progress: -1 }), '无效进度明确拒绝，避免保存NaN或负数');
const weeklyProgressItem = item({ ...progressState.checkIns[0], frequency: 'weekly', weekdays: [3], startDate: '2026-08-25' });
assert(checkInEditableRecord(progressState, weeklyProgressItem).key === '2026-08-26', '编辑器以草稿新节律定位首个有效周期，不把开始日当作必打日');
const pausedProgress = run(progressState, 'CHECKIN_PAUSE', { id: 'word' });
assert(checkInEditableRecord(pausedProgress, pausedProgress.checkIns[0]).progress === 75 && !checkInEditableRecord(pausedProgress, item({ ...pausedProgress.checkIns[0], startDate: '2026-08-25' })), '暂停后可读已有今日进度，不预造暂停期间未来进度');

console.log('21) 结束打卡收入历史、恢复从当天继续');
let archived = save(fresh(), item({ name: '看网课第10节', step: 1, autoIncrement: true }));
for (const day of ['2026-08-25', '2026-08-26', '2026-08-27', '2026-08-28']) archived = next(archived, day);
archived = run(archived, 'CHECKIN_COMPLETE', { id: 'word', key: '2026-08-28' });
assert(record(archived, '2026-08-28').name === '看网课第14节' && archived.todayTasks.length === 5, '结束前已完成第14节，今日仍保留未完成旧周期');
const completedBeforeEnd = archived.todayTasks.filter(value => value.completed).length;
archived = run(archived, 'CHECKIN_END', { id: 'word' });
assert(archived.checkIns.length === 1 && archived.checkIns[0].endedDate === '2026-08-28' && archived.checkIns[0].paused, '结束打卡标记结束日并转为暂停，计划仍保留在打卡数据中');
assert(archived.todayTasks.length === completedBeforeEnd && archived.todayTasks.every(value => value.completed) && archived.futureTasks.length === 0, '结束只移除未完成的当日与未来日程，已完成项保留');
assert(archived.checkInRecords.length === 5 && record(archived, '2026-08-27').status === 'ready', '结束不清除任何周期快照，历史记录完整保留');
assert(checkInStats(archived).total === 0 && checkInStats(archived, 'word').total === 5 && checkInStats(archived, 'word').completed === 1, '整体统计排除已结束计划，单独查询仍能看到该计划的历史统计');
assert(checkInFutureTimeline(archived, 'word', 5).length === 0 && checkInTimeline(archived, 'word', 5)[0].key === '2026-08-28', '结束后不再投影未来周期，历史时间线仍从结束日向前读取');
assert(error(archived, 'CHECKIN_END', { id: 'word' }) === '该打卡已结束' && !error(archived, 'CHECKIN_RESTORE', { id: 'word' }), '重复结束被拒绝，已结束计划可以恢复');
assert(previewCheckInRestore(archived, 'word').key === '2026-08-28' && previewCheckInRestore(archived, 'word').name === '看网课第14节', '当天恢复沿用当天已有周期，不额外推进编号');
archived = run(archived, 'CHECKIN_RESTORE', { id: 'word' });
assert(archived.checkIns[0].endedDate === '' && !archived.checkIns[0].paused && archived.checkIns[0].pauses[0].to === '2026-08-28', '恢复清空结束日并把开放暂停闭合到恢复日');
assert(archived.checkInRecords.length === 5 && archived.todayTasks.length === 1 && record(archived, '2026-08-28').status === 'completed', '当天恢复不重复生成周期，也不复活已移除的未完成日程');
archived = run(archived, 'CHECKIN_END', { id: 'word' });
archived = next(archived, '2026-09-05');
assert(archived.checkInRecords.length === 5 && archived.todayTasks.length === 0, '结束期间跨日不生成任何周期或日程');
const archivedPreview = previewCheckInRestore(archived, 'word');
assert(archivedPreview.key === '2026-09-05' && archivedPreview.name === '看网课第15节', '结束 8 天后恢复，编号只按有效周期续接而不是按日历天跳号');
archived = run(archived, 'CHECKIN_RESTORE', { id: 'word' });
assert(record(archived, '2026-09-05').name === '看网课第15节' && task(archived, '2026-09-05') && !record(archived, '2026-08-29'), '恢复日生成第15节并重新进入今日日程，结束期间不留空周期');
archived = next(archived, '2026-09-06');
assert(record(archived, '2026-09-06').name === '看网课第16节' && archived.checkIns[0].name === '看网课第16节', '恢复后的下一期继续递增，计划当前名称同步推进');
let rangeArchived = save(fresh(), item({ name: '背单词289-298', step: 10, autoIncrement: true }));
rangeArchived = next(rangeArchived, '2026-08-25');
rangeArchived = run(rangeArchived, 'CHECKIN_END', { id: 'word' });
rangeArchived = next(rangeArchived, '2026-09-10');
assert(previewCheckInRestore(rangeArchived, 'word').name === '背单词309-318', '区间接续计划恢复后下一段是309-318，不丢失区间宽度');
rangeArchived = run(rangeArchived, 'CHECKIN_RESTORE', { id: 'word' });
assert(record(rangeArchived, '2026-09-10').name === '背单词309-318' && next(rangeArchived, '2026-09-11').checkInRecords.some(value => value.key === '2026-09-11' && value.name === '背单词319-328'), '区间接续恢复后继续按每期10个推进');
let weeklyArchived = save(fresh(), item({ name: '看网课第10节', step: 1, autoIncrement: true, frequency: 'weekly', weekdays: [1] }));
weeklyArchived = next(weeklyArchived, '2026-08-31');
weeklyArchived = run(weeklyArchived, 'CHECKIN_END', { id: 'word' });
weeklyArchived = next(weeklyArchived, '2026-09-02');
assert(previewCheckInRestore(weeklyArchived, 'word').key === '2026-09-07' && previewCheckInRestore(weeklyArchived, 'word').name === '看网课第12节', '每周计划在非打卡日恢复时顺延到下一个有效星期并续接编号');
weeklyArchived = run(weeklyArchived, 'CHECKIN_RESTORE', { id: 'word' });
assert(weeklyArchived.todayTasks.length === 0 && !record(weeklyArchived, '2026-09-02'), '非打卡日恢复不生成当天日程');
weeklyArchived = next(weeklyArchived, '2026-09-07');
assert(record(weeklyArchived, '2026-09-07').name === '看网课第12节' && task(weeklyArchived, '2026-09-07'), '每周计划恢复后的下一个星期一生成第12节');
let pausedArchive = save(fresh(), item({ name: '看网课第10节', step: 1, autoIncrement: true }));
pausedArchive = run(pausedArchive, 'CHECKIN_PAUSE', { id: 'word' }); pausedArchive = next(pausedArchive, '2026-08-27');
pausedArchive = run(pausedArchive, 'CHECKIN_END', { id: 'word' }); pausedArchive = next(pausedArchive, '2026-09-01');
const pausedArchivePauses = pausedArchive.checkIns[0].pauses.length;
assert(previewCheckInRestore(pausedArchive, 'word').name === '看网课第11节', '先暂停再结束的计划恢复后仍从暂停前最后一期续接');
pausedArchive = run(pausedArchive, 'CHECKIN_RESTORE', { id: 'word' });
assert(pausedArchive.checkIns[0].pauses.length === pausedArchivePauses && pausedArchive.checkIns[0].pauses.every(value => value.to) && record(pausedArchive, '2026-09-01').name === '看网课第11节', '已有暂停区间被闭合而不是叠加第二个，恢复日正常生成下一期');
const endedEdit = save(archived, item({ ...archived.checkIns[0], name: '结束改名第20节' }));
assert(endedEdit.checkIns[0].endedDate === '' && endedEdit.checkIns[0].name === '结束改名第20节', '恢复后的计划可正常编辑改名，编辑不会误写结束日');
let endedForEdit = run(rangeArchived, 'CHECKIN_END', { id: 'word' });
endedForEdit = save(endedForEdit, item({ ...endedForEdit.checkIns[0], name: '结束态改名第1节' }));
assert(endedForEdit.checkIns[0].endedDate === '2026-09-10' && endedForEdit.checkIns[0].paused, '编辑表单不能把已结束计划改回进行中');
let activeAndEnded = save(fresh(), item({ id: 'word', name: '看网课第10节', step: 1, autoIncrement: true }));
activeAndEnded = save(activeAndEnded, item({ id: 'run', name: '跑步', startDate: '2026-08-24', autoIncrement: false }));
activeAndEnded = run(activeAndEnded, 'CHECKIN_END', { id: 'word' });
assert(activeAndEnded.checkInRecords.some(value => value.itemId === 'word') && checkInStats(activeAndEnded).total === 1 && checkInStats(activeAndEnded).completed === 0, '结束一个计划后整体统计只保留进行中计划，已结束计划的快照不再计入');
const endedSnapshot = JSON.stringify(activeAndEnded);
const deletedEnded = run(activeAndEnded, 'CHECKIN_DELETE', { id: 'word' });
assert(deletedEnded.checkIns.length === 1 && deletedEnded.checkIns[0].id === 'run' && !deletedEnded.checkInRecords.some(value => value.itemId === 'word') && JSON.parse(endedSnapshot).checkInRecords.length === 2, '永久删除已结束计划清理其全部记录，不影响进行中的计划');
const clearedArchive = run(activeAndEnded, 'CHECKIN_CLEAR_ARCHIVE');
assert(clearedArchive.checkIns.length === 1 && clearedArchive.checkIns[0].id === 'run' && !clearedArchive.checkInRecords.some(value => value.itemId === 'word'), '清空历史打卡只删除已结束计划及其记录');
assert(!error(activeAndEnded, 'CHECKIN_CLEAR_ARCHIVE') && error(activeAndEnded, 'CHECKIN_RESTORE', { id: 'run' }) === '该打卡尚未结束' && previewCheckInRestore(activeAndEnded, 'run') === undefined, '清空动作无需选中计划，进行中的计划不能恢复或生成恢复预览');
const normalizedEnded = normalizeData(JSON.parse(JSON.stringify(activeAndEnded)));
assert(normalizedEnded.checkIns[0].endedDate === '2026-08-24' && normalizedEnded.checkIns[0].paused && normalizedEnded.checkIns[0].pauses.some(value => !value.to), '重启后结束状态、暂停与开放区间保持，历史打卡仍可恢复');
const legacyActive = JSON.parse(JSON.stringify(activeAndEnded)); delete legacyActive.checkIns[0].endedDate;
legacyActive.checkIns[0].paused = false; legacyActive.checkIns[0].pauses = [];
assert(normalizeData(legacyActive).checkIns[0].endedDate === '' && !normalizeData(legacyActive).checkIns[0].paused, '旧数据没有结束字段时按进行中读取');
const endedNotPaused = JSON.parse(JSON.stringify(activeAndEnded)); endedNotPaused.checkIns[0].paused = false; endedNotPaused.checkIns[0].pauses = [];
const repairedEnded = normalizeData(endedNotPaused);
assert(repairedEnded.checkIns[0].paused && repairedEnded.checkIns[0].pauses.length === 1 && !repairedEnded.checkIns[0].pauses[0].to, '结束日存在但暂停状态缺失时，读取补回暂停与开放区间，避免结束后继续生成');
const invalidEnded = JSON.parse(JSON.stringify(activeAndEnded)); invalidEnded.checkIns[0].endedDate = '2026-13-40';
assert(normalizeData(invalidEnded).checkIns[0].endedDate === '' && !normalizeData(invalidEnded).checkIns[0].endedDate, '无效结束日期被清除，不产生无法恢复的历史状态');

console.log('22) 改频率后历史名称不会被重复分配');
let dedupe = save(fresh('2026-11-05'), item({ name: '背单词359-368', startDate: '2026-11-04', frequency: 'weekly', weekdays: [4, 5, 6], autoIncrement: true, step: 10 }));
dedupe = run(dedupe, 'CHECKIN_COMPLETE', { id: 'word', key: '2026-11-05' }); dedupe = next(dedupe, '2026-11-06');
dedupe = run(dedupe, 'CHECKIN_COMPLETE', { id: 'word', key: '2026-11-06' }); dedupe = next(dedupe, '2026-11-07');
dedupe = run(dedupe, 'CHECKIN_COMPLETE', { id: 'word', key: '2026-11-07' }); dedupe = next(dedupe, '2026-11-08');
assert(record(dedupe, '2026-11-07').name === '背单词379-388' && !record(dedupe, '2026-11-08'), '周日改频率前，周六是最后一期且周日不是有效周期');
dedupe = save(dedupe, item({ ...dedupe.checkIns[0], weekdays: [3, 4, 5, 0] }));
assert(record(dedupe, '2026-11-08').name === '背单词389-398', '在原本无周期的周日加入周日频率，只续接下一段而不是重复周六内容');
dedupe = run(dedupe, 'CHECKIN_COMPLETE', { id: 'word', key: '2026-11-08' }); dedupe = next(dedupe, '2026-11-09');
dedupe = save(dedupe, item({ ...dedupe.checkIns[0], weekdays: [1, 2, 3, 4, 5] }));
assert(record(dedupe, '2026-11-09').name === '背单词399-408' && record(dedupe, '2026-11-08').name === '背单词389-398', '周一改频率加入周一，新周期使用下一段而不是复用周日的名称');
assert(record(dedupe, '2026-11-09').name !== record(dedupe, '2026-11-08').name, '相邻两个有效周期不再出现同名内容');
assert(previewCheckInRecord(dedupe, 'word', '2026-11-10').name === '背单词409-418', '改频率后后续周期继续按每期10个递增');
const dedupeNames = dedupe.checkInRecords.filter(value => value.itemId === 'word' && value.key >= '2026-11-05' && value.key <= '2026-11-10')
  .map(value => value.name);
assert(new Set(dedupeNames).size === dedupeNames.length, '连续周期快照的名称唯一，时间线不会出现两期同名内容');
let dedupeReady = save(fresh('2026-11-09'), item({ name: '看网课第10节', step: 1, autoIncrement: true, startDate: '2026-11-09', frequency: 'weekly', weekdays: [1] }));
assert(record(dedupeReady, '2026-11-09').name === '看网课第10节', '今日已有未完成周期使用当前名称');
dedupeReady = save(dedupeReady, item({ ...dedupeReady.checkIns[0], weekdays: [1, 2] }));
assert(record(dedupeReady, '2026-11-09').name === '看网课第10节' && previewCheckInRecord(dedupeReady, 'word', '2026-11-10').name === '看网课第11节', '今日未完成周期仍可沿用原名称，修改频率不提前递增当天内容');
dedupeReady = next(dedupeReady, '2026-11-10');
assert(record(dedupeReady, '2026-11-10').name === '看网课第11节', '今日未完成时改频率，次日才递增');
let dedupeDone = save(fresh('2026-11-09'), item({ name: '看网课第10节', step: 1, autoIncrement: true, startDate: '2026-11-09', frequency: 'weekly', weekdays: [1] }));
dedupeDone = run(dedupeDone, 'CHECKIN_COMPLETE', { id: 'word', key: '2026-11-09' });
dedupeDone = save(dedupeDone, item({ ...dedupeDone.checkIns[0], weekdays: [2] }));
assert(record(dedupeDone, '2026-11-09').name === '看网课第10节' && previewCheckInRecord(dedupeDone, 'word', '2026-11-10').name === '看网课第11节', '今日已完成且新频率不再包含今天时，下一期直接续接');
dedupeDone = next(dedupeDone, '2026-11-10');
assert(record(dedupeDone, '2026-11-10').name === '看网课第11节' && task(dedupeDone, '2026-11-10'), '改频率后次日生成第11节而不是重复第10节');
const dedupeReloaded = normalizeData(JSON.parse(JSON.stringify(dedupe)));
assert(record(dedupeReloaded, '2026-11-09').name === '背单词399-408' && dedupeReloaded.checkIns[0].name === '背单词399-408', '重启后改名结果与生成标记保持一致，不会重新分配旧名称');

console.log('24) 配额模式：每周 N 次、同日多次、顺延与编号');
function quotaItem(patch = {}) { return Object.assign(new CheckInItem(), { id: 'quota', name: '跑步第1次', startDate: '2026-11-09', frequency: 'weekly', quota: 3, carryOver: true, autoIncrement: true, step: 1 }, patch); }
let quota = save(fresh('2026-11-09'), quotaItem());
let quotaNow = quotaStatus(quota, quota.checkIns[0]);
assert(quotaNow.active && quotaNow.target === 3 && quotaNow.completed === 0 && quotaNow.remaining === 3, '每周 3 次：首期目标 3，未完成 0');
quota = run(quota, 'CHECKIN_QUOTA_ADD', { id: 'quota', key: '2026-11-09' });
quota = run(quota, 'CHECKIN_QUOTA_ADD', { id: 'quota', key: '2026-11-09' });
assert(quotaStatus(quota, quota.checkIns[0]).completed === 2 && record(quota, '2026-11-09', 'quota').count === 2, '同一天可以完成多次并累计次数');
quota = run(quota, 'CHECKIN_QUOTA_ADD', { id: 'quota', key: '2026-11-09' });
quotaNow = quotaStatus(quota, quota.checkIns[0]);
assert(quotaNow.met && quotaNow.remaining === 0 && record(quota, '2026-11-09', 'quota').entries.length === 3, '一天内完成 3 次即可达成整周目标');
assert(error(quota, 'CHECKIN_QUOTA_ADD', { id: 'quota', key: '2026-11-09' }), '目标达成后不能再加次数');
assert(quota.checkIns[0].name === '跑步第4次', '每次完成名称前进一次，三次后为第4次');
assert(checkInQuotaTimeline(quota, 'quota').length === 1 && checkInQuotaTimeline(quota, 'quota')[0].completed === 3, '配额时间线按窗口汇总，不生成每日条目');
const quotaSummary = checkInQuotaStats(quota, 'quota');
assert(quotaSummary.total === 3 && quotaSummary.completed === 3 && quotaSummary.rate === 100, '配额统计按基础次数计算完成率');
quota = run(quota, 'CHECKIN_QUOTA_REMOVE', { id: 'quota', key: '2026-11-09' });
assert(quotaStatus(quota, quota.checkIns[0]).completed === 2 && quota.checkIns[0].name === '跑步第3次', 'LIFO 撤销恢复次数与下一名称');
quota = run(quota, 'CHECKIN_QUOTA_ADD', { id: 'quota', key: '2026-11-09' });

let carry = save(fresh('2026-11-09'), quotaItem());
carry = run(carry, 'CHECKIN_QUOTA_ADD', { id: 'quota', key: '2026-11-09' });
carry = run(carry, 'CHECKIN_QUOTA_ADD', { id: 'quota', key: '2026-11-09' });
carry = next(carry, '2026-11-16');
let carryNow = quotaStatus(carry, carry.checkIns[0]);
assert(carryNow.target === 4 && carryNow.debtIn === 1 && carryNow.completed === 0, '上周 2/3：本周目标累加为 4');
for (let index = 0; index < 4; index++) carry = run(carry, 'CHECKIN_QUOTA_ADD', { id: 'quota', key: '2026-11-16' });
carryNow = quotaStatus(carry, carry.checkIns[0]);
assert(carryNow.met && carryNow.target === 4 && carry.checkIns[0].name === '跑步第7次', '顺延后一天完成 4 次，名称连续前进到第7次');
assert(record(carry, '2026-11-09', 'quota').count === 2 && record(carry, '2026-11-16', 'quota').count === 4, '旧周仍保留 2/3，新周记录 4 次');
carry = next(carry, '2026-11-23');
assert(quotaStatus(carry, carry.checkIns[0]).target === 3, '达成后下一周目标回到基础 3 次');

let debt = save(fresh('2026-11-09'), quotaItem());
debt = next(debt, '2026-11-16');
assert(quotaStatus(debt, debt.checkIns[0]).target === 6, '欠账不封顶：0/3 后下一周目标 6');
debt = next(debt, '2026-11-23');
assert(quotaStatus(debt, debt.checkIns[0]).target === 9, '继续未完成时目标继续累加');

let quotaRenamed = save(fresh('2026-11-09'), quotaItem());
quotaRenamed = run(quotaRenamed, 'CHECKIN_QUOTA_ADD', { id: 'quota', key: '2026-11-09' });
quotaRenamed = save(quotaRenamed, Object.assign(quotaRenamed.checkIns[0].clone(), { name: '跑步第99次' }));
assert(error(quotaRenamed, 'CHECKIN_QUOTA_REMOVE', { id: 'quota', key: '2026-11-09' }) !== '', '计划名称手改后拒绝撤销旧完成，避免编号倒退');

let ranged = save(fresh('2026-11-09'), quotaItem({ name: '第1-10节', step: 10 }));
ranged = run(ranged, 'CHECKIN_QUOTA_ADD', { id: 'quota', key: '2026-11-09' });
ranged = run(ranged, 'CHECKIN_QUOTA_ADD', { id: 'quota', key: '2026-11-09' });
assert(record(ranged, '2026-11-09', 'quota').entries[0].name === '第1-10节' && record(ranged, '2026-11-09', 'quota').entries[1].name === '第11-20节', '区间按每次完成顺序快照');
assert(ranged.checkIns[0].name === '第21-30节', '完成两次后下一次仍为第21-30节，不跳区间');
ranged = run(ranged, 'CHECKIN_QUOTA_REMOVE', { id: 'quota', key: '2026-11-09' });
assert(ranged.checkIns[0].name === '第11-20节', '撤销后下一名称回到被撤的区间');

let quotaMonthPlan = save(fresh('2026-11-10'), quotaItem({ frequency: 'monthly', quota: 5, name: '读书', autoIncrement: false }));
for (let index = 0; index < 5; index++) quotaMonthPlan = run(quotaMonthPlan, 'CHECKIN_QUOTA_ADD', { id: 'quota', key: '2026-11-10' });
assert(quotaStatus(quotaMonthPlan, quotaMonthPlan.checkIns[0]).met && quotaStatus(quotaMonthPlan, quotaMonthPlan.checkIns[0]).windowStart === '2026-11-01', '每月 5 次：自然月窗口，一天完成 5 次达标');
quotaMonthPlan = next(quotaMonthPlan, '2026-12-01');
assert(quotaStatus(quotaMonthPlan, quotaMonthPlan.checkIns[0]).target === 5, '跨月后目标回到基础 5 次');

let quotaSunday = save(fresh('2026-11-15'), quotaItem({ startDate: '2026-11-09' }));
assert(quotaStatus(quotaSunday, quotaSunday.checkIns[0]).windowStart === '2026-11-09', '周日仍属于周一开始的同一窗口');
quotaSunday = next(quotaSunday, '2026-11-16');
assert(quotaStatus(quotaSunday, quotaSunday.checkIns[0]).windowStart === '2026-11-16', '周一进入新窗口');

let endedQuota = save(fresh('2026-11-10'), quotaItem({ name: '第1-10节', step: 10 }));
for (let index = 0; index < 3; index++) endedQuota = run(endedQuota, 'CHECKIN_QUOTA_ADD', { id: 'quota', key: '2026-11-10' });
endedQuota = run(endedQuota, 'CHECKIN_END', { id: 'quota' });
const endedQuotaStats = checkInStats(endedQuota, 'quota');
assert(endedQuotaStats.total === 3 && endedQuotaStats.completed === 3 && endedQuotaStats.rate === 100, '已结束的配额计划仍统计当期完成');
assert(checkInQuotaTimeline(endedQuota, 'quota')[0].completed === 3, '结束当天仍计入结束窗口');


console.log('25) 配额打卡页置顶与旧首页开关迁移');
const defaultPinnedQuota = save(fresh('2026-11-09'), quotaItem());
const defaultPinnedMonth = save(fresh('2026-11-09'), quotaItem({ frequency: 'monthly', quota: 5 }));
assert(new CheckInItem().quotaPinned && defaultPinnedQuota.checkIns[0].quotaPinned && defaultPinnedMonth.checkIns[0].quotaPinned, '新建每周 / 每月次数计划默认开启打卡页置顶');
const legacyQuota = JSON.parse(JSON.stringify(defaultPinnedQuota)); delete legacyQuota.checkIns[0].quotaPinned;
const legacyQuotaMigrated = normalizeData(legacyQuota);
assert(legacyQuotaMigrated.checkIns[0].quotaPinned && JSON.stringify(legacyQuotaMigrated.checkIns[0].schedules) === JSON.stringify(defaultPinnedQuota.checkIns[0].schedules), '旧配额缺少置顶字段时默认开启，节律快照不改变');
legacyQuota.checkIns[0].showQuotaCard = false;
const hiddenLegacyQuota = normalizeData(legacyQuota);
assert(hiddenLegacyQuota.checkIns[0].quotaPinned && !Object.hasOwn(hiddenLegacyQuota.checkIns[0], 'showQuotaCard'), '旧首页隐藏开关不转译为取消置顶，读取后退役旧字段');
legacyQuota.checkIns[0].showQuotaCard = true;
assert(normalizeData(legacyQuota).checkIns[0].quotaPinned, '旧首页显示开关同样迁移为打卡页默认置顶');
assert([undefined, null, 0, 'false'].every(value => CheckInItem.copy({ ...quotaItem(), quotaPinned: value }).quotaPinned), '只有明确的布尔 false 才取消置顶，缺省或损坏值回到默认');
let unpinnedQuota = run(defaultPinnedQuota, 'CHECKIN_QUOTA_PIN', { id: 'quota', quotaPinned: false });
assert(!unpinnedQuota.checkIns[0].quotaPinned && defaultPinnedQuota.checkIns[0].quotaPinned, '用户取消置顶通过独立动作生效，并保持 reducer 原状态不可变');
const unpinnedClone = unpinnedQuota.clone(); unpinnedClone.checkIns[0].quotaPinned = true;
assert(!unpinnedQuota.checkIns[0].quotaPinned && unpinnedClone.checkIns[0].quotaPinned, 'clone 保留并隔离取消置顶偏好');
unpinnedQuota = normalizeData(JSON.parse(JSON.stringify(unpinnedQuota)));
assert(!unpinnedQuota.checkIns[0].quotaPinned, '取消置顶持久保存，重新加载不会被默认值覆盖');
unpinnedQuota = save(unpinnedQuota, Object.assign(unpinnedQuota.checkIns[0].clone(), { name: '游泳第1次', group: '运动' }));
assert(!unpinnedQuota.checkIns[0].quotaPinned && unpinnedQuota.checkIns[0].name === '游泳第1次', '编辑名称和分组后仍保留取消置顶偏好');
unpinnedQuota = run(unpinnedQuota, 'CHECKIN_QUOTA_ADD', { id: 'quota', key: '2026-11-09' });
assert(!unpinnedQuota.checkIns[0].quotaPinned && record(unpinnedQuota, '2026-11-09', 'quota').count === 1 && unpinnedQuota.checkIns[0].name === '游泳第2次', '完成次数打卡推进编号且不改变置顶偏好');
unpinnedQuota = run(unpinnedQuota, 'CHECKIN_QUOTA_REMOVE', { id: 'quota', key: '2026-11-09' });
assert(!unpinnedQuota.checkIns[0].quotaPinned && quotaStatus(unpinnedQuota, unpinnedQuota.checkIns[0]).completed === 0 && unpinnedQuota.checkIns[0].name === '游泳第1次', '撤销次数打卡恢复编号且不改变置顶偏好');
const pinSchedules = JSON.stringify(unpinnedQuota.checkIns[0].schedules);
const pinRecords = JSON.stringify(unpinnedQuota.checkInRecords);
let repinnedQuota = run(unpinnedQuota, 'CHECKIN_QUOTA_PIN', { id: 'quota', quotaPinned: true });
assert(repinnedQuota.checkIns[0].quotaPinned && JSON.stringify(repinnedQuota.checkIns[0].schedules) === pinSchedules && JSON.stringify(repinnedQuota.checkInRecords) === pinRecords, '重新置顶仅更新展示偏好，不生成节律版本或重写完成记录');
const reloadedPinned = normalizeData(JSON.parse(JSON.stringify(repinnedQuota)));
assert(JSON.stringify(normalizeData(JSON.parse(JSON.stringify(reloadedPinned)))) === JSON.stringify(reloadedPinned), '配额置顶迁移重复加载保持幂等');
repinnedQuota = next(repinnedQuota, '2026-11-16'); repinnedQuota = run(repinnedQuota, 'SELECT_DATE', { key: '2026-11-23' });
assert(repinnedQuota.checkIns[0].quotaPinned && repinnedQuota.todayTasks.length === 0 && repinnedQuota.futureTasks.length === 0, '置顶配额跨周和预览未来仍不生成首页日程或未来日程');
let fixedPinPreference = save(fresh('2026-08-24'), item({ quotaPinned: false, autoIncrement: true }));
fixedPinPreference = next(fixedPinPreference, '2026-08-25');
assert(!fixedPinPreference.checkIns[0].quotaPinned && task(fixedPinPreference, '2026-08-25').text === '背单词299-308' && record(fixedPinPreference, '2026-08-24').name === '背单词289-298', '固定日期计划的生成、延期和编号接续不受配额置顶偏好影响');
fixedPinPreference = run(fixedPinPreference, 'CHECKIN_COMPLETE', { id: 'word', key: '2026-08-25' });
assert(!fixedPinPreference.checkIns[0].quotaPinned && record(fixedPinPreference, '2026-08-25').status === 'completed' && task(fixedPinPreference, '2026-08-25').completed, '固定日期计划仍正常完成并与日程联动');

console.log('26) 配额置顶独立动作只更新展示偏好');
let pinOnly = run(defaultPinnedQuota, 'CHECKIN_QUOTA_ADD', { id: 'quota', key: '2026-11-09' });
// 模拟旧版单编号配额保存的 useRange=false，置顶不能顺带归一化为 true。
pinOnly.checkIns[0].useRange = false;
const beforePinOnly = JSON.stringify(pinOnly);
const pinOnlyExpected = JSON.parse(beforePinOnly); pinOnlyExpected.checkIns[0].quotaPinned = false;
const pinOnlyChanged = run(pinOnly, 'CHECKIN_QUOTA_PIN', { id: 'quota', quotaPinned: false });
assert(JSON.stringify(pinOnlyChanged) === JSON.stringify(pinOnlyExpected), '取消置顶只修改 quotaPinned，完整计划字段、历史、计数、日程和偏好均不变');
assert(!pinOnlyChanged.checkIns[0].useRange && JSON.stringify(pinOnly) === beforePinOnly, '旧 useRange=false 不被重算且原状态保持不变');
assert(JSON.stringify(run(pinOnlyChanged, 'CHECKIN_QUOTA_PIN', { id: 'quota', quotaPinned: false })) === JSON.stringify(pinOnlyChanged), '重复设置相同置顶状态无其他副作用');
assert(JSON.stringify(run(pinOnlyChanged, 'CHECKIN_QUOTA_PIN', { id: 'quota', quotaPinned: true })) === beforePinOnly, '重新置顶只还原偏好，不经名称解析或计划保存');
const pausedPinOnly = run(pinOnly, 'CHECKIN_PAUSE', { id: 'quota' });
const pausedPinExpected = JSON.parse(JSON.stringify(pausedPinOnly)); pausedPinExpected.checkIns[0].quotaPinned = false;
assert(!error(pausedPinOnly, 'CHECKIN_QUOTA_PIN', { id: 'quota', quotaPinned: false }) && JSON.stringify(run(pausedPinOnly, 'CHECKIN_QUOTA_PIN', { id: 'quota', quotaPinned: false })) === JSON.stringify(pausedPinExpected), '暂停中的配额允许修改置顶，暂停区间和全部其他数据不变');
assert(error(pinOnly, 'CHECKIN_QUOTA_PIN', { id: 'missing', quotaPinned: false }) && JSON.stringify(run(pinOnly, 'CHECKIN_QUOTA_PIN', { id: 'missing', quotaPinned: false })) === beforePinOnly, '不存在的计划拒绝置顶动作且不修改数据');
const fixedPinBefore = JSON.stringify(fixedPinPreference);
assert(error(fixedPinPreference, 'CHECKIN_QUOTA_PIN', { id: 'word', quotaPinned: true }) && JSON.stringify(run(fixedPinPreference, 'CHECKIN_QUOTA_PIN', { id: 'word', quotaPinned: true })) === fixedPinBefore, '固定日期计划拒绝配额置顶动作且不修改数据');
const endedPinOnly = run(pinOnly, 'CHECKIN_END', { id: 'quota' }); const endedPinBefore = JSON.stringify(endedPinOnly);
assert(error(endedPinOnly, 'CHECKIN_QUOTA_PIN', { id: 'quota', quotaPinned: false }) && JSON.stringify(run(endedPinOnly, 'CHECKIN_QUOTA_PIN', { id: 'quota', quotaPinned: false })) === endedPinBefore, '已结束计划拒绝置顶动作且不修改历史数据');
assert([undefined, null, 0, 1, 'false', 'true'].every(value => error(pinOnly, 'CHECKIN_QUOTA_PIN', { id: 'quota', quotaPinned: value }) && JSON.stringify(run(pinOnly, 'CHECKIN_QUOTA_PIN', { id: 'quota', quotaPinned: value })) === beforePinOnly), '缺少或非布尔置顶参数被拒绝，不按真值强制转换也不改变数据');

console.log('23) 从某条历史日程设置本期进度');
let targeted = save(fresh('2026-11-05'), item({ name: '看网课第10节', step: 1, autoIncrement: true, startDate: '2026-11-05', frequency: 'daily' }));
for (const day of ['2026-11-06', '2026-11-07', '2026-11-08', '2026-11-09']) targeted = next(targeted, day);
assert(record(targeted, '2026-11-07').progress === null && record(targeted, '2026-11-09').progress === null, '默认过去与今天的周期都没有进度');
targeted = run(targeted, 'CHECKIN_SAVE', { checkIn: targeted.checkIns[0], progress: 50, key: '2026-11-07' });
assert(record(targeted, '2026-11-07').progress === 50 && record(targeted, '2026-11-09').progress === null, '指定历史期数只写入该期进度，不落到今天');
assert(task(targeted, '2026-11-07').progress === 50 && !task(targeted, '2026-11-07').completed, '指定期数的关联日程同步百分比且不会误标完成');
assert(record(targeted, '2026-11-07').status === 'ready' && record(targeted, '2026-11-07').completedAt === '', '低于 100% 保持未完成并清除完成时间');
targeted = run(targeted, 'CHECKIN_SAVE', { checkIn: targeted.checkIns[0], progress: 100, key: '2026-11-07' });
assert(record(targeted, '2026-11-07').status === 'completed' && task(targeted, '2026-11-07').completed && task(targeted, '2026-11-07').progress === 100, '指定历史期数设为 100% 完成该期并同步日程');
targeted = run(targeted, 'CHECKIN_SAVE', { checkIn: targeted.checkIns[0], progress: null, key: '2026-11-07' });
assert(record(targeted, '2026-11-07').progress === null && record(targeted, '2026-11-07').status === 'completed', '清除指定期数百分比不自动撤销该期完成状态');
targeted = run(targeted, 'CHECKIN_SAVE', { checkIn: targeted.checkIns[0], progress: 50, key: '2026-11-10' });
assert(record(targeted, '2026-11-10') === undefined && record(targeted, '2026-11-09').progress === null, '未来日期没有快照时不为它伪造进度记录');
targeted = run(targeted, 'CHECKIN_SAVE', { checkIn: targeted.checkIns[0], progress: 50, key: '2026-11-01' });
assert(record(targeted, '2026-11-01') === undefined, '开始日期之前的日期不能写入进度');
targeted = run(targeted, 'CHECKIN_SAVE', { checkIn: targeted.checkIns[0], progress: 25 });
assert(record(targeted, '2026-11-09').progress === 25 && record(targeted, '2026-11-07').progress === null, '不指定期数时仍按今天 / 下一有效周期写入进度');
let orphan = save(fresh('2026-11-09'), item({ name: '看网课第10节', step: 1, autoIncrement: true, startDate: '2026-11-05', frequency: 'daily' }));
orphan.checkInRecords.push(Object.assign(new CheckInRecord(), { itemId: 'word', key: '2026-11-06', status: 'ready', name: '看网课第11节' }));
const orphanTaskCount = orphan.todayTasks.length;
orphan = run(orphan, 'CHECKIN_SAVE', { checkIn: orphan.checkIns[0], progress: 50, key: '2026-11-06' });
assert(record(orphan, '2026-11-06').progress === 50 && orphan.todayTasks.length === orphanTaskCount + 1 && task(orphan, '2026-11-06')?.progress === 50, '历史期数没有关联日程时按现有规则补出该期延期日程并同步进度');

// 隔空传送往返真实编码、导入和冷启动读取流程。
const { sharePlan, shareSchedule, decodeTransfer, importTransfer } = load('GestureTransfer');
const receive = (data, link) => importTransfer(data, decodeTransfer(link));
const transferDate = '2026-08-24';
const transferTask = Object.assign(new Task(), { id: 'transfer-test', text: '旅行 & 购物 #1', group: '周末', progress: 37,
  dueDate: '2026-08-28', scheduledDate: '2026-08-28' });
const taskLink = shareSchedule(transferTask, 'future');
const newTaskData = receive(fresh(), taskLink);
assert(newTaskData.futureTasks[0].text === transferTask.text && newTaskData.futureTasks[0].progress === 37 &&
  newTaskData.groups.includes('周末'), '隔空传入的未来日程保留正文、进度和分组');
assert(receive(newTaskData, taskLink) === newTaskData, '重复收到日程不会重复写入');
const shareSource = run(save(fresh(), item({name:'看网课第10节',step:1,autoIncrement:true})), 'CHECKIN_COMPLETE', {id:'word',key:transferDate});
const planLink = sharePlan(shareSource,'word');
const resumed = normalizeData(JSON.parse(JSON.stringify(receive(fresh(),planLink))));
assert(record(resumed,transferDate).status === 'completed' && task(resumed,transferDate).completed, '默认接续的计划在重启后保留已完成记录和当日日程');
assert(task(next(resumed,'2026-08-25'),'2026-08-25').text === '看网课第11节','接续计划的下一期从正确编号开始');
assert(receive(resumed,planLink) === resumed,'重复传送不会覆盖接收端的打卡');
shareSource.settings.shareCheckInProgress=false;
const templateLink=sharePlan(shareSource,'word');
const rulesOnly = fresh('2026-08-28');
rulesOnly.settings.shareCheckInProgress = false;
const newPlan=receive(rulesOnly,templateLink);
assert(templateLink === planLink && newPlan.checkIns[0].startDate==='2026-08-28' &&
  !task(newPlan,'2026-08-28').completed && newPlan.checkInRecords.length===1,'关闭开关时仅传规则，新计划从接收当天开始');
const quotaSource=save(fresh(),item({id:'quota-send',frequency:'weekly',quota:3}));
const qr=Object.assign(new CheckInRecord(),{itemId:'quota-send',key:transferDate,count:2,status:'completed',name:'跑步',
  entries:[{name:'第1次',completedAt:'2026-08-24T01:00:00Z'},{name:'第2次',completedAt:'2026-08-24T02:00:00Z'}]});
quotaSource.checkInRecords.push(qr);
const quotaReceived=receive(fresh(),sharePlan(quotaSource,'quota-send'));
assert(quotaReceived.checkInRecords[0].entries.length===2 && !quotaReceived.todayTasks.length,'配额打卡保留同日多条明细且不生成普通日程');
let badLinkRejected=false;
try { decodeTransfer(planLink.replace('word','another-plan')); } catch { badLinkRejected=true; }
assert(badLinkRejected,'链接中的记录必须属于收到的计划');

const { batchSnapshot, mergeBatch } = load('GestureBatch');
const sender = quotaSource.clone();
sender.todayTasks.push(Object.assign(new Task(), { id: 'bulk-today', text: '待办' }));
sender.futureTasks.push(Object.assign(new Task(), { id: 'bulk-future', text: '下周', dueDate: '2026-08-31' }));
const archiveGroup = Object.assign(new HistoryEntry(), { date: '2026-08-23', tasks: [] });
for (let n = 0; n < 146; n++) {
  archiveGroup.tasks.push(Object.assign(new Task(), { id: 'archive-' + n, text: '历史' + n, completed: true }));
}
sender.history.push(archiveGroup);
const receiver = fresh();
receiver.todayTasks.push(Object.assign(new Task(), { id: 'bulk-today', text: '本机修改' }));
assert(!sender.settings.sendScheduleHistory && !JSON.parse(batchSnapshot(sender)).history.length,
  '发送历史记录默认关闭，首页投送不附归档日程');
sender.settings.sendScheduleHistory = true;
const snapshot = batchSnapshot(sender);
const bulk = mergeBatch(receiver, snapshot);
assert(bulk.data.todayTasks[0].text === '本机修改' && bulk.data.futureTasks[0].id === 'bulk-future', '批量导入保留接收端已有日程，补入未来日程');
assert(bulk.data.history[0].date === '2026-08-23' && bulk.data.history[0].tasks.length === 146, '大量历史记录归入原始日期');
assert(bulk.plans === 1 && bulk.periods === 1 && bulk.data.checkInRecords[0].entries.length === 2, '首页传送包含配额计划和完成明细');
assert(mergeBatch(bulk.data, snapshot).data === bulk.data, '重复接收同一批次不重写数据');
const corrupted = JSON.parse(snapshot);
corrupted.future.push({id:'bad-last',text:'',dueDate:'bad'});
let rejected = false;
try { mergeBatch(receiver, JSON.stringify(corrupted)); } catch { rejected = true; }
assert(rejected && !receiver.history.length && !receiver.checkIns.length, '批次末尾无效时原数据完整保留');
sender.settings.shareCheckInProgress = false;
const templates = mergeBatch(rulesOnly, batchSnapshot(sender)).data;
assert(templates.checkIns.length === 1 && !templates.checkInRecords.length && templates.history[0].tasks.length === 146, '仅传规则时保留普通日程历史并省略打卡明细');

assert(batchSnapshot(sender) === snapshot && mergeBatch(fresh(), batchSnapshot(sender)).periods === 1,
  '发送端关闭开关仍发送完整配额明细，接收端独立决定是否接续');
const legacyTemplate = decodeTransfer(planLink);
legacyTemplate.kind = 'template'; legacyTemplate.records = undefined;
assert(!task(importTransfer(fresh(), legacyTemplate), transferDate).completed, '旧版只给规则时接收端正常新建计划');
const rulesBatch = mergeBatch(rulesOnly, batchSnapshot(shareSource)).data;
assert(!task(rulesBatch, transferDate) && !task(rulesBatch, rulesOnly.currentDate).completed &&
  !record(rulesBatch, transferDate), '批量接收关闭开关时忽略源端周期卡片、完成记录并生成本机首期');

const archivePhone = shareSource.clone();
archivePhone.settings.sendScheduleHistory = true;
const finishedLesson = archivePhone.todayTasks.pop();
archivePhone.history = [Object.assign(new HistoryEntry(), {date: transferDate, tasks: [finishedLesson]})];
const archiveTablet = archivePhone.clone();
archiveTablet.settings.shareCheckInProgress = true;
archiveTablet.history = [];
const replay = batchSnapshot(archivePhone);
const restoredHistory = mergeBatch(archiveTablet, replay);
assert(restoredHistory.tasks === 1 && restoredHistory.periods === 0 &&
  restoredHistory.data.history[0].date === archivePhone.history[0].date &&
  restoredHistory.data.history[0].tasks[0].id === archivePhone.history[0].tasks[0].id,
  '接收端已有完成周期但缺归档卡片时按原日期补回');
assert(mergeBatch(restoredHistory.data, replay).data === restoredHistory.data, '补回归档后重复接收不重复计数');
record(archiveTablet, transferDate).status = 'ready';
assert(!mergeBatch(archiveTablet, replay).data.history.length, '接收端已撤销的周期不因归档重传而重新完成');

// 接收端曾收到过计划，只剩时间线快照；首页重传应补齐实际存在于发送端的延期卡片。
const lessonKey = '2026-08-24';
const lessonToday = '2026-08-27';
const phone = next(save(fresh(), item({ name: '数学第20节', autoIncrement: true, step: 1 })), lessonToday);
const phonePayload = batchSnapshot(phone);
const tablet = phone.clone();
tablet.todayTasks = tablet.todayTasks.filter(t => t.checkInKey !== lessonKey);
record(tablet, lessonKey).progress = 35;
const repaired = mergeBatch(tablet, phonePayload);
const recovered = task(repaired.data, lessonKey);
assert(repaired.tasks === 1 && recovered?.text === '数学第20节' && recovered.progress === 35 &&
  taskDelayText(recovered, lessonToday, lessonToday) === '延期 3 天', '同周期已有记录但缺少日程时，重传恢复原日期和接收端进度');
assert(mergeBatch(repaired.data, phonePayload).data === repaired.data, '修复后再次投送不产生重复日程');
for (const state of ['detached', 'completed', 'ended', 'paused']) {
  const protectedData = tablet.clone();
  const period = record(protectedData, lessonKey);
  if (state === 'detached') period.taskDetached = true;
  if (state === 'completed') period.status = 'completed';
  if (state === 'ended') protectedData.checkIns[0].endedDate = lessonToday;
  if (state === 'paused') protectedData.checkIns[0].pauses.push({ from: lessonKey, to: lessonToday });
  assert(!task(mergeBatch(protectedData, phonePayload).data, lessonKey), '重复接收尊重本地状态 ' + state);
}

const { encodeBackup, decodeBackup } = load('LocalBackup');
const backupSource = sender.clone();
backupSource.settings.sendScheduleHistory = false;
backupSource.groups.push('阅读');
const restoredBackup = decodeBackup(encodeBackup(backupSource));
const duplicateBackup = backupSource.clone();
duplicateBackup.todayTasks.push(duplicateBackup.futureTasks[0].clone());
const badDateBackup = backupSource.clone();
badDateBackup.futureTasks[0].dueDate = '2026-02-31';
for (const invalidBackup of [duplicateBackup, badDateBackup]) {
  let rejected = false;
  try { decodeBackup(encodeBackup(invalidBackup)); } catch { rejected = true; }
  assert(rejected, '恢复前拒绝跨区重复日程 ID 或不存在的截止日期');
}
assert(restoredBackup.history[0].tasks.length === 146 && restoredBackup.checkInRecords[0].entries.length === 2 &&
  restoredBackup.groups.includes('阅读') && !restoredBackup.settings.shareCheckInProgress &&
  restoredBackup.futureTasks[0].id === 'bulk-future', '文件备份可还原完整历史、次数明细、分组、未来日程和偏好，不受投送开关影响');
assert(decodeBackup(encodeBackup(repaired.data)).todayTasks.some(t => t.checkInKey === lessonKey && t.progress === 35),
  '文件恢复保留延期卡片的周期标识和进度');
for (const invalid of ['截断文件', '{}', '{"format":"planerharmony-backup","version":2}', JSON.stringify({
  format:'planerharmony-backup',version:1,data:{...backupSource,history:[{date:transferDate,tasks:[{}]}]}
})]) {
  let failed = false;
  try { decodeBackup(invalid); } catch { failed = true; }
  assert(failed, '损坏、版本不支持或日程字段缺失时拒绝导入');
}

// 暂停首日和恢复日分别覆盖日、周、月节律及单值/区间。
for (const schedule of [{ frequency:'daily' },{frequency:'weekly',weekdays:[1,2,3,6,0]},
  {frequency:'monthly',monthDays:[28,29,30,1,2]}]) {
  for (const ranges of [false,true]) {
    for (const done of [false,true]) {
      const config = item({...schedule,startDate:'2026-11-28',autoIncrement:true,
        name:ranges?'单词01-10':'英语词根第28节',step:ranges?10:1});
      let d = save(fresh(config.startDate),config);
      d = next(d,'2026-11-29');
      d = run(d,'CHECKIN_COMPLETE',{id:'word'});
      d = next(d,'2026-11-30');
      if (done) d = run(d,'CHECKIN_COMPLETE',{id:'word'});
      const held = record(d,'2026-11-30').name;
      const expected = done ? nextCheckInName(d.checkIns[0]) : held;
      d = run(d,'CHECKIN_PAUSE',{id:'word'});
      const same = run(d,'CHECKIN_RESUME',{id:'word'});
      assert(task(same,'2026-11-30').text === held && task(same,'2026-11-30').completed === done,'同日恢复保留原周期');
      d = run(next(normalizeData(JSON.parse(JSON.stringify(d))),'2026-12-01'),'CHECKIN_RESUME',{id:'word'});
      const timeline = checkInTimeline(d,'word');
      assert(timeline[0].name === expected && task(d,'2026-12-01').text === expected &&
        timeline.some(r=>r.key==='2026-11-30')===done,'跨月恢复仅消耗已完成暂停期的编号');
      const future = checkInFutureTimeline(d,'word',1)[0];
      assert(future.name === nextCheckInName(d.checkIns[0]) && future.name === previewCheckInRecord(d,'word',future.key).name,
        '下一期预览与时间线一致');
      if (!done) {
        const old = d.clone();
        const stale = nextCheckInName(old.checkIns[0]);
        old.checkIns[0].name = stale; old.checkIns[0].pauses[0].resumeNumberChecked = false;
        record(old,'2026-12-01').name = stale; task(old,'2026-12-01').text = stale;
        const fixedState = normalizeData(JSON.parse(JSON.stringify(old)));
        assert(fixedState.checkIns[0].name === expected && task(fixedState,'2026-12-01').text === expected &&
          JSON.stringify(normalizeData(fixedState)) === JSON.stringify(fixedState),'旧版已错位待办修复一次，重启稳定');
      }
    }
  }
}
let booked = save(fresh(),item({name:'课程第1节',autoIncrement:true,step:1}));
booked = run(booked,'CHECKIN_ADVANCE',{id:'word', key:'2026-08-28'});
booked = run(booked,'CHECKIN_PAUSE',{id:'word'});
booked = run(next(booked,'2026-08-26'),'CHECKIN_RESUME',{id:'word'});
assert(task(booked,'2026-08-26').text==='课程第1节' && previewCheckInRecord(booked,'word','2026-08-29').name==='课程第6节',
  '未来已提前完成的第5节占用其编号，恢复时不改提前快照');
assert(task(next(next(booked,'2026-08-28'),'2026-08-29'),'2026-08-29').text === '课程第6节','提前快照到期后实生成与预览一致');
let rest = save(fresh(),item({frequency:'weekly',weekdays:[1],name:'课程第1节',step:1,autoIncrement:true}));
rest = run(next(run(rest,'CHECKIN_PAUSE',{id:'word'}),'2026-08-26'),'CHECKIN_RESUME',{id:'word'});
assert(!task(rest,'2026-08-26') && task(next(rest,'2026-08-31'),'2026-08-31').text==='课程第1节',
  '休息日恢复时等到下个有效日才发回编号');

// 独立逐日枚举，不使用引擎的日期判定或编号推算作为期望值。
console.log('暂停、改期、恢复与重启组合回归');
{
  const act = (d, type, key = '') => run(d, 'CHECKIN_' + type, { id: 'word', key });
  const edit = (d, patch) => save(d, Object.assign(d.checkIns[0].clone(), patch));
  const reload = d => run(normalizeData(JSON.parse(JSON.stringify(d))), 'CHECKIN_SYNC');
  const day = n => new Date(Date.UTC(2028, 0, 31 + n)).toISOString().slice(0, 10);
  const plans = [
    {frequency:'daily'}, {frequency:'weekly', weekdays:[1,3,6]}, {frequency:'weekly', weekdays:[5]},
    {frequency:'monthly', monthDays:[1,15,29,31]}, {frequency:'monthly', monthDays:[31]}
  ];
  const due = (rule, n) => {
    const date = new Date(day(n));
    return rule.frequency === 'daily' || (rule.frequency === 'weekly'
      ? rule.weekdays.includes(date.getUTCDay()) : rule.monthDays.includes(date.getUTCDate()));
  };
  const start = (patch = {}, progress) => save(fresh(day(0)), item({ startDate:day(0), name:'课01', step:1, autoIncrement:true, ...patch }), progress);
  let cases = 0;
  for (const before of plans.filter(rule => due(rule, 0))) for (const after of plans)
  for (const done of [false,true]) for (const resume of [0,1,4,29])
  for (const editAt of new Set([0,Math.floor(resume/2)])) for (const first of [-2,0,3,33]) {
    const rule = { ...after, startDate:day(first) };
    const range = cases++ % 2 === 0;
    const name = n => range ? '页' + (10*n+1) + '-' + (10*n+10) : '课' + String(1+n).padStart(2,'0');
    let d = start({ ...before, name:name(0), step:range?10:1 }, 45);
    if (done) d = act(d, 'COMPLETE');
    d = act(d, 'PAUSE');
    if (editAt) d = next(d,day(editAt));
    d = reload(edit(d,rule));
    if (resume > editAt) d = next(d,day(resume));
    d = reload(act(d, 'RESUME'));
    const expected = [];
    for (let n = Math.max(resume,first,done ? 1 : 0); expected.length < 3; n++) {
      if (due(rule,n)) expected.push([day(n),name(expected.length + Number(done))]);
    }
    const rows = checkInTimeline(d,'word').reverse().concat(checkInFutureTimeline(d,'word',4));
    const wanted = (done ? [[day(0),name(0)]] : []).concat(expected);
    const same = (a,b) => JSON.stringify(a) === JSON.stringify(b);
    const verify = (ok,where) => {
      if (!ok) throw new Error(JSON.stringify({before,after,done,resume,editAt,first,where,wanted,actual:rows.map(r=>[r.key,r.name])}));
    };
    verify(same(rows.slice(0,wanted.length).map(r=>[r.key,r.name]),wanted),'timeline');
    verify(checkInStats(d,'word').total === wanted.filter(([key])=>key<=day(resume)).length,'stats');
    verify(d.todayTasks.length === Number(wanted.some(([key])=>key===day(resume))),'today');
    if (!done && !resume && wanted[0][0] === day(0)) verify(task(d,day(0)).progress === 45,'progress');
    for (const [key,text] of expected) {
      verify(previewCheckInRecord(d,'word',key)?.name===text,'preview');
      if (key > d.lastRolloverDate) d = next(d,key);
      d = reload(d);
      verify(task(d,key)?.text === text && d.todayTasks.filter(t=>t.checkInKey===key).length===1,'materialize');
    }
  }
  assert(cases > 800, cases + ' 组暂停改期组合：时间线、统计、预览与重启后连续三期实生成一致');
  let moved = edit(act(start(),'COMPLETE'),{frequency:'monthly',monthDays:[15]});
  assert(previewCheckInRecord(moved,'word','2028-02-15').name==='课02','已完成后改月频，开始日与首个命中日不同仍续号');
  moved = act(moved,'UNDO');
  assert(!record(moved,day(0)) && !task(moved,day(0)) && checkInFutureTimeline(moved,'word',1)[0].name==='课01',
    '已被调出节律的当天撤销，释放原编号并移除无效待办');
  let held = act(act(start(),'COMPLETE'),'PAUSE');
  held = run(held,'TOGGLE_TODAY',{id:task(held,day(0)).id});
  assert(!held.todayTasks.length && !checkInTimeline(held,'word').length,'日程或卡片撤销已暂停的完成项后，收回当天待办');
  held = act(next(reload(held),day(1)),'RESUME');
  assert(held.todayTasks.length===1 && task(held,day(1)).text==='课01' &&
    !!error(held,'CHECKIN_BACKFILL',{id:'word',key:day(0)}),'暂停当天被收回的记录不再接受补卡，次日仅一个待办');
  const pausedProgress = act(start({},30),'PAUSE');
  const finished = act(save(pausedProgress,pausedProgress.checkIns[0],100),'RESUME');
  assert(finished.todayTasks.length===1 && task(finished,day(0)).completed,'暂停中改进度为100%，同日恢复可见已完成日程');
  let reset = next(act(act(start(),'COMPLETE'),'PAUSE'),day(1));
  reset = edit(reset,{name:'课00',frequency:'weekly',weekdays:[3]});
  reset = act(next(reload(reset),day(2)),'RESUME');
  assert(task(reset,day(2)).text==='课00','暂停期间手改小编号，恢复时不能被旧完成记录覆盖');
  let early = act(start(),'ADVANCE',day(2));
  early = edit(next(act(early,'PAUSE'),day(3)),{frequency:'weekly',weekdays:[5]});
  early = act(reload(early),'RESUME');
  assert(checkInFutureTimeline(early,'word',1)[0].name==='课04' && task(next(early,day(4)),day(4)).text==='课04',
    '提前完成第3节后暂停并改为每周五，第一个有效日从第4节开始');
  const flexible = edit(act(start(),'ADVANCE',day(4)),{frequency:'weekly',weekdays:[1]});
  assert(checkInFutureTimeline(flexible,'word',2)[1].name==='课06' &&
    !previewCheckInRecord(act(flexible,'UNDO',day(4)),'word',day(4)), '改稀后保留提前快照，撤销后不留无效未来待办');
  let dense = edit(act(start({frequency:'weekly',weekdays:[1]}),'ADVANCE',day(7)),{frequency:'daily'});
  const jumped = next(dense,day(8));
  const projected = checkInFutureTimeline(dense,'word',8).map(r=>r.name);
  const actual = [];
  for(let i=1;i<=8;i++) { dense = reload(next(dense,day(i))); actual.push(task(dense,day(i)).text); }
  assert(actual.join() === '课03,课04,课05,课06,课07,课08,课02,课09' && projected.join()===actual.join() &&
    task(jumped,day(8)).text==='课09','周频改每天，提前完成编号不重复，逐日、一次跨日和预览一致');
  const quota = {frequency:'weekly',quota:3,carryOver:true};
  let q = act(act(start(quota),'QUOTA_ADD'),'PAUSE');
  assert(!!error(q,'CHECKIN_QUOTA_REMOVE',{id:'word'}),'暂停时不能通过次数减号回退进度');
  q = act(next(reload(q),day(14)),'RESUME');
  assert(quotaStatus(q,q.checkIns[0]).target===5 && checkInQuotaTimeline(q,'word')[0].target===5 &&
    checkInQuotaTimeline(q,'word').length===2,'周一完成一次后暂停，整周暂停不加目标，恢复时详情与时间线均含两次欠账');
  let later = edit(start(quota),{startDate:day(3)});
  assert(!quotaStatus(later,later.checkIns[0]).active && !checkInQuotaTimeline(later,'word').length &&
    !!error(later,'CHECKIN_QUOTA_ADD',{id:'word'}),'开始日期推迟到本周四，周一不能提前计次或记欠账');
  later = act(next(later,day(3)),'QUOTA_ADD');
  later = edit(next(later,day(5)),{quota:5});
  later = next(reload(later),day(7));
  assert(quotaStatus(later,later.checkIns[0]).target===9 && checkInQuotaTimeline(later,'word')[1].base===5 &&
    checkInQuotaStats(later,'word',day(2)).total===0,'窗口内改次数按最后生效的目标结转，历史截止日期不读未来完成');
  let converted = edit(act(start(),'COMPLETE'),quota);
  const snapshot = JSON.stringify(record(converted,day(0)));
  converted = reload(act(converted,'QUOTA_ADD'));
  assert(task(converted,day(0)).text==='课01' && record(converted,day(0)).entries[0].name==='课02',
    '同一天固定转配额，重启仍区分固定快照与次数明细');
  converted = reload(act(converted,'QUOTA_REMOVE'));
  assert(JSON.stringify(record(converted,day(0)))===snapshot && task(converted,day(0)).completed,
    '撤销最后一次配额不会删除同日固定完成记录');
  const qpause = next(act(start(),'PAUSE'),day(1));
  const resumed = act(edit(qpause,quota),'RESUME');
  assert(resumed.checkIns[0].name==='课01' && !resumed.todayTasks.length,'未完成后暂停，跨日切到配额不多耗用一期');
  let toggled = edit(act(start(quota),'QUOTA_ADD'),{frequency:'daily',quota:0});
  assert(task(next(toggled,day(1)),day(1)).text==='课02' && !!error(toggled,'CHECKIN_UNDO',{id:'word'}),
    '配额改为固定后从下一编号继续，固定撤销不能破坏次数明细');
  let switched = edit(next(act(start(quota),'QUOTA_ADD'),day(2)),{frequency:'monthly',quota:5});
  switched = edit(next(act(switched,'QUOTA_ADD'),day(3)),quota);
  switched = next(switched,day(7));
  assert(quotaStatus(switched,switched.checkIns[0]).target===6 && checkInQuotaTimeline(switched,'word')[1].entries.length===0,
    '周月互转后新系列从切换日开始，时间线不混入同周旧系列的记录');
  assert(!!error(act(start(),'END'),'CHECKIN_RESUME',{id:'word'}),'普通恢复不能绕过历史打卡的恢复操作');

  console.log('打卡改期、撤销、跨模式及传送回归');
  const names = (d, n=3) => checkInFutureTimeline(d,'word',n).map(r=>r.name).join(',');
  const progressAt = (d,key,progress,patch={}) => run(d,'CHECKIN_SAVE',
    {checkIn:Object.assign(d.checkIns[0].clone(),patch),progress,key});
  const weekly = {frequency:'weekly',weekdays:[1,3,6]};
  const daily = {frequency:'daily',quota:0};
  const plain = act(start({...quota,name:'游泳',autoIncrement:false}),'QUOTA_ADD');
  const renamed = edit(plain,{name:'游泳第1次',autoIncrement:true});
  const denied = act(renamed,'QUOTA_REMOVE');
  assert(!!error(renamed,'CHECKIN_QUOTA_REMOVE',{id:'word'}) && record(denied,day(0)).count===1 &&
    decodeBackup(encodeBackup(reload(denied))).checkIns[0].name==='游泳第1次','改名并打开递增后，无法验证的次数撤销不改变数据，重启及备份可读');
  const legacy = plain.clone();
  legacy.checkIns[0].autoIncrement = true;
  const repairedQuota = decodeBackup(encodeBackup(legacy));
  assert(repairedQuota.checkIns.length===1 && !repairedQuota.checkIns[0].autoIncrement && record(repairedQuota,day(0)).count===1,
    '旧版纯文字配额误开自动递增时保留原计划和次数，按手动命名恢复');
  for (const value of [0,50,100]) {
    const moved = reload(progressAt(start(),day(2),value,{startDate:day(2)}));
    const arrived = task(next(moved,day(2)),day(2));
    assert(!moved.todayTasks.length && record(moved,day(2)).progress===value && arrived.progress===value &&
      arrived.completed===(value===100),'指定新首期保存进度，到期准确接入日程 '+value+'%');
  }
  const pausedDone = act(act(start(),'COMPLETE'),'PAUSE');
  const reopened = reload(act(act(next(pausedDone,day(1)),'RESUME'),'UNDO',day(0)));
  assert(task(reopened,day(0)) && checkInTimeline(reopened,'word').length===2 &&
    task(reload(act(reopened,'BACKFILL',day(0))),day(0)).completed,'跨日恢复后撤销暂停首日的完成，重新列为延期且仍可补卡');
  const midnight = reload(progressAt(next(act(start(),'COMPLETE'),day(1)),day(0),30));
  assert(task(midnight,day(0))?.progress===30 && !midnight.history.length,'跨午夜降低指定进度，已归档日程回到延期列表');
  const changed = progressAt(edit(act(start(),'COMPLETE'),{startDate:day(2)}),day(0),40);
  assert(!record(changed,day(0)) && !changed.todayTasks.length && names(changed,1)==='课01','新规则已移除今天，降低进度与直接撤销同样释放编号');
  const movedEarlier = reload(act(edit(act(start({startDate:day(30)}),'PAUSE'),{startDate:day(2)}),'RESUME'));
  assert(names(movedEarlier)==='课01,课02,课03' && previewCheckInRecord(movedEarlier,'word',day(3)).name==='课02' &&
    task(next(movedEarlier,day(3)),day(3)).text==='课02','未开始的计划在暂停中提前开始日期，时间线、日历与跳日生成一致');
  const together = progressAt(act(start(),'PAUSE'),day(0),100,weekly);
  assert(task(next(act(next(reload(together),day(1)),'RESUME'),day(2)),day(2)).text==='课02',
    '暂停中同时调整频率并设为100%，跨日后从下一编号继续');
  const retyped = act(reload(progressAt(pausedDone,day(0),40,{name:'课99'})),'RESUME');
  assert(task(retyped,day(0)).text==='课99' && names(retyped,1)==='课100','暂停中改名并降低进度，同日恢复采用新名称');
  const twoEdits = act(act(edit(pausedDone,{name:'阅读01'}),'UNDO'),'RESUME');
  assert(task(twoEdits,day(0)).text==='阅读01' && names(twoEdits,1)==='阅读02','分两次改前缀与撤销也不会还原旧名称');
  const advanceThenEdit = edit(act(start(),'ADVANCE',day(2)),weekly);
  const unbooked = reload(act(advanceThenEdit,'UNDO',day(2)));
  const pausedUndo = act(act(act(advanceThenEdit,'PAUSE'),'UNDO',day(2)),'RESUME');
  assert(names(unbooked)==='课02,课03,课04' && names(pausedUndo)===names(unbooked) &&
    task(next(unbooked,day(5)),day(5)).text==='课03','调频后撤销提前完成，含暂停时撤销，按新规则刷新后续快照');
  const postponed = reload(edit(act(start(),'ADVANCE',day(1)),{startDate:day(2)}));
  assert(names(postponed)==='课02,课03,课04' && task(next(postponed,day(3)),day(3)).text==='课04',
    '推迟开始日不重复占用新开始日前已经提前完成的编号');
  const ending = act(act(act(start(),'ADVANCE',day(3)),'UNDO',day(3)),'END');
  const afterEnd = act(next(ending,day(2)),'RESTORE');
  assert(names(afterEnd)==='课03,课04,课05','结束后恢复重新计算已撤销的未来快照');
  const arrivedEarly = act(next(act(act(start(),'ADVANCE',day(1)),'PAUSE'),day(1)),'RESUME');
  assert(arrivedEarly.checkIns[0].name==='课02' && names(act(act(arrivedEarly,'UNDO'),'COMPLETE'),1)==='课03',
    '恢复日恰逢提前完成，撤销再完成不会倒退');
  const heldAside = edit(act(start({},45),'PAUSE'),{frequency:'weekly',weekdays:[2,4]});
  assert(task(act(reload(edit(heldAside,daily)),'RESUME'),day(0)).progress===45 &&
    task(act(next(heldAside,day(1)),'RESUME'),day(1)).progress===null,'暂停中改出再改回原周期保留45%，跨日新周期不沿用百分比');
  assert(!checkInTimeline(act(act(heldAside,'END'),'RESTORE'),'word').length,'暂停改期后直接结束再恢复，不留下规则外的待办');
  const booked = act(act(edit(act(start(),'ADVANCE',day(1)),quota),'QUOTA_ADD'),'QUOTA_ADD');
  assert(record(booked,day(0)).entries.map(e=>e.name).join(',')==='课01,课03' && task(next(booked,day(1)),day(1)).text==='课02' &&
    act(booked,'QUOTA_REMOVE').checkIns[0].name==='课03','按次数递增和减号均避开固定计划已提前完成的编号');
  const asFixed = reload(edit(act(act(start(quota),'QUOTA_ADD'),'QUOTA_ADD'),daily));
  const fixedStats = checkInStats(asFixed,'word');
  assert(fixedStats.completed===2 && fixedStats.total===3 && fixedStats.currentStreak===0 &&
    checkInEditableRecord(asFixed,asFixed.checkIns[0]).key===day(1),'次数转固定保留累计和原目标，次数明细不充当固定日完成');
  const both = edit(act(edit(act(start(),'COMPLETE'),quota),'QUOTA_ADD'),daily);
  const backToQuota = reload(edit(both,quota));
  assert(checkInStats(both,'word').completed===2 && checkInStats(backToQuota,'word').completed===2 &&
    checkInStats(backToQuota).total===4 && quotaStatus(backToQuota,backToQuota.checkIns[0]).completed===1,
    '同日多次切换固定和次数，累计包含两种完成，固定完成不抵扣次数目标');
  let acrossModes = edit(next(act(start(quota),'QUOTA_ADD'),day(1)),daily);
  acrossModes = edit(next(act(acrossModes,'COMPLETE'),day(3)),quota);
  assert(checkInStats(acrossModes,'word').completed===2 && checkInStats(acrossModes,'word',day(0)).completed===1 &&
    !quotaStatus(acrossModes,acrossModes.checkIns[0]).completed && !checkInStats(acrossModes,'word').currentStreak,
    '恢复次数计划累计保留历史，当前窗口独立结算，固定日不计入达标窗口');
  const mixedUndo = reload(act(act(act(both,'UNDO'),'PAUSE'),'RESUME'));
  assert(record(mixedUndo,day(0)).count===1 && task(mixedUndo,day(0)).text==='课01' && names(mixedUndo,1)==='课03',
    '混合记录只撤销固定部分，暂停恢复不退回已完成的次数编号');
  const restartQuota = reload(act(next(act(act(start(quota),'QUOTA_ADD'),'END'),day(14)),'RESTORE'));
  assert(quotaStatus(restartQuota,restartQuota.checkIns[0]).target===3 && checkInQuotaStats(restartQuota,'word').completed===1,
    '跨期恢复已结束计划保留历史，不再顺延结束时的欠账');
  const overflow = act(start({...quota,name:'课9007199254740990'}),'QUOTA_ADD');
  assert(!!error(overflow,'CHECKIN_QUOTA_ADD',{id:'word'}) && record(act(overflow,'QUOTA_ADD'),day(0)).count===1,
    '下次编号将超过安全整数时拒绝继续加次');
  const debt = act(act(act(next(start(quota),day(7)),'QUOTA_ADD'),'QUOTA_ADD'),'QUOTA_ADD');
  assert(!quotaStatus(debt,debt.checkIns[0]).met && !checkInQuotaStats(debt,'word').longestStreak,'顺延后完成基础次数未补齐欠账，不计入连续达标');
  for (const source of [act(next(start(),day(1)),'PAUSE'),act(next(act(next(start(),day(1)),'END'),day(2)),'RESTORE'),
    edit(act(start(),'COMPLETE'),quota)]) {
    const received = reload(receive(fresh(source.lastRolloverDate),sharePlan(source,'word')));
    const keys = d => d.todayTasks.map(t=>[t.checkInKey,t.text,t.completed].join('/')).sort().join(',');
    assert(keys(received)===keys(source),'单条传送保留真实在列任务，避免重建已移除待办 '+keys(source));
  }
  const remote = batchSnapshot(next(next(next(start(),day(1)),day(2)),day(3)));
  let completedRemote = start();
  for (const n of [1,2,3]) completedRemote = act(next(completedRemote,day(n)),'COMPLETE');
  for (const type of ['PAUSE','END']) {
    const local = reload(mergeBatch(next(act(start(),type),day(3)),remote).data);
    assert(!local.todayTasks.length && !record(local,day(1)) && !record(local,day(2)),'本机停用期间不导入对端额外生成的待办 '+type);
    const withCompleted = reload(mergeBatch(next(act(start(),type),day(4)),batchSnapshot(completedRemote)).data);
    const resumedRemote = act(withCompleted,type==='PAUSE'?'RESUME':'RESTORE');
    assert(task(resumedRemote,day(4)).text==='课05' && record(resumedRemote,day(3)).name==='课04' &&
      (type==='PAUSE' || previewCheckInRestore(withCompleted,'word').name==='课05'),
      '停用期间对端已经完成的编号受保护，恢复预告和生成均接续新进度 '+type);
  }
  const receivedQuota = reload(mergeBatch(next(start(quota),day(1)),batchSnapshot(act(next(start(quota),day(1)),'QUOTA_ADD'))).data);
  assert(receivedQuota.checkIns[0].name==='课02' && record(act(receivedQuota,'QUOTA_ADD'),day(1)).entries[1].name==='课02',
    '批量合并完成明细后对齐本机下次编号');
  const olderAnchor = movedEarlier.clone();
  olderAnchor.checkIns[0].nameAnchorDate=day(30);
  assert(task(next(reload(olderAnchor),day(3)),day(3)).text==='课02','旧数据仍指向暂停前更晚的起点时，加载后以实际开始日为准');
  const olderReady = unbooked.clone();
  Object.assign(record(olderReady,day(2)),{name:'课03',rangeStart:3,rangeEnd:3,progress:40});
  const recovered = reload(olderReady);
  assert(names(recovered)==='课02,课03,课04' && record(recovered,day(2)).progress===40 &&
    JSON.stringify(recovered)===JSON.stringify(reload(recovered)),'修正旧版重号的未来待办，保留进度且重复加载结果相同');
  const manualReset = edit(act(start(),'ADVANCE',day(1)),{startDate:day(2),name:'课00'});
  assert(names(manualReset)===names(reload(manualReset)) && task(next(reload(manualReset),day(2)),day(2)).text==='课00',
    '手动重设数字与开始日，加载时不把手动起点误当作旧数据');
  const arrivedOld = arrivedEarly.clone();
  Object.assign(arrivedOld.checkIns[0],{name:'课01',rangeStart:1,rangeEnd:1,rangeUpdatedFor:'',nameAnchorDate:day(0)});
  assert(names(act(act(reload(arrivedOld),'UNDO'),'COMPLETE'),1)==='课03','旧版恢复日错过提前快照，重启后撤销重完不会退号');
  const roundTrip = edit(booked,daily);
  assert(task(next(next(roundTrip,day(1)),day(2)),day(2)).text==='课04' && task(next(roundTrip,day(2)),day(2)).text==='课04',
    '切回固定后提前快照到期，逐日打开和跳日均不额外消耗下次编号');
  const pastBooked = edit(next(act(act(edit(act(start(),'ADVANCE',day(4)),quota),'QUOTA_ADD'),'QUOTA_ADD'),day(8)),daily);
  assert(names(pastBooked)==='课04,课06,课07','在次数模式到期的课05继续占号，不补算次数期间的日程');
  const textPlan = edit(act(start({name:'慢跑',autoIncrement:false}),'ADVANCE',day(2)),{name:'周末跑'});
  const textResumed = act(next(act(act(textPlan,'PAUSE'),'UNDO',day(2)),day(1)),'RESUME');
  assert(names(textResumed,1)==='周末跑','手动命名计划在暂停中撤销未来快照，跨日恢复也使用新名称');
}

// 清单上的配额、旧字段及接收边界需要穿过真实序列化入口。
{
  const { quotaTodayCount, recommendedRange } = load('CheckInEngine');
  const plan = quotaReceived.checkIns[0];
  assert(quotaTodayCount(quotaReceived,plan) === 2 && !quotaTodayCount(quotaReceived,plan,'2026-08-25') &&
    !quotaTodayCount(quotaSource,plan,'2026-08-23'), '列表计数只显示当前系列且不预支未来');
  const empty = save(fresh(),item({frequency:'monthly',quota:4}));
  assert(!quotaTodayCount(empty,empty.checkIns[0]) && !previewCheckInRecord(empty,'word',transferDate) &&
    previewCheckInRecord(quotaReceived,plan.id,transferDate).count === 2, '空配额日不制造周期，已有次数按快照显示');
  for (const type of ['CHECKIN_COMPLETE','CHECKIN_GENERATE','CHECKIN_UNDO','CHECKIN_BACKFILL','CHECKIN_ADVANCE']) {
    assert(error(empty,type,{id:'word'}).includes('+1'), '配额模式拒绝固定周期动作 ' + type);
  }
  const grouped = save(shareSource, item({frequency:'weekly',quota:3,group:'学习'}));
  assert(grouped.todayTasks[0].group === '学习' && record(grouped,transferDate).group === '学习',
    '保留当日完成记录切换为配额后改组，同步当期快照和完成日程');
  assert(recommendedRange(item({autoIncrement:true})).start === 289 &&
    recommendedRange(item({autoIncrement:true,rangeUpdatedFor:transferDate})).start === 299,
    '旧版未指定日期的递增预览区分已生成和未生成');
  const orphaned = fresh();
  orphaned.checkInRecords.push(Object.assign(new CheckInRecord(), {itemId:'old-a',key:transferDate,status:'completed'}),
    Object.assign(new CheckInRecord(), {itemId:'old-b',key:transferDate,status:'ready'}));
  assert(checkInStats(orphaned).completed === 1 && checkInStats(orphaned).total === 2,
    '旧版孤立快照保留既有统计口径');
}
{
  const { transferPrefix } = load('GestureTransfer');
  const pack = payload => transferPrefix + encodeURIComponent(JSON.stringify(payload));
  const original = JSON.parse(decodeURIComponent(planLink.slice(transferPrefix.length)));
  const old = {...original,activeKeys:undefined,plan:{...original.plan,group:'阅读'}};
  const legacy = receive(fresh(),pack(old));
  assert(legacy.groups.includes('阅读') && legacy.todayTasks[0].completed, '旧链接未附在列键时恢复当天已完成日程和分组');
  assert(!receive(fresh('2026-08-25'),pack(old)).todayTasks.some(t=>t.checkInKey===transferDate),
    '旧链接不把昨天的完成项重建为今日待办');
  const template = receive(fresh(),pack({...old,kind:'template',plan:{...old.plan,startDate:'2026-08-27'}}));
  assert(template.checkIns[0].startDate === '2026-08-27' && !template.todayTasks.length, '只收规则仍保留将来的开始日');
  const reject = (fn, why) => {
    let caught = false;
    try { fn(); } catch { caught = true; }
    assert(caught,why);
  };
  for (const invalid of [{...original,kind:'unknown'}, {...original,records:undefined}, {...original,activeKeys:['bad']},
    {...original,plan:{...original.plan,endedDate:transferDate}}, {kind:'task',task:{...transferTask,dueDate:'2026-02-30'},section:'today'}]) {
    reject(()=>decodeTransfer(pack(invalid)),'非法计划、周期或日历字段拒绝接收');
  }
  reject(()=>sharePlan(fresh(),'missing'),'失效计划不能投送');
  reject(()=>shareSchedule(Object.assign(transferTask.clone(),{text:'字'.repeat(16000)}),'today'),'单条超限时拒绝截断发送');
  reject(()=>batchSnapshot(fresh()),'无可传送项目时拒绝空批次');
  const valid = JSON.parse(batchSnapshot(shareSource));
  for (const invalid of [{},{...valid,plans:[{}]},{...valid,records:[{itemId:'word',key:'2026-02-30'}]},
    {...valid,history:[{date:'无日期',tasks:[]}]},{...valid,today:[{...valid.today[0],checkInKey:'bad'}]}]) {
    const local=fresh();const before=JSON.stringify(local);
    reject(()=>mergeBatch(local,JSON.stringify(invalid)),'非法批次整批拒绝');
    assert(JSON.stringify(local)===before,'拒绝批次不更改本地状态');
  }
  const ended = run(shareSource,'CHECKIN_END',{id:'word'});
  const endedBatch = batchSnapshot(ended);
  const templateOnly = fresh();templateOnly.settings.shareCheckInProgress=false;
  for (const local of [templateOnly,fresh()]) {
    const read = mergeBatch(local,endedBatch).data;
    assert(read.checkIns[0].paused && read.checkIns[0].endedDate === transferDate &&
      !!read.checkInRecords.length === local.settings.shareCheckInProgress,'整批导入已结束计划仍为历史，接续开关决定是否保留周期');
  }
  const later = save(fresh(),item({startDate:'2026-08-27',group:'未来计划'}));
  const imported = mergeBatch(templateOnly,batchSnapshot(later)).data;
  assert(imported.groups.includes('未来计划') && imported.checkIns[0].startDate==='2026-08-27','批量仅收规则保留计划组和将来的起始日');
  reject(()=>decodeBackup(encodeBackup({...backupSource,groups:undefined})),'外部备份缺少分组目录时拒绝替换');
  const duplicate = shareSource.clone();duplicate.todayTasks.push(duplicate.todayTasks[0].clone());
  reject(()=>decodeBackup(encodeBackup(duplicate)),'备份含重复关联日程时拒绝有损还原');
}
// 表单和失效事件必须经过同一校验，拒绝时再次执行 reducer 也不能生成记录。
{
  for (const [patch, field] of [
    [{startDate:'2026-02-29'},'开始日期'], [{frequency:'yearly'},'重复频率'],
    [{frequency:'daily',quota:1},'配额模式'], [{frequency:'weekly',quota:1.5},'整数'],
    [{frequency:'weekly',quota:7},'1 到 6'], [{frequency:'monthly',quota:29},'1 到 28'],
    [{frequency:'weekly',weekdays:[]},'星期'], [{frequency:'weekly',weekdays:[7]},'星期'],
    [{frequency:'monthly',monthDays:[]},'每月日期'], [{frequency:'monthly',monthDays:[32]},'每月日期']
  ]) {
    const candidate = item(patch);
    assert(validateCheckIn(candidate).includes(field) && !save(fresh(),candidate).checkIns.length,
      '无效表单明确指出字段，不能创建计划 ' + field);
  }
  const {validateCheckInRange} = load('CheckInEngine');
  assert(validateCheckInRange(-1,1) && validateCheckInRange(2,1) && !validateCheckInRange(1,1),
    '旧版区间校验区分负数、倒序和单值');
  const regular=save(fresh());
  const done=run(regular,'CHECKIN_COMPLETE',{id:'word'});
  const paused=run(regular,'CHECKIN_PAUSE',{id:'word'});
  const quota=save(fresh(),item({frequency:'weekly',quota:3}));
  const pausedQuota=run(next(quota,'2026-08-25'),'CHECKIN_PAUSE',{id:'word'});
  const missing=regular.clone(); missing.checkInRecords=[]; missing.todayTasks=[];
  for (const [data,type,extra,reason] of [
    [regular,'CHECKIN_SAVE',{},'缺少'], [regular,'CHECKIN_RESUME',{},'进行中'],
    [paused,'CHECKIN_PAUSE',{},'已暂停'], [regular,'CHECKIN_QUOTA_ADD',{},'配额模式'],
    [pausedQuota,'CHECKIN_QUOTA_ADD',{},'暂停'], [quota,'CHECKIN_QUOTA_REMOVE',{key:'2026-08-23'},'今天'],
    [regular,'CHECKIN_BACKFILL',{key:'2026-08-23'},'有效周期'], [regular,'CHECKIN_BACKFILL',{key:transferDate},'过去'],
    [regular,'CHECKIN_COMPLETE',{rangeStart:4},'名称'], [missing,'CHECKIN_COMPLETE',{},'生成日程'],
    [done,'CHECKIN_COMPLETE',{},'已完成'], [regular,'CHECKIN_UNDO',{},'尚未完成']
  ]) {
    const payload={id:'word',...extra}; const before=JSON.stringify(data);
    assert(error(data,type,payload).includes(reason) && JSON.stringify(run(data,type,payload))===before,
      '失效或重复动作拒绝且状态不变 ' + type + ' / ' + reason);
  }
}
console.log(`打卡逻辑：${passed} 项通过。`);
