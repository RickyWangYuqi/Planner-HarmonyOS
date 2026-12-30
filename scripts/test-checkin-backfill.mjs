// 执行真实补卡组件方法、Builder 表达式与回调；不模拟 ArkUI 渲染或设备触摸。
import { createRequire } from 'node:module';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import vm from 'node:vm';

const project = path.dirname(path.dirname(fileURLToPath(import.meta.url)));
const require = createRequire(import.meta.url);
let ts;
for (const location of [process.env.TYPESCRIPT_PATH, 'typescript',
  path.join(project, '../Planer/node_modules/typescript'),
  'D:/Software/DevEco Studio/sdk/default/openharmony/ets/build-tools/ets-loader/node_modules/typescript'].filter(Boolean)) {
  try { ts = require(location); break; } catch { /* 使用本机已有编译器。 */ }
}
if (!ts) throw new Error('请设置 TYPESCRIPT_PATH 指向现有 TypeScript 模块。');
function transpile(source, filename) {
  const result = ts.transpileModule(source, {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 },
    reportDiagnostics: true, fileName: filename
  });
  const errors = (result.diagnostics || []).filter(item => item.category === ts.DiagnosticCategory.Error);
  if (errors.length) throw new Error(errors.map(item => item.messageText).join('\n'));
  return result.outputText;
}
const modules = new Map();
function loadModel(name) {
  if (modules.has(name)) return modules.get(name);
  const filename = path.join(project, 'entry/src/main/ets/model', name + '.ets');
  const module = { exports: {} };
  modules.set(name, module.exports);
  vm.runInThisContext('(function(require,module,exports){' +
    transpile(readFileSync(filename, 'utf8'), filename) + '\n})', { filename })(
    request => loadModel(path.basename(request)), module, module.exports);
  return module.exports;
}
const model = loadModel('PlanerModel');
const checkInModel = loadModel('CheckInModel');
const engine = loadModel('PlanerEngine');
const checkInEngine = loadModel('CheckInEngine');
const { AppAction, AppData } = model;
const { CheckInItem, CheckInRecord, CheckInPause } = checkInModel;
const filename = path.join(project, 'entry/src/main/ets/components/CheckInBackfill.ets');
const source = readFileSync(filename, 'utf8');
function builder(name) {
  const start = source.indexOf('@Builder private ' + name + '(');
  if (start < 0) throw new Error('缺少真实 Builder：' + name);
  const end = source.indexOf('@Builder', start + 1);
  return source.slice(start, end < 0 ? undefined : end);
}
function required(text, regex, label) {
  const found = text.match(regex);
  if (!found) throw new Error('真实组件结构变化：' + label);
  return found[1];
}
function textExpression(name, index) {
  const values = Array.from(builder(name).matchAll(/\bText\((.+)\)\.fontSize\(/g), match => match[1]);
  if (!values[index]) throw new Error('缺少真实文案表达式：' + name);
  return values[index];
}
const calendar = builder('calendarSection');
const todayButton = calendar.slice(calendar.indexOf("Button('回到今天'"), calendar.indexOf('this.monthStep(-1)'));
const todayVisible = required(todayButton, /\.visibility\((this\.canReturnToday\(\)) \? Visibility\.Visible : Visibility\.Hidden\)/, '今天入口显隐');
const todayTap = required(todayButton, /\.onClick\(\(\) => (this\.jumpTo\(this\.today\(\)\))\)/, '回到今天入口');
const agendaTap = required(builder('agendaRow'), /\.onClick\(\(\) => (this\.showAgendaRecord\(record\.key\))\)/, '月记录整行点击');
const returnTap = required(builder('daySection'), /\.onClick\(\(\) => \{ (if \(this\.agendaKey\) this\.onBack\(\);) \}\)/, '返回原记录');
const componentStart = source.indexOf('@Component');
const componentEnd = source.indexOf('  @Builder', componentStart);
const methods = source.slice(componentStart, componentEnd);
const watches = Array.from(methods.matchAll(/@Watch\('([^']+)'\)\s+(?:private\s+)?(\w+)/g),
  match => ({ method: match[1], field: match[2] }));
const touch = required(builder('dateCell'), /\.onTouch\(\(event: TouchEvent\) => \{ ([^}]+) \}\)/, '日历触摸回调');
const click = required(builder('dateCell'), /\.onClick\(\(\) => \{ ([^}]+) \}\)/, '日历点击回调');
const submitClick = required(builder('confirmButton'), /onTap: \(\) => \{ ([^}]+) \}/, '提交回调');
const enabled = required(builder('confirmButton'), /available: (this\.canSubmitSelected\(\))/, '提交可用条件');
const scale = required(builder('dateCell'), /\.scale\(\{ x: (.+), y:/, '日期按压缩放');
const feedbackSource = readFileSync(path.join(project, 'entry/src/main/ets/theme/Appearance.ets'), 'utf8');
const feedback = feedbackSource.slice(feedbackSource.indexOf('export class ButtonFeedback'),
  feedbackSource.indexOf('const controlMaterials:')).replace('export class', 'class');
const classSource = feedback + '\n' + methods
  .replace('@Component', '').replace('export struct CheckInBackfill', 'class CheckInBackfill')
  .replace(/@Watch\('[^']+'\)\s*/g, '').replace(/@(?:Prop|State)\s+/g, '') +
  '\ngetUIContext() { return {getFrameNodeById:id=>this.nodes?.get(id),px2vp:n=>n,animateTo: (options, change) => { this.animations = (this.animations || 0) + 1; change(); if(options.onFinish) options.onFinish(); } }; }\n' +
  'returnVisibleFromView() { return ' + todayVisible + '; }\n' +
  'returnTodayFromView() { ' + todayTap + '; }\n' +
  'agendaTapFromView(record) { ' + agendaTap + '; }\n' +
  'agendaBackFromView() { ' + returnTap + ' }\n' +
  'agendaDateFromView(record) { return ' + textExpression('agendaRow', 0) + '; }\n' +
  'dayFromView(index, calendarMonth) { return ' + textExpression('dateCell', 0) + '; }\n' +
  'statusFromView(index,calendarMonth) { return ' + required(builder('dateCell'),/\+ (this\.statusText\(this\.dateKey\(index, calendarMonth\)\))/, '读屏日期状态') + '; }\n' +
  'monthFromView() { return ' + textExpression('calendarSection', 0) + '; }\n' +
  'selectedNameFromView() { return ' + textExpression('nameSection', 1) + '; }\n' +
  'editableFromView() { return ' + required(builder('nameSection'), /if \((this\.canEditSelected\(\)) &&/, '编辑可用条件') + '; }\n' +
  'enabledFromView() { return ' + enabled + '; }\n' +
  'labelFromView() { return ' + required(builder('confirmButton'), /label: (this\.submitLabel\(\)),/, '提交按钮标题') + '; }\n' +
  'touchFromView(index, calendarMonth, event) { ' + touch + ' }\n' +
  'clickFromView(index, calendarMonth) { ' + click + ' }\n' +
  'submitFromView() { ' + submitClick + ' }\n' +
  'scaleFromView(index, calendarMonth) { return ' + scale + '; }\n' +
  '}\nglobalThis.ComponentClass = CheckInBackfill;';
const TouchType = { Down: 0, Up: 1, Move: 2, Cancel: 3 };
const timers = new Map();
let timerId = 0;
const context = vm.createContext({
  ...model, ...checkInModel, ...engine, ...checkInEngine,
  Palette: class {}, Scroller: class {
    offset(){return {yOffset:this.y || 0};}
    scrollTo(options){this.y=options.yOffset;this.lastScroll=options;}
  }, TouchType, ToggleGuard: class {}, Curve:{EaseOut:1},
  Motion: { quick: () => ({}) }, EditorMaterialRefresh: { request: () => {} },
  setTimeout(fn) { timers.set(++timerId,fn);return timerId; }, clearTimeout(id) {timers.delete(id);}
});
vm.runInContext(transpile(classSource, filename), context, { filename });
function installWatches(instance) {
  for (const binding of watches) {
    let value = instance[binding.field];
    Object.defineProperty(instance, binding.field, {
      get: () => value, set(next) {
        if (Object.is(value, next)) return;
        value = next; instance[binding.method]();
      }
    });
  }
}
function fixture(fields = {}) {
  const data = new AppData();
  data.currentDate = data.lastRolloverDate = '2026-10-27';
  data.checkIns = [Object.assign(new CheckInItem(), {
    id: 'reading', name: '背单词289-298', startDate: '2026-10-01', step: 10, ...fields
  })];
  return data;
}
function record(key, fields = {}) {
  return Object.assign(new CheckInRecord(), {
    itemId: 'reading', key, name: '背单词269-278', status: 'ready', generatedAt: key + 'T08:00:00', ...fields
  });
}
function create(data = fixture(), initialDate = '') {
  const instance = new context.ComponentClass();
  installWatches(instance);
  instance.data = data; instance.itemId = 'reading'; instance.initialDate = initialDate;
  instance.onComplete = (key, name) => {
    instance.calls = (instance.calls || 0) + 1;
    const action = Object.assign(new AppAction('CHECKIN_BACKFILL'), { id: instance.itemId, key, text: name });
    const error = checkInEngine.validateCheckInAction(instance.data, action);
    if (!error) instance.data = engine.reduce(instance.data, action);
    return error;
  };
  instance.onAdvance = key => {
    instance.advanceCalls = (instance.advanceCalls || 0) + 1;
    const action = Object.assign(new AppAction('CHECKIN_ADVANCE'), { id: instance.itemId, key });
    const error = checkInEngine.validateCheckInAction(instance.data, action);
    if (!error) instance.data = engine.reduce(instance.data, action);
    return error;
  };
  instance.onRecord=(action,message)=>{
    const error=checkInEngine.validateCheckInAction(instance.data,action);
    if(!error) {instance.data=engine.reduce(instance.data,action); (instance.actions??=[]).push(action); }
    return error;
  };
  instance.aboutToAppear();
  return instance;
}
function indexOfDay(instance, day) {
  for (let i = 0; i < 42; i++) if (instance.day(i, instance.monthKey()) === day) return i;
  throw new Error('日期不在当前月');
}
let passed = 0;
function assert(condition, message) {
  if (!condition) throw new Error(message);
  passed++; console.log('✓ ' + message);
}
{
  const draft=create();
  assert(draft.selectedDate===draft.today() && !draft.enabledFromView(), '默认定位业务今天，不误提供补卡');
  draft.selectDate('2026-10-23');draft.draftName='跑三公里';
  draft.selectDate('2026-10-24');
  assert(!draft.draftName,'切到另一天不复制旧内容');
  draft.draftName='游泳';draft.selectDate('2026-10-23');
  assert(draft.draftName==='跑三公里','切回原日期恢复当天草稿');
  draft.submitFromView();
  assert(!draft.drafts.has('2026-10-23') && draft.drafts.size===1,'补卡成功只清理本日草稿');
  draft.selectDate('2026-10-24');
  assert(draft.draftName==='游泳','另一日输入仍可继续');
  draft.moveMonth(-1);
  assert(draft.selectedDate.startsWith('2026-09') && !draft.draftName && !draft.enabledFromView() && !draft.error,
    '翻月后不再允许提交上个月的日期');
  draft.moveMonth(1);draft.selectDate('2026-10-24');
  assert(draft.draftName==='游泳' && draft.enabledFromView(), '重新选回原日期，草稿仍可继续提交');
  draft.selectDate('2026-10-28');
  assert(!draft.draftName && draft.labelFromView()==='提前打卡','未来只读内容不受过去草稿污染');
  draft.aboutToDisappear();
  assert(!draft.drafts.size,'离开后清理当次暂存');
}
{
  const startLater = create(fixture({startDate: '2026-11-02'}));
  startLater.nextDate = '2026-11-02';
  assert(!startLater.hasMonthDates && startLater.selectedName().includes('开始') && startLater.canShowNextDate(),
    '当月没有可操作日时说明原因并提供下一期直达入口');
  assert(startLater.statusFromView(indexOfDay(startLater, 28),startLater.monthKey())==='尚未开始' && !startLater.mark('2026-10-28'),
    '非打卡日不重复显示文字，读屏仍能得知原因');
  let restore;
  startLater.onTimelineReturn=callback=>{restore=callback;};
  startLater.scroller.y=118;
  startLater.selectDate('2026-10-28');
  startLater.showNextDate();
  assert(startLater.monthKey()==='2026-11' && startLater.selectedDate==='2026-11-02' && !startLater.advanceCalls &&
    !startLater.canShowNextDate() && startLater.enabledFromView(), '查看下一期只定位日期和预览，不自动打卡');
  startLater.scroller.y=0;
  restore();
  assert(startLater.selectedDate==='2026-10-28' && startLater.monthKey()==='2026-10' && !restore &&
    startLater.scroller.y===118 && startLater.scroller.lastScroll.animation.duration>0,
    '从下次打卡日返回时恢复原月、所选日期和阅读位置，消费一次返回点');
  startLater.showNextDate();
  startLater.returnTodayFromView();
  assert(!restore && !startLater.previewingNext && startLater.selectedDate===startLater.today(),
    '点回到今天回到完整月历，不遗留额外返回层');
  startLater.showNextDate();
  startLater.moveMonth(-1);
  assert(!restore && !startLater.previewingNext,'手动翻月结束预览，不把整段翻月历史压入返回栈');
  startLater.nextDate = '2026-11-01';
  assert(!startLater.canShowNextDate(), '无效的下一期不产生失效入口');
}
{
  const data=fixture({startDate:'2026-12-30',frequency:'weekly',weekdays:[4,5],step:1,autoIncrement:true,name:'英语词根第36节'});
  data.currentDate=data.lastRolloverDate='2026-12-30';
  const monthEnd=create(data,'2026-12-31');
  monthEnd.submitFromView();
  monthEnd.nextDate='2027-01-01';
  assert(monthEnd.canShowNextDate() && monthEnd.canUndo(),'月底最后一期提前完成后可查看跨年的下次打卡日');
  let restore;
  monthEnd.onTimelineReturn=callback=>{restore=callback;};
  const before=JSON.stringify(monthEnd.data);
  monthEnd.showNextDate();
  assert(monthEnd.previewingNext && monthEnd.selectedDate==='2027-01-01' && !monthEnd.canUndo(),
    '跨年预览定位到新打卡日且不提交');
  restore();
  assert(!restore && monthEnd.selectedDate==='2026-12-31' && monthEnd.canUndo() && JSON.stringify(monthEnd.data)===before,
    '返回到原先的提前打卡记录，不丢失快照或新建下一期');
  monthEnd.showNextDate();monthEnd.initialDate='2027-01-03';
  assert(!restore && monthEnd.selectedDate==='2027-01-03','切换时间线入口日期不会沿用旧的返回点');
  monthEnd.jumpTo('2026-12-31');monthEnd.showNextDate();monthEnd.aboutToDisappear();
  assert(!restore,'关闭时间线释放暂存的返回动作');
}
{
  assert(calendar.includes("icon: 'calendar'") && !calendar.includes("icon: 'down'") &&
    calendar.indexOf("id('checkin-timeline-month')") < calendar.indexOf("id('checkin-timeline-today')") &&
    calendar.indexOf("id('checkin-timeline-today')") < calendar.indexOf('this.monthStep(-1)') &&
    calendar.indexOf('this.monthStep(-1)') < calendar.indexOf('this.monthStep(1)') &&
    calendar.includes('.onClick(() => this.chooseMonth())') && builder('monthStep').includes('.width(44).height(44)'),
    '年月入口在左，回到今天和翻月在右，去掉相邻的下拉符号');
  const c=create();
  assert(!c.returnVisibleFromView() && todayButton.includes('.enabled(this.canReturnToday())'),
    '今天已选中时隐藏并停用回到今天按钮，预留位置不移动翻月按钮');
  c.selectDate('2026-10-23');c.draftName='英语口语练习';
  assert(c.returnVisibleFromView(),'本月离开今天也能一键返回');
  c.returnTodayFromView();
  assert(!c.returnVisibleFromView() && c.selectedDate===c.today() && !c.calls && !c.advanceCalls,
    '同月回到今天不补卡、不提前打卡');
  c.selectDate('2026-10-23');assert(c.draftName==='英语口语练习','从当日返回后保留原日期草稿');
  c.moveMonth(1);assert(c.returnVisibleFromView(),'跨月浏览显示回到今天');
  c.returnTodayFromView();
  assert(!c.returnVisibleFromView() && c.monthKey()==='2026-10' && c.selectedDate===c.today(),'跨月回到今天并同步标题和选中日期');
  const next=fixture(); next.currentDate=next.lastRolloverDate='2026-10-28'; c.data=next;
  assert(c.returnVisibleFromView(),'跨日后旧选择仍可重新定位真实今天');
  c.returnTodayFromView();
  assert(c.selectedDate==='2026-10-28' && !c.returnVisibleFromView(),'真实今天随业务日期更新');
}
const instance = create();
assert(instance.monthFromView() === '2026年10月', '补卡页默认显示真实业务日期所在月份');
assert(instance.dayFromView(indexOfDay(instance, 31), instance.monthKey()) === '31', '真实日期文案完整保留两位数');
assert(instance.day(0, '2026-10') === 0 && instance.day(3, '2026-10') === 1, '日历以周一开头且正确留出首周空格');
assert(instance.visibleRows('2026-08').length === 6 && instance.visibleRows('2027-02').length === 4, '月份自动显示四到六周且不裁掉最后一周');
assert(instance.validDate('2024-02-29') && !instance.validDate('2025-02-29') && !instance.validDate('2026-02-30'), '闰年与无效日期使用真实日期校验');
assert(instance.statusFromView(indexOfDay(instance, 26), instance.monthKey()) === '可补卡', '未生成的有效过去周期直接说明可补卡');
assert(instance.statusFromView(indexOfDay(instance, 27), instance.monthKey()) === '待打卡', '今天标为待打卡');
assert(instance.statusFromView(indexOfDay(instance, 28), instance.monthKey()) === '可提前', '未来周期直接说明可以提前打卡');
instance.selectDate('2026-10-27');
assert(!instance.enabledFromView() && !instance.error && !instance.canComplete(), '今天不可补卡且未同步的缺失快照不提供完成操作');
instance.selectDate('2026-10-28');
assert(instance.enabledFromView() && !instance.editableFromView() && !instance.error, '有效未来日期允许提前打卡但不能编辑内容');
assert(instance.selectedNameFromView() === '背单词289-298', '关闭自动递增的未来周期沿用固定名称');
instance.selectDate('2026-09-30');
assert(!instance.enabledFromView() && instance.error === '' && instance.selectedNameFromView().includes('开始'), '计划开始日期之前明确说明开始时间且禁止补卡');
instance.selectDate('2026-10-26');
assert(instance.editableFromView() && !instance.enabledFromView() && instance.draftName === '', '无历史快照的有效过去日期留空内容且禁用直接提交');
assert(instance.editableFromView() && instance.data.checkInRecords.length === 0, '有效未生成周期直接编辑名称且不伪造历史快照');
instance.submitFromView();
assert(instance.error.includes('请输入') && !instance.calls && instance.data.checkInRecords.length === 0 &&
  instance.data.checkIns[0].name === '背单词289-298', '无快照过去日期直接提交不会把当前数字写成历史内容');
instance.draftName = '   ';
instance.submitFromView();
assert(instance.error.includes('请输入') && !instance.calls, '空白名称不会派发补卡');
instance.draftName = ' 背单词279-288 ';
instance.pressedButton = 'submit';
instance.submitFromView();
assert(instance.calls === 1 && !instance.pressedButton && instance.selectedDate==='2026-10-26' && !instance.draftName, '提交先清按压状态，成功后留在同一天');
assert(instance.statusFromView(indexOfDay(instance, 26), instance.monthKey()) === '已补卡', '同一组件补卡成功后当前月状态立即刷新');
assert(instance.recordFor('2026-10-26').name === '背单词279-288' && instance.data.checkIns[0].name === '背单词289-298', '完整确认内容写入该周期且不推进当前计划');
assert(instance.canUndo() && !instance.submitting, '成功后改为可撤销，释放提交保护');
instance.selectDate('2026-10-26');
instance.submitFromView();
assert(instance.error.includes('已补卡') && instance.calls === 1, '重复补卡在真实提交前拦截');
assert(instance.selectedNameFromView() === '背单词279-288' && !instance.editableFromView(), '已补卡日期以只读形式显示原历史名称');
const changed = instance.data.clone();
changed.checkInRecords.push(record('2026-10-25', { status: 'completed' }));
instance.data = changed;
assert(instance.statusFromView(indexOfDay(instance, 25), instance.monthKey()) === '已完成', '外部完成更新同一组件的真实日期状态');
instance.selectDate('2026-10-25');
assert(!instance.error && instance.canUndo() && !instance.enabledFromView(), '已完成日期正常可查可撤，无错误文案且禁止重复补卡');
assert(instance.selectedNameFromView() === '背单词269-278' && !instance.editableFromView(), '已完成日期显示原历史名称，不展示当前计划的新数字');
const snapshotData = fixture();
snapshotData.checkInRecords = [record('2026-10-24')];
const snapshot = create(snapshotData, '2026-10-24');
assert(snapshot.draftName === '背单词269-278' && snapshot.editableFromView(), '带未完成周期进入时直接编辑自己的历史名称');
snapshot.draftName = '背单词268-277（修正）';
const latestData = snapshot.data.clone();
latestData.checkIns[0].name = '背单词299-308';
snapshot.data = latestData;
assert(snapshot.draftName === '背单词268-277（修正）' && snapshot.recordFor('2026-10-24').name === '背单词269-278', '外部数字前进不覆盖正在确认的历史草稿或旧快照');
snapshot.submitFromView();
assert(snapshot.recordFor('2026-10-24').name === '背单词268-277（修正）' && snapshot.data.checkIns[0].name === '背单词299-308', '手改补卡名称只作用于所选历史周期');
snapshot.selectDate('2026-10-23');
snapshot.draftName = '保留待提交草稿';
snapshot.onComplete = () => '存储操作暂未完成';
snapshot.submitFromView();
assert(snapshot.error === '存储操作暂未完成' && snapshot.draftName === '保留待提交草稿' && !snapshot.submitting, '父级返回错误时保留草稿供重试');
snapshot.onComplete = () => { throw new Error('模拟失败'); };
snapshot.submitFromView();
assert(snapshot.error.includes('重试') && snapshot.selectedDate === '2026-10-23' && !snapshot.submitting, '异常不会丢草稿或锁死提交状态');
snapshot.submitting = true; let repeated = false;
snapshot.onComplete = () => { repeated = true; return ''; };
snapshot.submitFromView();
assert(!repeated, '提交保护阻止重入');
snapshot.submitting = false;
const weekly = create(fixture({ frequency: 'weekly', weekdays: [1, 3, 5] }));
assert(!weekly.selectionError('2026-10-26') && !!weekly.selectionError('2026-10-25'), '每周频率仅允许指定周几');
weekly.selectDate('2026-10-25');
assert(weekly.selectedNameFromView().includes('没有安排') && !weekly.error && !weekly.editableFromView(),'休息日无错误且禁止补卡');
const monthly = create(fixture({ startDate: '2026-01-01', frequency: 'monthly', monthDays: [15, 31] }));
assert(!monthly.selectionError('2026-10-15') && !!monthly.selectionError('2026-10-14') && !monthly.validDate('2026-09-31'), '每月频率和缺失日期正确限制补卡');
const pausedData = fixture({ paused: true, pauses: [Object.assign(new CheckInPause(), { from: '2026-10-20', to: '2026-10-24' }), Object.assign(new CheckInPause(), { from: '2026-10-27' })] });
const paused = create(pausedData);
assert(!paused.selectionError('2026-10-19') && paused.selectionError('2026-10-20').includes('暂停') && !paused.selectionError('2026-10-24'), '暂停起止边界沿用领域规则且恢复当天有效');
const oldTaskData = fixture({ pauses: [Object.assign(new CheckInPause(), { from: '2026-10-20' })] });
oldTaskData.checkInRecords = [record('2026-10-21')];
const oldTask = create(oldTaskData);
const withdrawn = fixture({ pauses: [Object.assign(new CheckInPause(), {from:'2026-10-21', to:'2026-10-24'})] });
withdrawn.checkInRecords = [record('2026-10-21')];
const restored = create(withdrawn);
assert(restored.dateState('2026-10-21') === 'paused' && !!restored.selectionError('2026-10-21'), '恢复后仍识别当时暂停的未完成日期');
assert(!oldTask.selectionError('2026-10-21') && !!oldTask.selectionError('2026-10-22'), '暂停前已生成任务保留补卡资格，空白暂停日不可补');
const external = create();
external.selectDate('2026-10-22'); external.draftName = '历史内容';
const externallyDone = external.data.clone();
externallyDone.checkInRecords.push(record('2026-10-22', { status: 'completed' }));
external.data = externallyDone; external.submitFromView();
assert(external.error.includes('已完成') && !external.calls, '选中后外部完成同日会在提交时重新拦截');
assert(!external.editableFromView() && external.selectedNameFromView() === '背单词269-278', '外部完成刷新后切换为只读历史快照，不保留过时编辑显示');
external.data = fixture(); external.selectDate('2026-10-21');
const deleted = external.data.clone(); deleted.checkIns = []; external.data = deleted;
external.submitFromView();
assert(external.error.includes('不存在') && !external.calls, '外部删除计划后原页面不会提交失效补卡');
const month = create();
month.moveMonth(-1);
assert(month.monthFromView() === '2026年9月' && month.animations > 0, '切换月份通过实际布局动画更新标题');
const monthData = month.data.clone();
monthData.checkInRecords.push(record('2026-09-30', { status: 'completed', backfilled: true }));
month.data = monthData;
assert(month.statusFromView(indexOfDay(month, 30), month.monthKey()) === '已补卡', '跨月缓存随数据变化刷新已补卡状态');
month.moveMonth(1);
assert(month.recordFor('2026-09-30').backfilled, '退出中的旧月份仍按自己的日期读取记录');
month.year = 9999; month.month = 11; month.moveMonth(1);
assert(month.year === 9999 && month.month === 11, '月份上界不会生成不可解析的五位年');
const press = create();
const index = indexOfDay(press, 26); const calendarMonth = press.monthKey();
press.touchFromView(index, calendarMonth, { type: TouchType.Down });
assert(press.scaleFromView(index, calendarMonth) === 0.97, '真实日期触摸回调按下后只缩放');
press.touchFromView(index, calendarMonth, { type: TouchType.Cancel });
assert(press.scaleFromView(index, calendarMonth) === 1, '触摸取消恢复日期大小');
press.touchFromView(index, calendarMonth, { type: TouchType.Down });
press.clickFromView(index, calendarMonth);
assert(!press.pressedButton && press.selectedDate === '2026-10-26', '真实日期点击先释放按压再选择日期');
press.pressedButton = 'submit'; press.aboutToDisappear();
assert(!press.pressedButton, '离开补卡页清除残留按压反馈');
assert(!source.includes('calendarShown') && builder('calendarSection').includes('this.visibleRows(calendarMonth)'), '补卡专属日历始终展开并渲染完整月份');
assert((builder('sheetMainScroll').match(/MaterialSection\(\{ palette: this.palette, viewportId: 'checkin-timeline-list'/g)||[]).length===4 &&
  source.includes(".id('checkin-timeline-list')"),'月历、日期、定位和月记录均以同一滚动区采样材质');
assert(builder('sheetMainHeader').includes("this.previewingNext ? '返回原时间线' : '返回打卡详情'") &&
  source.includes("buttonId: 'checkin-timeline-back'") && source.includes(".id('checkin-timeline-name')"),
  '月历返回按钮与输入框具有独立标识，读屏说明当前返回目标');
assert(!source.includes('CHECKIN_RESUME') && !source.includes('CHECKIN_PAUSE') && !source.includes('恢复打卡') && !source.includes('暂停打卡'),
  '月历没有暂停或恢复计划入口');
assert(builder('daySection').includes('this.error') && builder('sheetMainScroll').includes('this.onRetrySave()'),'业务错误与保存失败都有反馈和恢复路径');
assert(builder('sheetMainScroll').includes('bottom: 32') && !source.includes('BlendMode.DST_IN'),'无固定底栏时不遮挡最后一条记录');

const advance = create(fixture({ autoIncrement: true, rangeUpdatedFor: '2026-10-27' }));
const beforePreview = JSON.stringify(advance.data);
advance.selectDate('2026-10-28');
assert(advance.selectedNameFromView() === '背单词299-308', '未来第一周期显示下一段完整名称');
advance.selectDate('2026-10-29');
assert(advance.selectedNameFromView() === '背单词309-318', '未来第二周期名称按有效日期累计递增');
assert(JSON.stringify(advance.data) === beforePreview, '切换未来日期只读预览，不保存快照或生成任务');
assert(!advance.editableFromView() && advance.draftName === '' && advance.enabledFromView() && advance.labelFromView() === '提前打卡', '未来有效日只读且使用独立提前打卡按钮');
advance.draftName = '不能替换的手改名称';
advance.submitFromView();
assert(advance.advanceCalls === 1 && !advance.calls && advance.recordFor('2026-10-29').advanced &&
  advance.recordFor('2026-10-29').name === '背单词309-318', '提前打卡只传日期并保存推荐投影，忽略编辑草稿');
assert(advance.data.checkIns[0].name === '背单词289-298' && advance.data.todayTasks.length === 0 &&
  advance.data.futureTasks.length === 0, '提前完成不推进当前名称也不生成今日或未来任务');
assert(advance.selectedDate === '2026-10-29' && !advance.enabledFromView() &&
  !advance.editableFromView() && advance.canUndo(), '提前成功保留选中日期，禁止重复操作并允许撤销');
assert(advance.statusFromView(indexOfDay(advance, 29), advance.monthKey()) === '已提前打卡', '同一日历日期在提前完成后立即刷新状态');
advance.submitFromView();
assert(advance.advanceCalls === 1 && advance.error.includes('已提前打卡'), '重复提前完成在视图提交前拦截');
const changedAdvance = advance.data.clone(); changedAdvance.checkIns[0].name = '背单词399-408'; advance.data = changedAdvance;
assert(advance.selectedNameFromView() === '背单词309-318', '编辑当前计划不回写已提前完成日期的名称快照');
advance.selectDate('2026-10-28');
assert(advance.selectedNameFromView() === '背单词409-418', '尚未完成的未来日期重新读取最新计划投影');
const singleFuture = create(fixture({ name: '看网课第10节', step: 1, autoIncrement: true, rangeUpdatedFor: '2026-10-27' }));
singleFuture.selectDate('2026-10-29');
assert(singleFuture.selectedNameFromView() === '看网课第12节', '单编号名称随未来有效周期递增');
const weeklyFuture = create(fixture({ frequency: 'weekly', weekdays: [1, 3, 5], autoIncrement: true, rangeUpdatedFor: '2026-10-26' }));
weeklyFuture.selectDate('2026-10-30');
assert(weeklyFuture.selectedNameFromView() === '背单词309-318', '每周未来名称跳过非周期日期');
const monthlyFuture = create(fixture({ frequency: 'monthly', monthDays: [15, 31], autoIncrement: true, rangeUpdatedFor: '2026-10-15' }));
monthlyFuture.selectDate('2026-11-15');
assert(monthlyFuture.selectedNameFromView() === '背单词309-318', '每月未来名称按指定月日接续区间');
const pausedFuture = create(fixture({ pauses: [Object.assign(new CheckInPause(), { from: '2026-10-28' })] }));
pausedFuture.selectDate('2026-10-29');
assert(pausedFuture.selectedNameFromView().includes('暂停') && !pausedFuture.enabledFromView(), '暂停范围中的未来日期不提供提前操作');
const overflowFuture = create(fixture({ name: '看网课第9007199254740991节', step: 1, autoIncrement: true, rangeUpdatedFor: '2026-10-27' }));
overflowFuture.selectDate('2026-10-28'); overflowFuture.submitFromView();
assert(!overflowFuture.enabledFromView() && overflowFuture.error.includes('调整计划') && !overflowFuture.advanceCalls, '未来推算溢出时禁用提前打卡并提示调整计划');
const failedAdvance = create(fixture());
failedAdvance.selectDate('2026-10-28'); failedAdvance.onAdvance = () => '写入暂未完成'; failedAdvance.submitFromView();
assert(failedAdvance.error === '写入暂未完成' && failedAdvance.selectedDate === '2026-10-28' &&
  !failedAdvance.recordFor('2026-10-28') && !failedAdvance.submitting, '提前操作失败保留选中日期且不伪装完成');
failedAdvance.onAdvance = () => { throw new Error('模拟失败'); }; failedAdvance.submitFromView();
assert(failedAdvance.error.includes('提前打卡未完成') && !failedAdvance.submitting, '提前操作异常给出对应错误并释放提交保护');

// 实际月历方法接上真实校验和 reducer，覆盖同一实例上的往返操作。
function calendarPlan(patch={}) {
  const state=fixture(); const plan=Object.assign(state.checkIns[0],patch);
  state.checkIns=[];
  const action=Object.assign(new AppAction('CHECKIN_SAVE'),{checkIn:plan});
  const error=checkInEngine.validateCheckInAction(state, action);
  if(error)throw new Error(error);
  return create(engine.reduce(state,action));
}
{
  const c=calendarPlan({name:'英语词根第36节', autoIncrement:true,step:1});
  const today=c.today();
  assert(c.canComplete() && !c.canUndo() && c.selectedDate===today,'固定日期打开月历后，今日只显示打卡');
  c.changeRecord('CHECKIN_COMPLETE'); c.changeRecord('CHECKIN_COMPLETE');
  assert(c.actions.length===1 && c.canUndo() && c.monthTotal()===1 && c.mark(today)==='done','连点同一动作不重复派发，完成后只可撤销');
  c.changeRecord('CHECKIN_UNDO'); c.changeRecord('CHECKIN_UNDO');
  assert(c.actions.length===2 && c.canComplete() && !c.monthTotal(),'撤销后日历标记和本月计数回退');
  const later='2026-10-29';
  c.selectDate(later); c.submitFromView();
  assert(c.canUndo() && c.mark(later)==='done' && c.monthTotal()===0 && !checkInEngine.checkInStats(c.data,'reading').completed,
    '提前完成立即标记，计划日之前不计入本月或累计完成');
  c.changeRecord('CHECKIN_UNDO');
  assert(c.enabledFromView() && !c.canUndo() && c.mark(later)==='planned','同一未来日期撤销后可重新提前打卡');
  c.jumpTo('2026-10-25'); c.draftName='学习旧课';c.submitFromView();
  assert(c.selectedDate==='2026-10-25' && c.canUndo() && c.monthTotal()===1 && c.completedRows()[0].name==='学习旧课',
    '补卡后保留选中的日期和当日内容，在月明细中只统计一次');
  c.changeRecord('CHECKIN_UNDO');
  assert(c.canSubmitSelected() && c.draftName==='学习旧课' && !c.showInput(),'撤销补卡后用原历史快照，不借用今天内容');
  c.missedDates=['2026-08-01','2026-09-10','2026-10-25'];
  c.jumpTo(c.nextMissed());
  assert(c.monthKey()==='2026-09' && c.selectedDate==='2026-09-10' && c.nextMissed()==='2026-08-01','下一个漏打日跨月份精确定位');
  c.jumpTo(c.nextMissed());c.jumpTo(c.nextMissed());
  assert(c.selectedDate==='2026-10-25','最近与最早漏打可以循环查看');
  c.missedDates=[c.selectedDate];
  assert(!c.nextMissed(),'当前就是唯一漏打日期，不显示定位自己的按钮');
  const action=Object.assign(new AppAction('CHECKIN_PAUSE'),{id:'reading'});
  c.data=engine.reduce(c.data,action); c.jumpTo(today);const before=JSON.stringify(c.data);
  for(const op of ['CHECKIN_RESUME','CHECKIN_PAUSE','CHECKIN_END','CHECKIN_QUOTA_ADD','CHECKIN_COMPLETE','CHECKIN_GENERATE','CHECKIN_UNDO']) c.changeRecord(op);
  assert(c.selectedName().includes('暂停') && !c.canUndo() && !c.canComplete() && !c.canSubmitSelected() &&
    JSON.stringify(c.data)===before,'暂停期今天无操作，月历不能改变计划或误打卡');
  c.jumpTo('2026-10-25');c.submitFromView();
  assert(c.item().paused && c.canUndo() && c.recordFor(c.selectedDate).backfilled,'暂停前漏打仍可补卡，不改变计划暂停状态');
}
{
  for(const frequency of ['weekly','monthly']){
    const c=calendarPlan({name:'运动',quota:2,frequency,weekdays:[],startDate:'2026-10-27'});
    assert(c.quotaAllowed(false) && !c.quotaAllowed(true) && !c.canComplete(),frequency+' 不复用固定日期完成按钮');
    c.changeRecord('CHECKIN_QUOTA_ADD'); c.changeRecord('CHECKIN_QUOTA_ADD'); c.changeRecord('CHECKIN_QUOTA_ADD');
    assert(c.actions.length===2 && c.monthTotal()===2 && c.quota.met && !c.quotaAllowed(false) && c.quotaAllowed(true) &&
      c.windowDescription().includes('2 / 2 次') && c.statusText(c.today())==='2 次',frequency+' 达标后停止增加，日历、窗口和总数一致');
    c.changeRecord('CHECKIN_QUOTA_REMOVE');
    assert(c.monthTotal()===1 && c.quotaAllowed(false) && !c.quota.met,frequency+' 撤销最后一次后恢复记录入口');
    c.selectDate('2026-10-26');c.changeRecord('CHECKIN_QUOTA_ADD');c.changeRecord('CHECKIN_QUOTA_REMOVE');
    assert(c.actions.length===3 && !c.canEditSelected() && !c.canUndo() && !c.quotaAllowed(false),frequency+' 历史日期无法误记到今天');
    c.jumpTo(c.today());
    c.data=engine.reduce(c.data,Object.assign(new AppAction('CHECKIN_PAUSE'),{id:'reading'}));
    assert(!c.quotaAllowed(true) && !c.quotaAllowed(false) && c.monthTotal()===1,frequency+' 暂停仍显示既有记录，不提供增加或撤销次数');
  }
}
{
  const c=calendarPlan({startDate:'2026-10-27', quota:2,frequency:'weekly'});
  c.changeRecord('CHECKIN_QUOTA_ADD');c.changeRecord('CHECKIN_QUOTA_ADD');
  const edited=Object.assign(c.item().clone(),{quota:0,frequency:'daily'});
  c.data=engine.reduce(c.data,Object.assign(new AppAction('CHECKIN_SAVE'),{checkIn:edited}));
  assert(c.historicalCount(c.today()) && !c.canComplete() && !c.canUndo() && c.monthTotal()===2 &&
    checkInEngine.checkInStats(c.data,'reading').quotaCompleted===2,'同日次数转固定仍按两次计算，不授权固定撤销');
}
{
  const c=create();let y=0, anim;
  const node=(top,h)=>({isAttached:()=>true,getPositionToWindowWithTransform:()=>({y:top}),getMeasuredSize:()=>({height:h})});
  c.nodes=new Map([['checkin-timeline-list',node(100,410)],['checkin-timeline-list-header',node(100,72)],
    ['checkin-date-result',node(400,164)]]);
  c.scroller={offset:()=>({yOffset:y}),scrollTo:v=>{y=v.yOffset;anim=v.animation;}};
  c.focusSelection();
  assert(y===66 && anim.duration>0,'选择超出视口的日期时仅平滑滚动遮挡距离');
  c.nodes.set('checkin-date-result',node(216,120));c.focusSelection();
  assert(y===66,'卡片完整可见时滚动位置不变');
  c.nodes.set('checkin-date-result',node(156,120));c.focusSelection();
  assert(y===42,'从月明细回看时避开顶部固定标题');
  c.aboutToDisappear();c.focusSelection();
  assert(y===42,'离场后过期回调不再改变滚动位置');
}

// 月度记录：同月短日期，实际完成时间和计划日分开，列表与标题同一计数口径。
{
  const data=fixture({name:'英语词根第36节',autoIncrement:true});
  data.currentDate=data.lastRolloverDate='2026-12-30';
  for(let n=1;n<=31;n++){
    if([3,9,15,20,25].includes(n))continue;
    const key='2026-12-'+String(n).padStart(2,'0');
    data.checkInRecords.push(record(key,{status:'completed',name:'英语词根第'+(n+6)+'节',
      completedAt:n===24?'2026-12-25T07:35:00':n===18?'2026-12-17T08:18:00':key+'T06:37:00',
      backfilled:n===24,advanced:n===18||n===31}));
  }
  const c=create(data), rows=c.completedRows(), last=rows.at(-1);
  assert(c.agendaTitle()==='12月已打卡 25 次' && rows.length===25 && rows[0].key===c.today() && last.key==='2026-12-01',
    '月标题与倒序记录一致，未到期的提前打卡不提前计入');
  assert(c.agendaDateFromView(rows[0])==='30日  今天' && c.agendaDateFromView(rows[1])==='29日  周二' &&
    c.agendaDateFromView(last)==='1日  周二' && c.dateTitle(c.today())==='12月30日  今天',
    '行内省去重复月份和前导零，当天详情仍保留完整月日');
  assert(c.agendaSubtitle(rows[1])==='英语词根第35节' && builder('agendaRow').includes('Text(this.agendaSubtitle(record))'),
    '自动递增记录在日期下展示该期名称');
  assert(c.agendaStatus(rows[0])==='完成' && c.stamp(rows[0].completedAt,c.today())==='06:37' &&
    c.agendaDescription(rows[0]).includes('完成时间 06:37') && c.agendaDescription(rows[0]).includes('查看当天记录'),
    '完成时间有明确语义，读屏包含完整日期、时间和可执行动作');
  for(const [key,label,actual] of [['2026-12-24','补卡','12月25日'],['2026-12-18','提前打卡','12月17日']]){
    const r=rows.find(row=>row.key===key);
    assert(c.agendaStatus(r)===label && c.actualDay(c.stamp(r.completedAt,r.key),r.key)===actual,
      label+'保留计划日和跨日完成日期');
  }
  assert(c.actualDay(c.stamp('2027-01-01T01:02:00','2026-12-31'),'2026-12-31')==='2027年1月1日' &&
    c.actualDay('06:37',c.today())==='' && !c.agendaDescription(record(c.today(),{status:'completed',completedAt:'bad'})).includes('完成时间'),
    '跨年实际完成日保留年份，同日省略日期，旧记录时间无效时不虚构时刻');
  assert((source.match(/点记录查看当天/g)||[]).length===1 && builder('agendaHeader').includes('this.monthTotal() > 0') &&
    builder('agendaHeader').includes('this.agendaLift') && builder('agendaRow').includes('FontWeight.Bold') &&
    builder('agendaRow').includes('successSoft') && !builder('agendaRow').includes("icon: 'right'") &&
    builder('agendaCompletion').includes('stamp.slice(-5)') && builder('agendaCompletion').includes('this.agendaStatus(record)'),
    '标题保留一处提示，行内使用有底色的对勾和完成语义，移除逐行右箭头');
  c.moveMonth(1);
  assert(c.agendaTitle()==='2027年1月暂无打卡记录' && !c.monthTotal(),'跨年空月说明月份，不显示操作提示');
  c.aboutToDisappear();
}
{
  const data=fixture();
  const fixed=record('2026-10-24',{status:'completed',count:3,fixedSnapshot:true});
  const count=record('2026-10-25',{status:'completed',count:3,completedAt:'2026-10-25T02:50:00'});
  const uncompleted=record('2026-10-26',{status:'ready',fixedSnapshot:true,count:2});
  data.checkInRecords=[fixed,count,uncompleted];
  const c=create(data);
  assert(c.agendaTitle()==='10月已打卡 9 次' && c.agendaStatus(fixed)==='4 次' && c.agendaStatus(count)==='3 次' &&
    c.agendaStatus(uncompleted)==='2 次' && !c.agendaDescription(count).includes('02:50'),
    '混合快照只加已完成的固定部分，按次记录展示当天合计，不用末次时间代替次数');
  c.aboutToDisappear();
}

// 同一滚动容器内的记录定位与浅层返回。使用节点位置同时覆盖像素密度和卡片变高。
{
  const state=fixture();
  state.checkInRecords=[record('2026-10-27',{status:'completed'}),record('2026-10-11',{status:'completed'}),
    record('2026-10-16',{status:'completed'}),record('2026-10-14',{status:'ready'})];
  const c=create(state,'2026-10-14');
  const r=state.checkInRecords[2];
  let restore, calls=0;
  c.onTimelineReturn=fn=>{restore=fn;};
  c.onBack=()=>{calls++;restore?.();};
  c.draftName='先保留这一条草稿';c.editing=true;
  const before=JSON.stringify(state);
  const node=(y,h)=>({isAttached:()=>true,getPositionToWindowWithTransform:()=>({y:typeof y==='function'?y():y}),
    getMeasuredSize:()=>({height:h*3})});
  c.scroller.y=1110;
  let agendaY=-40,rowY=1380,cardH=162;
  const nodes=new Map([['checkin-timeline-list',node(100,610)],['checkin-timeline-list-header',node(100,80)],
    ['checkin-agenda',node(()=>agendaY,1650)],['checkin-agenda-title',node(()=>agendaY+c.agendaLift,46)],
    ['checkin-agenda-'+r.key,node(()=>rowY-c.scroller.y,60)]]);
  const ui={getFrameNodeById:id=>nodes.get(id),px2vp:px=>px/3,animateTo:(options,change)=>{change();options.onFinish?.();}};
  c.getUIContext=()=>ui;
  nodes.set('checkin-date-result',node(()=>500-c.scroller.y,cardH));
  c.syncAgendaHeader();c.syncAgendaHeader();
  assert(c.agendaLift===220 && builder('agendaHeader').includes('HitTestMode.Default') &&
    builder('agendaSection').includes('.clipShape(new RectShape(') && builder('agendaSection').includes('y: this.agendaLift'),
    '只平移标题到固定栏底部，读数不随标题自身平移而漂移，标题仍可起滑');
  agendaY=-1500;c.syncAgendaHeader();assert(c.agendaLift===1604,'标题不越过月记录卡片底部');
  agendaY=620;c.syncAgendaHeader();assert(!c.agendaLift,'滚回日历后标题回到正常位置');
  c.agendaTapFromView(r);
  assert(c.agendaKey===r.key && c.selectedDate===r.key && c.scroller.y===0 && c.agendaBackLabel()==='返回原记录' &&
    c.drafts.get('2026-10-14')==='先保留这一条草稿' && JSON.stringify(c.data)===before,
    '点整行定位当天，日历与卡片同时可见，不提交或丢失其它日期草稿');
  const retired=restore;
  rowY+=25;
  c.agendaBackFromView();c.agendaBackFromView();
  assert(calls===1 && !restore && c.scroller.y===1135 && c.returnedKey===r.key && c.selectedDate==='2026-10-14' &&
    c.editing && c.draftName==='先保留这一条草稿' && c.scroller.lastScroll.animation.duration>0,
    '行前内容变高后按原行位置返回，选日和草稿复原，重复点击不误退详情');
  const expire=timers.get(c.highlightTimer);timers.delete(c.highlightTimer);expire();
  assert(!c.returnedKey && c.highlightTimer===-1,'返回提示消退，不永久改变当前选中日');
  c.agendaTapFromView(state.checkInRecords[1]);retired();
  assert(c.selectedDate==='2026-10-11' && !!restore,'上一条记录的旧回调不覆盖下一次查看');
  c.selectDate('2026-10-09');
  assert(!restore && !c.agendaKey,'日历手选日期清理月记录返回点');
  c.agendaTapFromView(r);c.returnTodayFromView();
  assert(!restore && !c.agendaKey && c.selectedDate===c.today(),'回到今天解除月记录预览');
  c.agendaTapFromView(r);c.moveMonth(-1);c.agendaTapFromView(r);
  assert(!restore && !c.agendaKey && c.monthKey()==='2026-09','手动翻月不复用返回点，旧月份行的过期点击无效');
  c.moveMonth(1);c.scroller.y=660;c.agendaTapFromView(r);
  c.data=state.clone();c.data.checkInRecords=c.data.checkInRecords.filter(v=>v.key!==r.key);c.dataChanged();
  nodes.delete('checkin-agenda-'+r.key);
  assert(c.agendaBackLabel()==='返回月度记录','被撤销的行不再被称作原记录');
  restore();assert(!c.returnedKey && c.scroller.y===660 && !restore,'行消失后返回原偏移，不高亮另一行');
  c.agendaTapFromView(c.completedRows()[0]);restore();
  assert(c.returnedKey && timers.has(c.highlightTimer),'同日查看也支持关联返回点');
  c.aboutToDisappear();assert(!timers.size && !c.returnedKey,'离开时间线清理高亮定时器');
}
{
  const state=fixture();
  state.checkInRecords=[record('2026-10-13',{status:'completed'}),record('2026-10-16',{status:'completed'})];
  const c=create(state);
  const finish=[];let restore;
  c.onTimelineReturn=fn=>{restore=fn;};
  c.getUIContext=()=>({getFrameNodeById:()=>undefined,animateTo:(o,fn)=>{fn();finish.push(o.onFinish);}});
  c.scroller.y=980;
  c.agendaTapFromView(state.checkInRecords[0]);restore();c.moveMonth(1);
  finish.splice(0).forEach(fn=>fn?.());
  assert(!restore && !c.returnedKey && !c.scroller.lastScroll && c.monthKey()==='2026-11','快速返回再翻月时丢弃过期滚动和高亮');
  c.moveMonth(-1);c.agendaTapFromView(state.checkInRecords[1]);
  const old=restore;c.aboutToDisappear();old();finish.splice(0).forEach(fn=>fn?.());
  assert(!restore && !timers.size && !c.scroller.lastScroll,'关闭时不回调已离场的滚动容器');
}

{
  const c=calendarPlan({startDate:'2026-10-27',name:'阅读第1章',frequency:'daily',autoIncrement:true,step:1});
  c.changeRecord('CHECKIN_COMPLETE');
  const changed=Object.assign(c.item().clone(),{quota:4,frequency:'weekly'});
  const patch=Object.assign(new AppAction('CHECKIN_SAVE'),{checkIn:changed});
  const error=checkInEngine.validateCheckInAction(c.data,patch);
  if(error)throw new Error(error);
  c.data=engine.reduce(c.data,patch);
  c.changeRecord('CHECKIN_QUOTA_ADD');c.changeRecord('CHECKIN_QUOTA_ADD');
  const mixed=c.recordFor(c.today());
  assert(mixed.fixedSnapshot && mixed.count===2 && c.agendaStatus(mixed)==='3 次' &&
    c.statusText(c.today())==='3 次' && c.monthTotal()===3 && builder('cellMark').includes('this.dayTotal(this.recordFor(key))'),
    '同日先固定打卡再按次打卡，日历、月度行、当天状态与月份合计均计三次');
  assert(c.agendaSubtitle(mixed)==='含原固定打卡 1 次' && c.agendaDescription(mixed).includes('3 次，含原固定打卡 1 次'),
    '混合记录显示次数构成，不将原固定名称当成整天记录的标题');
  assert(c.windowDescription().includes('2 / 4 次') && c.hasFixedCompletion(mixed) &&
    builder('quotaSelection').includes('原固定打卡 1 次 · 不计入次数目标'),
    '原固定完成单独显示且不抵扣次数目标');
  c.changeRecord('CHECKIN_QUOTA_REMOVE');c.changeRecord('CHECKIN_QUOTA_REMOVE');
  assert(!c.quotaAllowed(true) && c.monthTotal()===1 && c.hasFixedCompletion(c.recordFor(c.today())) &&
    c.windowDescription().includes('0 / 4 次'),'撤销所有新增次数仍能核对原固定打卡');
  c.aboutToDisappear();
}

console.log('\n全部通过：' + passed + ' 个断言。');

