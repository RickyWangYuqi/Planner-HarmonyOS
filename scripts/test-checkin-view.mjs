// 执行真实打卡组件方法和 Builder 文案表达式，验证同一组件实例的数据更新。
// @Watch 使用可控同步观察器；不模拟 ArkUI 节点渲染、动画、触摸或系统键盘，不访问设备和用户数据。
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
  const output = ts.transpileModule(source, {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 },
    reportDiagnostics: true, fileName: filename
  });
  const errors = (output.diagnostics || []).filter(item => item.category === ts.DiagnosticCategory.Error);
  if (errors.length) throw new Error(errors.map(item => item.messageText).join('\n'));
  return output.outputText;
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
// 动效类作为真实字段依赖加载；其滚动行为由test-page-header-motion独立覆盖。
const motionPath = path.join(project, 'entry/src/main/ets/theme/ScrollHeaderMotion.ets');
const motionContext = { exports: {} };
vm.runInNewContext(transpile(readFileSync(motionPath, 'utf8').replace(/@Observed\s*/, ''), motionPath), motionContext);
const ScrollHeaderMotion = motionContext.exports.ScrollHeaderMotion;

const { AppAction, AppData } = model;
const { CheckInItem } = checkInModel;

const viewPath = path.join(project, 'entry/src/main/ets/components/CheckInView.ets');
const editorPath = path.join(project, 'entry/src/main/ets/components/CheckInEditor.ets');
const viewSource = readFileSync(viewPath, 'utf8');
const editorSource = readFileSync(editorPath, 'utf8');
const optionsPath = path.join(project, 'entry/src/main/ets/components/CheckInOptions.ets');
const optionsSource = readFileSync(optionsPath, 'utf8');
function builderSource(name) {
  const start = viewSource.indexOf('@Builder private ' + name + '(');
  if (start < 0) throw new Error('缺少真实 Builder：' + name);
  const end = viewSource.indexOf('@Builder', start + 1);
  return viewSource.slice(start, end < 0 ? undefined : end);
}
// 文案表达式从当前 Builder 原样提取；业务规则和字符串不在测试中重新实现。
function textExpression(name, index = 0) {
  const expressions = Array.from(builderSource(name).matchAll(/\bText\((.+)\)\.fontSize\(/g), match => match[1]);
  if (!expressions[index]) throw new Error('缺少 Builder Text 表达式：' + name + '/' + index);
  return expressions[index];
}
function requiredMatch(source, expression, label) {
  const match = source.match(expression);
  if (!match) throw new Error('真实视图结构已变化：' + label);
  return match[1];
}
const menuActions = builderSource('managementSection');
const editAction = requiredMatch(menuActions, /\.accessibilityText\('编辑计划'\)\.onClick\(\(\) => (this\.editSelected\(\))\)/, '编辑计划入口');

function compileComponent(source, name, filename, appended = '', extraContext = {}) {
  const start = source.indexOf('@Component');
  const end = source.indexOf('  @Builder', start);
  if (start < 0 || end < 0) throw new Error(name + ' 方法提取边界已变化');
  const watches = Array.from(source.slice(start, end).matchAll(/@Watch\('([^']+)'\)\s+(?:private\s+)?(\w+)/g),
    match => ({ method: match[1], field: match[2] }));
  const classSource = source.slice(start, end)
    .replace('@Component', '').replace('export struct ' + name, 'class ' + name)
    .replace(/@StorageProp\('[^']+'\)\s*/g, '').replace(/@Watch\('[^']+'\)\s*/g, '')
    .replace(/@(?:Prop|State)\s+/g, '') + appended + '\n}\nglobalThis.ComponentClass = ' + name + ';';
  const context = vm.createContext({
    ...model, ...checkInModel, ...engine, ...checkInEngine, console, ScrollHeaderMotion,
    display: { getDefaultDisplaySync: () => ({ supportedRefreshRates: [60, 120] }) },
    Palette: class {}, FontWeight: { Bold: 700 },
    Scroller: class { scrollBy() {} offset() { return {xOffset:0,yOffset:0}; } },
    TouchType: {Down:0, Up:1, Move:2, Cancel:3},
    Motion: { quick: () => ({}), spring: () => ({}) },
    Materials: { confirmation: (_palette, options) => options, toast: options => options,
      supported: () => true, dialog: () => 'dialog', sheetColor: () => 'panel' },
    deviceInfo: { apiAvailable: () => true }, BlurStyle: { NONE: 0 },
    DialogAlignment: { Center: 'center' }, KeyboardAvoidMode: { DEFAULT: 'auto' },
    PageKeyboardAvoidMode: { NONE: 'none', OFFSET: 'offset' },
    promptAction: { DialogController: class {
      close() { this.closes = (this.closes || 0) + 1; this.events?.onWillDisappear(); }
    } },
    EditorMaterialRefresh: { request: () => {} },
    CheckInFocusFrame: class { constructor(callback) { this.callback=callback; } },
    curves: { springMotion: () => ({}) },
    setTimeout, clearTimeout, ...extraContext
  });
  vm.runInContext(transpile(classSource, filename), context, { filename });
  return { ComponentClass: context.ComponentClass, watches };
}
const view = compileComponent(viewSource, 'CheckInView', viewPath, '\n' +
  'getUIContext() { return { postFrameCallback: frame => frame.callback(), animateTo: (options, change) => { this.testAnimations = (this.testAnimations || 0) + 1; change(); if (options.onFinish) options.onFinish(); }, getPromptAction: () => ({ showToast: (options) => { (this.testToasts ||= []).push(options.message); }, showDialog: async () => { this.testDialogs = (this.testDialogs || 0) + 1; return { index: this.testDialogIndex ?? 1 }; } }) }; }\n' +
  'metricFromView(scope, field) { return ' + requiredMatch(builderSource('metric'),/Text\((this\.metricValue\(scope, field\))\)/,'统计数值') + '; }\n' +
  'totalFromView(scope) { return ' + requiredMatch(builderSource('statsContent'),/Text\((this\.goalLabel\(scope\))\)/,'累计目标') + '; }\n' +
  'todayFromView() { return ' + requiredMatch(builderSource('todaySummary'),/Text\((this\.todayProgress\(\))\)/,'今日进度') + '; }\n' +
  'allFromRest() { ' + requiredMatch(builderSource('restDay'),/\.onClick\(\(\) => (this\.switchList\(true\))\)/,'休息日查看全部计划') + '; }\n' +
  'itemNameFromView(id) { return ' + textExpression('itemCard') + '; }\n' +
  'itemStatusFromView(id) { return ' + textExpression('itemCard', 1) + '; }\n' +
  'titleFromView() { return ' + textExpression('modalHeader') + '; }\n' +
  'subtitleFromView() { return ' + textExpression('modalHeader', 1) + '; }\n' +
  'recordStatusFromView(key) { return this.recordLabel(this.timelineRecord(key)); }\n' +
  'recordContentFromView(key) { return ' + requiredMatch(builderSource('recordRow'), /Text\((this\.snapshotContentText\(key\))\)\.fontSize/, '周期内容文案') + '; }\n' +
  'previewFromView(key) { ' + requiredMatch(builderSource('recordRow'), /\.onClick\(\(\) => (this\.previewAction\(key\))\)/, '近期记录操作') + '; }\n' +
  'menuEditFromView() { ' + editAction + '; }\n' +
  'createButtonFromView() { return ' + requiredMatch(builderSource('fixedHeader'), /IconButton\((\{[^\n]+\})\)\.id\('checkin-create'\)/, '新增打卡按钮参数') + '; }\n' +
  'heroFromView() { ' + requiredMatch(builderSource('statusSection'), /onTap: \(\) => (this\.heroAction\(\))/, '详情首卡主操作') + '; }\n');
// 分别提取日期正文和铅笔的真实回调，防止某个入口重新自动聚焦。
const editorDateBuilder = editorSource.slice(editorSource.indexOf('@Builder private dateSectionBody('),
  editorSource.indexOf('@Builder private frequencySectionBody('));
const editorFrequencyBuilder = optionsSource.slice(optionsSource.indexOf('@Builder private frequencyOption('),
  optionsSource.indexOf('@Builder private frequencyChoices('));
const pencilAt = editorDateBuilder.indexOf(".id('checkin-date-edit')");
const dateClick = /\.onClick\(\(\) => (this\.openOptions\('date'\))\)/;
const calendarExpression = requiredMatch(editorDateBuilder.slice(0, pencilAt), dateClick, '日期入口');
const pencilExpression = requiredMatch(editorDateBuilder.slice(pencilAt), dateClick, '日期铅笔');
const stepContent = optionsSource.slice(optionsSource.indexOf('@Builder private stepButtonContent('),
  optionsSource.indexOf('@Builder private stepButton('));
const stepClick = requiredMatch(stepContent, /\.onClick\(\(\) => \{ (.+) \}\)/, '加减按钮点击回调');
const stepAction = optionsSource.slice(optionsSource.indexOf('@Builder private stepAction('),
  optionsSource.indexOf('@Builder private stepDialogBody('));
const stepActionClick = requiredMatch(stepAction, /\.onClick\(\(\) => \{([^}]+)\}\)/, '步长底部操作');
const frequencyExpression = requiredMatch(editorFrequencyBuilder,
  /\.onClick\(\(\) => \{ (.+) \}\)/, '频率动画回调');
const incrementBuilder = editorSource.slice(editorSource.indexOf('@Builder private incrementSectionBody('),
  editorSource.indexOf('@Builder private optionsContent('));
const incrementSwitch = requiredMatch(incrementBuilder,
  /\.onChange\(\(value: boolean\) => (this\.changeAutoIncrement\(value\))\)/, '递增开关');
const incrementLabel = requiredMatch(incrementBuilder,
  /\.onClick\(\(\) => (this\.changeAutoIncrement\(!this\.autoIncrement\))\)/, '递增标签');
const editor = compileComponent(editorSource, 'CheckInEditor', editorPath, '\n' +
  `getUIContext() { return {
    getFocusController: () => ({ clearFocus() {} }), getFrameNodeById: () => undefined,
    getKeyboardAvoidMode: () => this.pageMode ?? 'none', setKeyboardAvoidMode: mode => { this.pageMode = mode; },
    animateTo: (options, change) => { this.testAnimations = (this.testAnimations || 0) + 1; change(); if (options.onFinish) options.onFinish(); },
    getPromptAction: () => ({
      presentCustomDialog: async (builder, dialog, options) => {
        dialog.builder = builder; dialog.events = options; if (this.failStep) throw new Error('open failed');
      },
      showToast: options => { (this.testToasts ||= []).push(options.message); }
    })
  }; }\n` +
  'incrementFromSwitch(value) { ' + incrementSwitch + '; }\n' +
  'incrementFromLabel() { ' + incrementLabel + '; }\n' +
  'dateInputFromView() { ' + pencilExpression + '; }\n' +
  'calendarFromView() { ' + calendarExpression + '; }\n');
const panel = compileComponent(optionsSource, 'CheckInOptions', optionsPath, '\n' +
  'getUIContext() { return { getFocusController: () => ({ clearFocus() {} }), animateTo: (opts, change) => { this.testAnimations = (this.testAnimations || 0) + 1; change(); } }; }\n' +
  'stepFromView(direction) { ' + stepClick + '; }\n' +
  'stepActionFromView(apply) { ' + stepActionClick + ' }\n' +
  'frequencyFromView(value, quota = false) { ' + frequencyExpression + '; }\n');
function installWatches(instance, watches) {
  for (const binding of watches) {
    let value = instance[binding.field];
    Object.defineProperty(instance, binding.field, {
      configurable: true, enumerable: true,
      get: () => value,
      set(next) {
        if (Object.is(value, next)) return;
        value = next;
        instance[binding.method](binding.field);
      }
    });
  }
}
let passed = 0;
function assert(condition, message) {
  if (!condition) throw new Error(message);
  passed++;
  console.log('✓ ' + message);
}
function initialData() {
  const data = new AppData();
  data.currentDate = data.lastRolloverDate = '2026-10-26';
  return data;
}
function action(type, fields = {}) { return Object.assign(new AppAction(type), fields); }
function update(instance, type, fields = {}) {
  instance.data = engine.reduce(instance.data, action(type, fields));
}
function newView() {
  const instance = new view.ComponentClass();
  installWatches(instance, view.watches);
  instance.data = initialData();
  instance.onAction = value => { instance.data = engine.reduce(instance.data, value); };
  instance.aboutToAppear();
  return instance;
}
function newItem(fields = {}) {
  return Object.assign(new CheckInItem(), {
    id: 'reading', name: '背单词289-298', startDate: '2026-10-24', step: 10
  }, fields);
}
const instance = newView();
// 用同一份日期数据驱动列表和统计。按次数计划只累计今天的次数，不变成每日义务。
{
  const v = newView();
  const add = fields => update(v, 'CHECKIN_SAVE', { checkIn:newItem({startDate:v.today(), ...fields}) });
  add({id:'rest', frequency:'weekly', weekdays:[2,5]});
  add({id:'later', startDate:'2027-01-04'});
  add({id:'paused'});
  update(v,'CHECKIN_PAUSE',{id:'paused'});
  const before=JSON.stringify(v.data);
  assert(!v.todayItems().length && !v.todayStats.fixedDue && !v.todayStats.quotaPlans &&
    v.plansByStart(false)[0].id==='rest' && v.plansByStart(true)[0].id==='later' && v.paused()[0].id==='paused',
    '休息、未来、暂停只在全部计划各自的分区可见');
  v.allFromRest();
  assert(v.showAll && JSON.stringify(v.data)===before,'休息日入口只切到全部，不产生打卡');
  v.switchList(false);
  add({id:'fixed'});
  add({id:'weekly',frequency:'weekly',quota:3,quotaPinned:true});
  add({id:'monthly',frequency:'monthly',quota:5,quotaPinned:false});
  const order=v.todayItems().map(p=>p.id).join(',');
  assert(v.todayHeading()==='固定打卡' && v.todayFromView()==='已完成 0 / 1 项' &&
    v.todayQuotaLabel()==='已记录 0 次' && v.todayStats.quotaPlans===2 && v.todayCaption()==='10月26日  周一',
    '混合清单的固定分母只含今日的固定打卡，不把周目标、月目标摊到每日');
  for(const id of ['weekly','weekly','monthly'])update(v,'CHECKIN_QUOTA_ADD',{id});
  assert(v.todayQuotaLabel()==='已记录 3 次' && v.todayStats.fixedDone===0 &&
    v.todayItems().map(p=>p.id).join(',')===order,'同日多次与多个计划都按真实次数统计，行序保持');
  update(v,'CHECKIN_QUOTA_REMOVE',{id:'weekly'});
  update(v,'CHECKIN_COMPLETE',{id:'fixed',key:v.today()});
  assert(v.todayFromView()==='已完成 1 / 1 项' && v.todayQuotaLabel()==='已记录 2 次' &&
    v.todayItems().map(p=>p.id).join(',')===order,'完成与撤销更新两个数字，已完成固定计划仍可原位撤销');
  update(v,'CHECKIN_UNDO',{id:'fixed',key:v.today()});
  update(v,'CHECKIN_ADVANCE',{id:'fixed',key:'2026-10-27'});
  assert(v.todayFromView()==='已完成 0 / 1 项' && v.overallStats.completed===2,'提前打卡不会提前计入当天或累计');
  update(v,'CHECKIN_PAUSE',{id:'fixed'});
  assert(v.todayHeading()==='按次数打卡' && v.todayFromView()==='已记录 2 次' &&
    v.todayStats.fixedDue===0,'纯次数清单不显示固定打卡分母');
  update(v,'ROLLOVER_TO',{key:'2026-10-27'});
  assert(v.todayStats.quotaEntries===0 && v.todayItems().some(p=>p.id==='rest') && v.overallStats.completed===3,
    '跨日更新本日清单、次数清零，累计保留昨日记录并计入到期提前打卡');
}
{
  const v=newView();
  update(v,'CHECKIN_SAVE',{checkIn:newItem({startDate:v.today(),frequency:'weekly',quota:2})});
  update(v,'CHECKIN_QUOTA_ADD',{id:'reading'});update(v,'CHECKIN_QUOTA_ADD',{id:'reading'});
  assert(v.todayFromView()==='已记录 2 次' && v.todayItems().length===1 && !v.overallStats.fixedTotal,
    '次数达标当天仍可撤销，纯按次数的累计卡不展示无关的固定连续天数');
  update(v,'ROLLOVER_TO',{key:'2026-10-27'});
  assert(!v.todayItems().length && !v.todayStats.quotaPlans && v.overallStats.completed===2,
    '前一天已达标的次数计划今天只在全部计划里显示');
}
assert(builderSource('todayPlans').includes('this.restDay()') && builderSource('todayPlans').includes('this.emptyList()') &&
  !builderSource('todayPlans').includes('ForEach(this.paused()') && builderSource('todayPlans').includes('this.itemCard(item.id, true)') &&
  !builderSource('todayPlans').includes("statsPanel('overall')") && builderSource('allPlans').includes("statsPanel('overall')") &&
  builderSource('allPlans').includes('this.itemCard(item.id, false)') && builderSource('itemCard').includes('quickActions &&'),
  '没有创建计划与今天没有安排使用不同空态，今日快捷操作与全部管理清单分开');
assert(!menuActions.includes('header:') && !viewSource.includes('menuStartDate(') &&
  builderSource('detailHeader').includes('this.fullSubtitle()') && builderSource('statsContent').includes('this.overallStats.fixedTotal > 0'),
  '日期移至计划标题，管理菜单只留操作，累计连续数字仅用于存在固定打卡日的历史');
assert(builderSource('restDay').includes('Stack({ alignContent: Alignment.End })') &&
  builderSource('restDay').includes('.textAlign(TextAlign.Center).padding({ left: 18, right: 18 })') &&
  builderSource('restDay').includes("id('checkin-view-all')") && builderSource('restDay').includes('.height(44)'),
  '查看全部计划文字与上方内容同轴，箭头独立放置，保留整行触控热区');
assert(instance.totalFromView('overall').includes('累计目标 0 次'), '空页面的真实统计文案为零');
assert(instance.metricFromView('overall', 'completed') === '0 次', '空页面完成次数为零');
update(instance, 'CHECKIN_SAVE', { checkIn: newItem() });
instance.selectedId = 'reading';
assert(instance.totalFromView('overall').includes('累计目标 3 次'), '同一页面创建计划后累计应打周期立即变为三');
assert(instance.totalFromView('selected').includes('应打卡 3 次'), '选中条目观察器刷新详情统计');
assert(instance.sectionCount('waiting') === 1, '创建后待打卡分组立即更新');
assert(instance.itemNameFromView('reading') === '背单词289-298', '稳定条目 ID 从最新数据读取完整名称');
assert(instance.titleFromView() === '背单词289-298', '无参数弹层标题读取当前条目');
assert(instance.selectedTimeline.length === 3, '详情时间线包含未打开应用时错过的周期');
assert(!instance.hasSnapshot('2026-10-24'), '合成遗漏周期不伪装成持久化快照');
assert(instance.recordContentFromView('2026-10-24') === '当日内容待填写', '合成周期不展示推测的数字内容');

instance.openComplete(instance.selected(), '2026-10-26');
assert(instance.metricFromView('overall', 'completed') === '1 次', '真实完成方法后首页统计同步变为一');
assert(instance.metricFromView('selected', 'rate') === '33.3%', '详情完成率同步更新');
assert(instance.sectionCount('waiting') === 0 && instance.sectionCount('completed') === 1 && instance.todayItems().map(item => item.id).join(',') === 'reading', '完成更新统计并保留今日清单中的原条目');
assert(instance.recordStatusFromView('2026-10-26') === '已完成', '同一周期行的真实状态文案刷新');
instance.openComplete(instance.selected(), '2026-10-24');
const backfillResult = instance.backfill('2026-10-24', '背单词269-278');
assert(backfillResult === '' && instance.modal === 'timeline' && instance.sheetShown, '新补卡回调成功后留在补卡页，可继续选择其他日期');
const beforeDuplicate = JSON.stringify(instance.data);
const duplicateError = instance.backfill('2026-10-24', '不应覆盖');
assert(!!duplicateError && instance.actionError === duplicateError && instance.modal === 'timeline' && JSON.stringify(instance.data) === beforeDuplicate, '重复补卡返回错误并留页，不重复派发或覆盖快照');
assert(instance.metricFromView('overall', 'completed') === '2 次', '补卡后同一页面累计次数继续更新');
assert(instance.metricFromView('selected', 'rate') === '66.7%', '补卡后详情完成率继续更新');
assert(instance.hasSnapshot('2026-10-24'), '补卡将合成周期转换为真实快照');
assert(instance.recordStatusFromView('2026-10-24') === '已补卡', '稳定周期键对应的新状态立即显示');
assert(instance.recordContentFromView('2026-10-24') === '背单词269-278', '历史行显示手动补卡的完整名称快照');
assert(instance.selected().name === '背单词289-298', '补卡不推进或覆盖当前计划名称中的数字');
update(instance, 'CHECKIN_UNDO', { id: 'reading', key: '2026-10-24' });
assert(instance.metricFromView('overall', 'completed') === '1 次' && instance.metricFromView('selected', 'rate') === '33.3%', '撤销后首页与详情统计同时回退');
assert(instance.recordStatusFromView('2026-10-24') === '未完成', '撤销后复用的历史行显示未完成');
instance.backToDetail();
const renamed = instance.selected().clone();
renamed.name = '复习单词289-298';
update(instance, 'CHECKIN_SAVE', { checkIn: renamed });
assert(instance.itemNameFromView('reading') === '复习单词289-298' && instance.titleFromView() === '复习单词289-298', '同 ID 改名同时刷新卡片和详情标题');
assert(instance.recordContentFromView('2026-10-26') === '背单词289-298', '改计划名称不回写已经生成的旧周期内容');
assert(instance.heroLabel() === '撤销打卡' && instance.heroIcon()==='restore', '已完成时主卡显示撤销');
update(instance, 'CHECKIN_PAUSE', { id: 'reading' });
assert(instance.itemStatusFromView('reading').includes('已暂停') && instance.heroTitle()==='已暂停', '暂停后卡片和首卡状态立即更新');
assert(instance.heroLabel()==='恢复打卡' && instance.heroIcon()==='play', '已暂停时首卡唯一动作是恢复');
assert(instance.sectionCount('paused') === 1, '暂停分组计数从最新数据读取');
instance.heroFromView();
assert(instance.heroLabel()==='撤销打卡' && instance.sectionCount('paused') === 0, '恢复后显示原完成状态，不误触撤销');
instance.menuEditFromView();
assert(instance.modal==='editor' && instance.editorItem.id==='reading' && instance.editorItem!==instance.selected() &&
 builderSource('subpageBody').includes('CheckInEditor({ item: this.editorItem'), '管理中的编辑复用完整编辑器并传入独立草稿');
instance.backToDetail();
instance.modal = 'range'; instance.recordKey = '2026-10-27';
assert(instance.titleFromView() === '确认本期内容' && instance.subtitleFromView().includes('2026-10-27'), '复用弹层切换内容确认时标题动态更新');
instance.modal = 'timeline';
assert(instance.titleFromView() === '打卡时间线' && instance.subtitleFromView() === '复习单词289-298', '复用弹层切换补卡时清除旧确认标题');

const other = newView();
update(other, 'CHECKIN_SAVE', { checkIn: newItem({ startDate: '2026-10-26', autoIncrement: true }) });
other.selectedId = 'reading';
update(other, 'ROLLOVER_TO', { key: '2026-10-27' });
assert(other.heroLabel()==='打卡', '跨日后详情的实际主操作更新为打卡');
assert(other.selected().name === '背单词299-308', '真实次日自动接续名称中的十个数字');
other.openComplete(other.selected(), '2026-10-27');
assert(!other.sheetShown && other.modal === 'detail' && other.recordContentFromView('2026-10-27') === '背单词299-308', '正常今日打卡直接派发完成，不进入完成弹层');
assert(other.recordStatusFromView('2026-10-27') === '已完成' && other.selectedId === 'reading', '直接完成更新记录并保持当前选择和页面');
update(other, 'CHECKIN_UNDO', { id: 'reading', key: '2026-10-27' });
update(other, 'CHECKIN_SKIP', { id: 'reading', key: '2026-10-27' });
assert(other.sectionCount('waiting') === 1 && other.recordFor('reading', '2026-10-27').status === 'ready', '旧跳过动作被拒绝，周期继续保持未完成');
// 今日切换执行真实入口，断言行为和清单身份，不依赖被移除的完成弹层。
const direct = newView();
for (const id of ['first', 'second', 'third']) update(direct, 'CHECKIN_SAVE', { checkIn: newItem({ id, name: id, startDate: '2026-10-26' }) });
const directOrder = direct.todayItems().map(item => item.id).join(',');
const directSheets = []; direct.onSheetChange = shown => directSheets.push(shown);
direct.selectedId = 'third'; direct.modal = 'editor'; direct.recordKey = '2026-10-25';
const directAnimations = direct.testAnimations || 0;
direct.toggleToday('second');
assert(direct.recordFor('second', direct.today()).status === 'completed' && !direct.sheetShown && directSheets.length === 0, '今日按钮就地完成且不打开或关闭任何弹层');
assert(direct.todayItems().map(item => item.id).join(',') === directOrder && direct.selectedId === 'third' && direct.modal === 'editor' && direct.recordKey === '2026-10-25' && (direct.testAnimations || 0) === directAnimations, '完成保留今日项顺序、现有选择和子页，不触发整页动画');
direct.toggleToday('second');
assert(direct.recordFor('second', direct.today()).status === 'ready' && direct.todayItems().map(item => item.id).join(',') === directOrder && !direct.sheetShown && directSheets.length === 0, '同一按钮就地撤销，条目顺序和弹层状态保持');
direct.openDetail(direct.itemById('third')); const shownEvents = directSheets.length;
direct.toggleToday('first');
assert(direct.sheetShown && direct.selectedId === 'third' && direct.modal === 'detail' && directSheets.length === shownEvents, '详情打开时完成另一个今日项也不替换或重开详情');
const beforeDirectError = JSON.stringify(direct.data); const beforeErrorAnimation = direct.testAnimations || 0;
direct.toggleToday('missing');
assert(!!direct.actionError && JSON.stringify(direct.data) === beforeDirectError && direct.modal === 'detail' && direct.selectedId === 'third' && direct.sheetShown && directSheets.length === shownEvents && (direct.testAnimations || 0) === beforeErrorAnimation, '完成无效条目返回错误，不修改数据或跳转');
direct.openComplete(direct.itemById('third'), '2026-10-27');
assert(direct.actionError.includes('今天或过去') && JSON.stringify(direct.data) === beforeDirectError && direct.modal === 'detail' && direct.selectedId === 'third', '错误未来日期被领域校验拒绝且不进入子页');
update(direct, 'CHECKIN_SKIP', { id: 'second', key: direct.today() });
assert(direct.todayItems().map(item => item.id).join(',') === directOrder && direct.recordFor('second', direct.today()).status === 'ready', '旧跳过动作不再移除今日项，完成与未完成项保持原顺序');
const overflowView = newView();
update(overflowView, 'CHECKIN_SAVE', { checkIn: newItem({ name: '第9007199254740991节', step: 1, autoIncrement: true, startDate: '2026-10-26' }) });
update(overflowView, 'ROLLOVER_TO', { key: '2026-10-27' }); overflowView.toggleToday('reading');
assert(overflowView.sheetShown && overflowView.modal === 'range' && overflowView.recordFor('reading', '2026-10-27').status === 'pending', '非法溢出的pending仍进入手动调整页，不误完成');
overflowView.closeSheet(); overflowView.openComplete(overflowView.itemById('reading'), '2026-10-26');
assert(overflowView.sheetShown && overflowView.modal === 'timeline' && overflowView.recordKey === '2026-10-26', '过去日期仍进入补卡页，保持与今日直接操作区分');

// 执行按钮真实文案与外层尺寸链；节点和动效物理过程仍由真机验证。
{
  const { ToggleGuard } = loadModel('../components/ToggleGuard');
  const guard = new ToggleGuard();
  const actionPath = path.join(project,'entry/src/main/ets/components/CheckInAction.ets');
  const actionSource = readFileSync(actionPath,'utf8');
  assert(actionSource.includes('this.guard.accept(this.dateKey, Date.now(), this.repeatable)') &&
    guard.accept('2026-12-30',1000) && !guard.accept('2026-12-30',1120,true),
    '按次数计划恢复后不能因原位快速连点而误加次数');
  assert(guard.accept('2026-12-30',1400,true) && guard.accept('2026-12-30',1450,true),
    '正常连续计次仍然可用');
  assert(guard.accept('2026-12-29',1500) && !guard.accept('2026-12-29',1600) && guard.accept('2026-12-28',1600),
    '同一日快速打卡与撤销互斥，不拦截其他日期');
}
const togglePath = path.join(project, 'entry/src/main/ets/components/CheckInToggleButton.ets');
const toggleSource = readFileSync(togglePath, 'utf8');
const toggleBuild = requiredMatch(toggleSource, /  build\(\) \{([\s\S]*?)\n  \}/, '打卡按钮固定外框');
const toggleFrames = [];
const toggle = compileComponent(toggleSource, 'CheckInToggleButton', togglePath,
  '\ngetUIContext() { return { animateTo: (_options, change) => change() }; }\nframeFromView() {' + toggleBuild + '\n}', {
    ...loadModel('../components/ToggleGuard'),
    MaterialButtonScope: () => {
      const frame = {}; toggleFrames.push(frame);
      const attributes = { width(value) { frame.width = value; return attributes; }, height(value) { frame.height = value; return attributes; } };
      return attributes;
    }
  });
const toggleInstance = new toggle.ComponentClass();
assert(toggleInstance.label() === '完成打卡', '独立今日按钮默认文案来自真实label方法');
toggleInstance.frameFromView(); toggleInstance.completed = true;
assert(toggleInstance.label() === '撤销', '完成状态复用同一按钮并显示撤销');
toggleInstance.frameFromView(); toggleInstance.completed = false; toggleInstance.pending = true;
assert(toggleInstance.label() === '调整本期内容', 'pending按钮明确提示手动调整而非完成');
toggleInstance.frameFromView();
assert(toggleFrames.length === 3 && toggleFrames.every(frame => frame.width === 136 && frame.height === 44), '完成、撤销、调整三种文案都保持136×44外框');
assert(toggleSource.includes('ForEach([this.label()]') && toggleSource.includes('.transition(this.contentTransition())') && !toggleBuild.includes('.transition'), '状态转场只替换按钮内部图标文字，外框不参与进退动画');
assert(toggleSource.includes('new PlanerControlModifier(this.palette, !this.completed)') && !toggleSource.includes('.backgroundColor(this.palette.accent)') && !builderSource('itemCard').includes('.backgroundColor(this.palette.accent)'), '未完成按钮允许材质淡主题色，卡片与按钮不添加整块高饱和强调色背景');

toggleInstance.palette = { accent: '#778899', textSoft: '#667788' };
assert(toggleInstance.labelIcon('完成打卡') === '' && toggleInstance.labelIcon('提前打卡') === '', '普通与提前打卡只显示文字，不添加勾选图标');
assert(toggleInstance.labelIcon('撤销') === 'restore' && toggleInstance.labelIcon('调整本期内容') === 'edit', '撤销与调整继续使用对应图标');
assert(toggleInstance.labelColor('完成打卡') === '#778899' && toggleInstance.labelColor('撤销') === '#667788', '按钮文字根据转场条目使用主题色或次要色');
toggleInstance.pending = false; toggleInstance.future = true;
assert(toggleInstance.label() === '提前打卡', '未来未完成按钮显示提前打卡');
toggleInstance.completed = true;
assert(toggleInstance.label() === '撤销' && toggleInstance.labelIcon(toggleInstance.label()) === 'restore' &&
  toggleInstance.labelColor(toggleInstance.label()) === '#667788', '未来已完成按钮复用撤销文案、恢复图标与中性色');
toggleInstance.future = false;
assert(toggleInstance.label() === '撤销', '同一组件回到当期完成状态后保持相同撤销文案');
const createButton = instance.createButtonFromView();
assert(createButton.icon === 'plus' && createButton.tone === 'accent' && createButton.palette === instance.palette,
  '新增打卡按钮真实参数复用加号与随当前色板变化的主题染色材质');

function newEditor(item, data = initialData()) {
  const result = new editor.ComponentClass();
  result.item = item; result.data = data; result.aboutToAppear();
  return result;
}
{
  assert(incrementBuilder.includes('isOn: $$this.incrementSwitch') && !incrementBuilder.includes('$$this.autoIncrement'),
    '原生开关只写开关值，不在布局动画之前回写草稿');
  const e = newEditor(newItem({ id: '', name: '英语词根第36节' }));
  const changes = [], finishes = [];
  let refreshes = 0;
  e.onViewportChange = () => refreshes++;
  e.getUIContext = () => ({
    getFrameNodeById: () => undefined,
    animateTo(options, change) {
      const before = e.autoIncrement;
      change();
      changes.push([before, e.autoIncrement]);
      finishes.push(options.onFinish);
    }
  });
  const tapSwitch = value => {
    e.incrementSwitch = value;
    e.incrementFromSwitch(value);
    assert(e.incrementSwitch === e.autoIncrement, '开关回调结束后原生状态与草稿一致');
  };
  tapSwitch(true); tapSwitch(true); tapSwitch(false);
  e.incrementFromLabel();
  assert(e.incrementSwitch, '文字开启递增后开关同步启用');
  e.incrementFromLabel();
  assert(JSON.stringify(changes) === JSON.stringify([[false, true], [true, false], [false, true], [true, false]]),
    '开关和文字各自一次开合都在动画闭包内产生真实状态变化，相同值不重启动画');
  finishes.reverse().forEach(finish => finish());
  assert(refreshes === 1 && !e.autoIncrement && !e.submitted, '连续切换只接受末次完成回调，不提前保存');
  e.changeName('第' + Number.MAX_SAFE_INTEGER + '节');
  tapSwitch(true); tapSwitch(true);
  assert(!e.autoIncrement && !e.incrementSwitch && !!e.error && changes.length === 4,
    '下一期溢出时即使重试也回退开关，不展开空白预览');
  e.changeName('第36节'); tapSwitch(true);
  assert(e.incrementSwitch && !e.error && e.preview() === '下一期：第37节', '修正编号后可以正常启用递增');
  const existing = newEditor(newItem({ id: 'existing', autoIncrement: true }));
  assert(existing.incrementSwitch && existing.autoIncrement, '编辑已有计划时初始化开关和草稿');
  assert(incrementBuilder.includes('.transition(TransitionEffect.asymmetric') &&
    incrementBuilder.includes('TransitionEffect.OPACITY') && incrementBuilder.includes('.clip(true)'),
    '递增预览随卡片淡入淡出，展开过程不会绘制到卡片之外');
}
const blankEditor = newEditor(newItem({ id: '', name: '' }));
assert(blankEditor.recognitionHint() === '', '空名称不提示编号规则');
const freshEditor = newEditor(newItem({ id: '', autoIncrement: true }));
assert(!freshEditor.autoIncrement && !freshEditor.candidate().autoIncrement, '新建名称即使识别数字也默认关闭自动递增');
assert(freshEditor.step === '10' && freshEditor.recognitionHint() === '自动接续区间', '合法范围显示直接启用提示并识别每期数量');
freshEditor.enableAutoIncrement();
assert(freshEditor.autoIncrement && !freshEditor.testToasts, '预览跟随开关展示，不重复弹出Toast');
assert(freshEditor.preview() === '下一期：背单词299-308' && freshEditor.recognitionHint() === '自动接续区间', '启用后预览接续分段并更新提示');
assert(freshEditor.candidate().name === '背单词289-298' && freshEditor.candidate().confirmNext === false, '查看预览不改首期，提交规则无需逐期确认');
assert(!editorSource.includes('checkin-confirm-next') && !editorSource.includes('生成下一期前确认'), '编辑器已移除旧确认开关与文案');
freshEditor.step = '20';
freshEditor.changeName('复习单词289-298');
assert(freshEditor.step === '20', '只改名称前后缀保留用户自定每期数量');
freshEditor.changeName('复习单词289-293');
assert(freshEditor.step === '5', '修改数字范围后识别新的默认数量');
freshEditor.changeAutoIncrement(false); freshEditor.changeName('看网课第10节');
assert(freshEditor.step === '1' && freshEditor.recognitionHint() === '自动递增编号', '单数字名称默认步长一并可点击启用');
freshEditor.changeAutoIncrement(true);
assert(freshEditor.autoIncrement && !freshEditor.testToasts, '开关启用编号后只显示行内预览');
assert(freshEditor.preview() === '下一期：看网课第11节', '单数字预览只增加名称中的一个数字');
freshEditor.changeAutoIncrement(false); freshEditor.changeName('保持阅读');
assert(checkInEngine.validateCheckIn(freshEditor.candidate()) === '' && !freshEditor.candidate().autoIncrement, '关闭自动递增后允许无数字的固定名称');
freshEditor.changeAutoIncrement(true);
assert(!freshEditor.autoIncrement && freshEditor.error.includes('没有可递增') && !freshEditor.testToasts, '未识别名称无法打开Switch，错误在表单展示一次');
freshEditor.changeName('第1章第2节'); freshEditor.enableAutoIncrement();
assert(!freshEditor.autoIncrement && freshEditor.error.includes('多组数字'), '歧义名称从提示入口启用也被拒绝');
freshEditor.changeName('看网课第10节'); freshEditor.step = '0'; freshEditor.changeAutoIncrement(true);
assert(!freshEditor.autoIncrement && freshEditor.error.includes('大于零') && !freshEditor.testToasts, '无效步长无法开启并提供行内错误');
freshEditor.step = '1'; freshEditor.changeName('看网课第' + Number.MAX_SAFE_INTEGER + '节'); freshEditor.enableAutoIncrement();
assert(!freshEditor.autoIncrement && freshEditor.error.includes('超出有效范围') && freshEditor.preview().includes('超出有效范围'), '下一期溢出不允许启用且预览给出错误');
const stale = newEditor(newItem({ autoIncrement: true }));
const latest = initialData();
latest.checkIns = [newItem({ name: '背单词299-308', autoIncrement: true, rangeUpdatedFor: '2026-10-27' })];
stale.data = latest;
assert(stale.candidate().name === '背单词299-308', '未改名称的旧草稿保留卡片跨日推进后的数字');
stale.changeName('复习单词289-298');
assert(stale.candidate().name === '复习单词299-308', '只改前后缀的草稿与后台新数字合并');
stale.changeName('复习单词501-510');
assert(stale.candidate().name === '复习单词501-510', '明确手改数字仍按用户草稿提交');
stale.autoIncrement = false;
assert(!stale.candidate().autoIncrement && stale.candidate().name === '复习单词501-510', '关闭自动递增不丢失手改名称');

// 面板状态在系统退场完成后才释放。模拟点击实际日期入口，不直接篡改主草稿。
function openPanel(form, kind = 'frequency', pencil = false) {
  if (kind === 'date') {
    if (pencil) form.dateInputFromView();
    else form.calendarFromView();
  } else {
    form.openOptions(kind);
  }
  const dialog = form.stepDialog;
  if (!form.optionsActive || form.optionKind !== kind ||
      (kind === 'step' ? !dialog || form.optionsVisible : !form.optionsVisible || dialog)) throw new Error('面板打开失败');
  const dismiss = () => dialog ? dialog.events.onDidDisappear() : form.optionsDisappeared();
  const p = new panel.ComponentClass();
  Object.assign(p, {
    source: form.optionSource, kind,
    initialWeek: form.weeklyTarget, initialMonth: form.monthlyTarget,
    onCancel() { form.closeOptions(); dismiss(); },
    onDone(value, weekly, monthly) { form.applyOptions(value, weekly, monthly); dismiss(); }
  });
  p.aboutToAppear();
  return p;
}

{
  const form = newEditor(newItem({autoIncrement:true}));
  let p = openPanel(form, 'step');
  assert(p.stepLabel()==='每期数量' && p.amount==='10' && p.nextName()==='背单词299-308', '区间按每期数量设置并预览');
  p.pressedButton = '1';
  p.stepFromView(1);
  assert(p.stepButtonSize() === 44 && p.amount === '11' && !p.pressedButton,
    '步长按钮使用 44 vp，点击只加一次并清除按压态');
  p.stepActionFromView(false); p.stepActionFromView(true);
  assert(form.step==='10' && !form.optionsActive && form.stepSummary()==='每期 10', '取消后不改步长，也不接受迟到的完成');
  form.changeName('课程第 15 节');
  p = openPanel(form, 'step');
  assert(p.stepLabel()==='每次增加' && form.step==='1' && p.nextName().includes('16') && !p.canStep(-1),
    '区间改成单编号，标签、步长和下一期同步，最小步长不能再减');
  p.changeAmount(''); p.stepActionFromView(true);
  assert(p.validation() && form.stepDialog && form.step==='1', '清空步长不能完成');
  p.changeAmount('9007199254740991'); p.done();
  assert(p.validation().includes('超出有效范围') && !p.canStep(1) && form.stepDialog, '下一期溢出不能回填，最大值禁止再加');
  p.changeAmount('10000000000000001'); p.done();
  assert(p.validation() && form.optionsActive && !p.nextName(), '超大步长保留输入并拦截，不能落成截掉末位的数字');
  p.changeAmount('003'); p.stepActionFromView(true); p.stepActionFromView(true);
  assert(form.stepSummary()==='步长 +3' && form.shortPreview()==='课程第 18 节' && !form.submitted,
    '前导零归一，重复完成只回填一次，不保存主表单');
  form.changeName('背单词 21-30');
  p = openPanel(form, 'step');
  assert(p.stepLabel()==='每期数量' && form.step==='10' && p.nextName().includes('31-40'),
    '改回区间时重新显示每期数量并恢复区间预览');
  p.stepFromView(-1); p.done();
  assert(form.stepSummary()==='每期 9' && form.shortPreview()==='背单词 31-39', '区间步长修改后下期从上一段末尾继续');
  form.changeName('这是一段篇幅比较长的学习计划名称第009章');
  assert(form.shortPreview().includes('010'), '长名称摘要优先显示下一期数字和前导零');
  form.changeName('名称没有编号'); form.openOptions('step');
  assert(!form.optionsActive && !form.stepDialog, '名称不再适合递增时不能误开步长设置');
}
{
  const calendarPath = path.join(path.dirname(editorPath), 'CalendarPicker.ets');
  const calendarSource = readFileSync(calendarPath, 'utf8');
  const calendar = compileComponent(calendarSource, 'PlanerCalendar', calendarPath, '', {
    Color: { Transparent: 'none' },
    Materials: { choiceFill: () => 'outlined', inset: () => 'inset' }
  });
  const cal = new calendar.ComponentClass();
  cal.getUIContext = () => ({ animateTo: (_options, change) => change() });
  cal.palette = { accentStrong: 'strong', text: 'normal', accent: 'accent' };
  cal.value = '2026-12-30'; cal.checkInPicker = true;
  installWatches(cal, calendar.watches);
  cal.aboutToAppear();
  cal.moveMonth(1);
  assert(cal.monthKey() === '2027-01' && cal.value === '2026-12-30', '跨年翻月不改变已选日期');
  cal.monthReset++;
  assert(cal.monthKey() === '2026-12', '重复选今天可让正在查看的月份复位');
  cal.moveMonth(-1); cal.value = '';
  assert(cal.monthKey() === '2026-11' && cal.cellColor('2026-12-30') === 'none',
    '手输尚未完成时清除旧选中，保留当前浏览月份');
  cal.value = '2027-02-29';
  assert(cal.monthKey() === '2027-02' && cal.cellColor('2027-02-28') === 'none' &&
    cal.cellColor('2027-03-01') === 'none', '输错日数仍显示输入的月份，不向下月进位或代选其他日期');
  cal.value = '2027-13-01';
  assert(cal.monthKey() === '2027-02', '无效月份不改变正在浏览的月份');
  cal.value = '2028-02-';
  assert(cal.monthKey() === '2028-02' && cal.cellColor('2028-02-01') === 'none',
    '完整年月就能定位，日期输入未完成时不预选第一天');
  cal.value = '2028-02-29';
  assert(cal.monthKey() === '2028-02' && cal.dayColor(cal.value) === 'strong' &&
    cal.cellColor(cal.value) === 'outlined' && cal.cellColor('2028-02-28') === 'none',
    '输入闰日自动翻至对应月份，只有选中的日期使用强调样式');
  const picked = [];
  cal.onSelect = key => picked.push(key);
  cal.selectDate(0, cal.monthKey());
  cal.selectDate(29, cal.monthKey());
  cal.selectDate(30, cal.monthKey());
  assert(picked.join() === '2028-02-29', '闰年二月首尾空白格均不可选择');
  cal.value = '9999-12-31'; cal.moveMonth(1);
  assert(cal.monthKey() === '9999-12', '上界不能翻到无法输入或保存的五位年份');
  cal.value = '0100-01-01'; cal.moveMonth(-1);
  assert(cal.monthKey() === '0100-01', '下界不能进入 Date 会误读为二十世纪的年份');
  cal.checkInPicker = false; cal.value = '2026-01-15'; cal.compact = true;
  assert(cal.dayColor(cal.value) === 'accent' && cal.cellColor(cal.value) === 'inset' &&
    cal.visibleRows('2021-02').length === 4, '其他日期组件保留原有选中样式与紧凑行数');
  cal.minDate = '2028-02-20';
  assert(cal.monthKey() === '2028-02' && cal.disabled(19, cal.monthKey()) && !cal.disabled(20, cal.monthKey()),
    '共用日历的最早可选日期和跨月定位规则不变');
}
{
  const e = newEditor(newItem({ name: '英语词根第36节', autoIncrement: true, step: 1 }));
  const events = [];
  e.onOptionsChange = open => events.push(open);
  installWatches(e, editor.watches);
  e.windowWidth = 390;
  const p = openPanel(e, 'step');
  const d = e.stepDialog;
  assert(!e.optionsVisible && d.events.alignment === 'center' && d.events.width === 320 &&
    d.events.keyboardAvoidMode === 'auto' && d.events.autoCancel && d.events.systemMaterial === 'dialog' &&
    typeof d.builder === 'function', '系统弹窗绘制确认框背板，步长只构建居中小窗内容，支持遮罩取消');
  assert(['transition', 'dialogTransition', 'maskTransition', 'openAnimation', 'closeAnimation']
    .every(key => !(key in d.events)) && !e.testAnimations,
    '步长窗和遮罩均使用系统进退场，不附加自定义动画');
  e.optionKeyboardInset = 314;
  assert(e.pageMode === 'offset' && e.optionSource === p.source && e.stepDialog === d,
    '弹窗存续期间启用系统键盘避让，键盘升降不重建弹窗或替换草稿');
  e.optionKeyboardInset = 0;
  e.openOptions('step'); e.openOptions('frequency'); e.openOptions('date');
  assert(e.stepDialog === d && !e.optionsVisible && events.join() === 'true',
    '连续点步长或其他入口不会再开一层');
  p.changeAmount('7');
  d.events.onWillDisappear();
  e.openOptions('date');
  assert(e.stepClosing && !e.optionsVisible && e.optionsActive, '返回或点遮罩退场时守卫持续到动画结束');
  p.done();
  d.events.onDidDisappear();
  assert(e.step === '1' && events.join() === 'true,false' && !e.optionsActive && !e.stepDialog && e.pageMode === 'none',
    '系统退场过程中迟到的完成不会回填，重复退场只通知一次');
  e.windowWidth = 320;
  const next = openPanel(e, 'step');
  const second = e.stepDialog;
  d.events.onWillDisappear(); d.events.onDidDisappear();
  assert(second !== d && second.events.width === 288 && e.stepDialog === second && !e.stepClosing && e.pageMode === 'offset',
    '窄屏保留双侧间距，上次回调不会关掉新弹窗');
  next.changeAmount('4'); next.done(); next.done();
  assert(e.step === '4' && !e.submitted && second.closes === 1 && e.pageMode === 'none' && events.join() === 'true,false,true,false',
    '连续完成只回填一次并关闭一个弹窗，不自动保存');
  openPanel(e, 'step');
  const last = e.stepDialog;
  e.aboutToDisappear();
  assert(last.closes === 1 && !e.stepDialog && !e.optionsActive && e.pageMode === 'none' && events.length === 6,
    '编辑器离开时关闭弹窗、解绑并还原窗口的键盘避让方式');
  last.events.onDidDisappear(); last.events.onDidDisappear();
  assert(events.length === 6, '退场回调不再通知已离开的表单');
}
{
  const e = newEditor(newItem({ name: '英语词根第36节', autoIncrement: true, step: 1 }));
  e.pageMode = 'resize';
  const p = openPanel(e, 'step');
  assert(e.pageMode === 'resize', '窗口已有键盘避让时不覆盖其策略');
  p.cancel();
  assert(e.pageMode === 'resize' && !e.optionsActive, '取消后原有键盘策略不变');
  e.pageMode = 'none';
  const next = openPanel(e, 'step');
  e.pageMode = 'resize';
  next.cancel();
  assert(e.pageMode === 'resize', '弹窗关闭时不覆盖窗口新策略');
}
{
  const e = newEditor(newItem({ name: '练习第10组', autoIncrement: true, step: 1 }));
  e.failStep = true;
  e.openOptions('step');
  await new Promise(resolve => setImmediate(resolve));
  assert(e.pageMode === 'none' && !e.optionsActive && !e.stepDialog && !e.optionsVisible && e.error.includes('重试') && e.step === '1',
    '系统弹窗创建失败会还原键盘设置、解锁表单并提示重试');
  e.failStep = false;
  const retry = openPanel(e, 'step');
  retry.changeAmount('2'); retry.done();
  assert(e.step === '2' && !e.error && !e.optionsActive, '重试成功后的步长可回填，错误随之清除');
}
{
  const e = newEditor(newItem({ frequency: 'daily' }));
  const p = openPanel(e);
  const choices = [['daily', false], ['weekly', false], ['monthly', false], ['weekly', true], ['monthly', true]];
  for (const [frequency, quota] of choices) {
    p.frequencyFromView(frequency, quota);
    assert(p.isRule(frequency, quota) && choices.filter(args => p.isRule(...args)).length === 1 &&
      e.optionsVisible && !e.stepDialog && e.frequency === 'daily', '菜单只勾选当前规则，保留原面板与主草稿 ' + p.ruleLabel(frequency, quota));
  }
  p.cancel();
}
{
  const e = newEditor(newItem({ name: '英语词根第36节', autoIncrement: true, step: 1 }));
  const p = openPanel(e, 'step');
  p.changeAmount('4');
  assert(p.source.name === '英语词根第36节' && p.nextName() === '英语词根第40节' &&
    e.step === '1' && e.name === p.source.name, '两行预览来自同一名称，步长 4 即时显示第36节到第40节，不改本期');
  const names = optionsSource.slice(optionsSource.indexOf('@Builder private stepNameRow('),
    optionsSource.indexOf('@Builder private dateOptions('));
  assert(names.includes("current ? '本期' : '下一期'") && names.includes('current ? this.source.name : this.nextName()') &&
    names.indexOf('this.stepNameRow(true)') >= 0 && names.indexOf('this.stepNameRow(true)') < names.indexOf('this.stepNameRow(false)') &&
    !optionsSource.includes('stackComparison') && !optionsSource.includes('comparisonWidth'),
    '两行名称始终共用标签列，长短名称和步长变化不切换布局');
  assert(names.includes('.accessibilityGroup(true)') && names.includes("'本期，' + this.source.name") &&
    names.includes("'，下一期，' + this.nextName()") && names.includes('!current && this.validation()'),
    '两期预览按顺序合并朗读，输入错误时保留本期，不显示旧的下一期');
  p.changeAmount('1234');
  assert(p.amountFontSize()===26 && p.nextName()==='英语词根第1270节','常见四位步长保留醒目数字');
  p.changeAmount('12345678');
  assert(p.amountFontSize()===14 && p.nextName()==='英语词根第12345714节','较长步长压缩字号，不截断预览数字');
  p.changeAmount('4');
  p.done();
  assert(e.step === '4' && e.stepSummary() === '步长 +4' && e.shortPreview() === '英语词根第40节', '面板确认与名称卡的步长、下期一致');
  e.changeName('精读第011–020页');
  const range = openPanel(e, 'step');
  range.changeAmount('5');
  assert(range.source.name === '精读第011–020页' && range.nextName() === '精读第021–025页',
    '区间比较保留连接符和前导零，下一期从第 21 页接续');
  range.cancel();
}
{
  const e = newEditor(newItem({ id: '', startDate: '2026-12-30', frequency: 'weekly', weekdays: [1, 4] }));
  installWatches(e, editor.watches);
  const states = [], focus = [], reveals = [];
  let cancelled = 0, changes = 0;
  e.onOptionsChange = open => states.push(open);
  e.onCancelReveal = () => { cancelled++; };
  e.onReveal = id => reveals.push(id);
  e.getUIContext = () => ({
    getFocusController: () => ({ clearFocus() {}, requestFocus: id => focus.push(id) }),
    getFrameNodeById: () => undefined, animateTo(options, change) { changes++; change(); options.onFinish?.(); }
  });
  const previous = e.draftState();
  const p = openPanel(e, 'date');
  assert(p.panelTitle() === '开始日期' && p.dateText === '2026-12-30' && e.dateTitle() === '2026年12月30日' &&
    e.dateWeekday() === '周三' && !focus.length, '点日期先展示日历，日期、星期和输入框一致，不自动拉起键盘');
  assert(!reveals.length && cancelled === 1 && changes === 0, '打开日期面板取消旧定位，不改变主表单布局或滚动');
  for (const value of ['', '2026-12-', '2026-02-29', '2026-04-31', '2026-13-01', 'not a date']) {
    p.inputDate(value); p.done();
    assert(p.validation() && !checkInEngine.validDate(p.dateText) && e.optionsVisible && e.draftState() === previous,
      '无效日期不得确认、误选或污染草稿 ' + value);
  }
  p.inputDate('20270229');
  assert(p.validation() === '2027年2月可选 1 至 28 日', '格式正确的非法日期提示当月有效范围');
  p.inputDate('20280230');
  assert(p.validation() === '2028年2月可选 1 至 29 日', '闰年错误提示允许 29 日');
  p.inputDate('20261301');
  assert(p.validation().includes('1 至 12 月'), '月份无效时提示月份范围');
  p.inputDate('2028-02');
  assert(p.validation().includes('8 位数字'), '日期未填全时同时提示快捷输入方式');
  p.inputDate('20280229');
  assert(!p.validation() && p.dateText === '2028-02-29', '八位数字手输支持闰日并与日历同步');
  p.pickDate('2028-03-01'); p.pickDate('2028-03-32');
  e.openOptions('frequency');
  assert(p.dateText === '2028-03-01' && e.optionKind === 'date' && states.join() === 'true' && e.draftState() === previous,
    '点选只更新日期草稿，非法事件与叠开其他面板无效');
  p.cancel(); p.done();
  assert(e.draftState() === previous && states.join() === 'true,false' && !changes, '取消或迟到的完成均不改日期和主表单');
  const typed = openPanel(e, 'date', true);
  assert(!focus.length && !editorSource.includes("requestFocus('checkin-start-date')") &&
    !optionsSource.includes('.defaultFocus(true)') && typed.dateText === '2026-12-30',
    '铅笔也只打开日历，重新打开没有自动聚焦输入框');
  typed.pickToday(); typed.pickToday();
  assert(typed.dateText === engine.todayKey() && typed.monthReset === 2, '翻月后点今天，即使原值已为今天也重新定位');
  typed.inputDate('2028-02-29');
  e.changeName('改名第6节'); e.weekdays = [2, 5];
  typed.done(); typed.done();
  assert(e.startDate === '2028-02-29' && e.dateWeekday() === '周二' && e.name === '改名第6节' &&
    e.weekdays.join() === '2,5' && !e.submitted && changes === 1, '日期确认仅回填日期，保留其他修改，不提前提交');
  const dismissed = openPanel(e, 'date');
  dismissed.pickDate('2028-03-10'); dismissed.aboutToDisappear(); e.optionsDisappeared(); dismissed.done();
  assert(!e.optionsVisible && !e.optionsActive && e.startDate === '2028-02-29' && states.join() === 'true,false,true,false,true,false',
    '系统返回和遮罩关闭日期面板不写入，并恢复主页面键盘监听');
}
{
  const e = newEditor(newItem({ id: '' }));
  const p = openPanel(e);
  p.frequencyFromView('monthly');
  assert(p.frequency === 'monthly' && p.testAnimations === 1 && !e.testAnimations,
    '真实频率选择回调只在设置面板内执行动画');
  p.cancel();
}
{
  const e = newEditor(newItem({ id: '' }));
  const finishes = [], queued = [], states = [];
  let refreshes = 0;
  e.onReveal = id => queued.push(id);
  e.onCancelReveal = () => { queued.length = 0; };
  e.onOptionsChange = open => states.push(open);
  e.onViewportChange = () => { refreshes++; };
  e.getUIContext = () => ({ getFocusController: () => ({ clearFocus() {} }), getFrameNodeById: () => undefined,
    animateTo(options, change) { change(); finishes.push(options.onFinish); } });
  e.changeProgressEnabled(true);
  const p = openPanel(e);
  e.openOptions('date'); p.frequencyFromView('weekly', true); finishes.pop()();
  assert(!queued.length && !refreshes && e.frequency === 'daily' && states.join() === 'true',
    '打开面板取消旧滚动定位，不叠开，不被旧动画回调拉回');
  p.changeAmount('4'); p.aboutToDisappear(); e.optionsDisappeared(); p.done();
  assert(!e.optionsActive && states.join() === 'true,false' && e.frequency === 'daily',
    '返回或点遮罩只关闭面板，迟到完成不写入，恢复键盘监听');
  e.changeProgressEnabled(false); e.scrollTouch(0); finishes.pop()();
  assert(!queued.length && !refreshes, '用户开始滚动时终止未完成的布局回调');
  e.changeProgressEnabled(true); e.aboutToDisappear(); finishes.pop()();
  assert(!refreshes, '退场后迟到的布局完成事件不再刷新视口');
}

{
  const e=newEditor(newItem({id:'',frequency:'monthly',monthDays:[1,15,30],weekdays:[1,3]}));
  let offset=189.7;
  const events=[], finishes=[];
  const size=h=>({isAttached:()=>true,getMeasuredSize:()=>({height:h*3})});
  e.scroller={offset:()=>({xOffset:0,yOffset:offset})};
  e.getUIContext=()=>({getFocusController:()=>({clearFocus(){}}),
    getFrameNodeById:id=>id==='checkin-editor-scroll'?size(648.6):size(767.5),
    px2vp:value=>value/3,animateTo(options,change){change();finishes.push(options.onFinish);}});
  e.onReveal=(id,switching)=>events.push([id,switching]);
  const p=openPanel(e); p.frequencyFromView('weekly');
  assert(!events.length && !e.switchingMinHeight && e.frequency==='monthly' && !finishes.length,
    '月固定改周固定时不改变主表单布局、不请求滚动');
  p.done();
  assert(e.switchingMinHeight===839 && events[0].join()==='checkin-editor-body,true' &&
    e.weekdays.join()==='1,3' && e.monthDays.join()==='1,15,30',
    '点完成后只检查底部，两个日期草稿均保留');
  e.scrollTouch(0);offset=153.4;e.settleScrollRange();finishes.shift()();
  assert(e.switchingMinHeight===839 && events.length===1,'手指接管和旧回调均不会突然缩短正文');
  e.scrollTouch(1);
  assert(events[1].join()==='checkin-editor-body,true' && e.switchingMinHeight===839,
    '触摸结束仍越过新底部，只请求平滑回到有效范围');
  offset=118.9;e.settleScrollRange();
  assert(!e.switchingMinHeight && events.length===2,'回到真实底部后释放临时高度，不产生第二段回滚');
}
{
  const daily=newEditor(newItem({id:'',name:'运动'}));
  const original=daily.draftState();
  assert(!daily.optionsVisible && !daily.recognitionHint() && daily.ruleTitle()==='每天',
    '普通名称默认每天，不暴露额外的编号或日期操作');
  let p=openPanel(daily);
  p.frequencyFromView('monthly',true);p.changeAmount('28');
  assert(!p.canStep(1) && p.canStep(-1) && !p.validation(), '每月28次禁用加号');
  p.frequencyFromView('weekly',true);p.changeAmount('5');
  p.frequencyFromView('monthly',true);
  assert(p.amount==='28' && daily.draftState()===original, '每月28次切换每周后再切回不被截断成6次，主表单仍是原值');
  p.changeAmount('100');p.done();daily.save();
  assert(p.amount==='100' && p.validation().includes('1 至 28') && !daily.submitted && daily.optionsActive,
    '输入100不会被截为有效的10次或静默保存28次，面板打开时主保存也被拦截');
  p.stepFromView(-1);
  assert(p.amount==='28' && !p.validation(),'越界后点减号回到合法上限');
  p.frequencyFromView('weekly');p.done();
  assert(p.validation().includes('星期') && daily.optionsVisible, '未选星期时禁止确认');
  for(const d of [0,2,5]) p.toggleDay(d);
  p.frequencyFromView('weekly',true);
  assert(p.amount==='5','切换固定日不会覆盖每周次数');
  p.changeAmount('');p.done();
  assert(p.validation().includes('1 至 6') && daily.optionsActive,'空次数不被当作1次保存');
  p.stepFromView(1);
  assert(p.amount==='1' && !p.canStep(-1) && p.canStep(1), '空值步进从1开始且不能再减');
  p.changeAmount('6');
  assert(p.canStep(-1) && !p.canStep(1), '每周6次禁用加号');
  p.stepFromView(1);
  assert(p.stepButtonSize() === 40 && p.amount === '6', '目标按钮为 40 vp，达到上限后的加号回调不会越界');
  p.frequencyFromView('monthly',true);p.changeAmount('6');
  assert(p.canStep(1), '每月6次可继续增加次数');
  p.changeAmount('28');p.frequencyFromView('weekly',true);
  for(const value of ['0','7','99']) {
    p.changeAmount(value);
    assert(p.validation().includes('1 至 6'),'越界时可见具体上限并阻止提交');
  }
  p.changeAmount('3');p.carryOver=true;p.quotaPinned=false;p.done();
  assert(!daily.error && daily.ruleTitle()==='每周 3 次' && daily.ruleDetails()==='按次数 · 未完成顺延' &&
    daily.candidate().carryOver && !daily.candidate().quotaPinned && !daily.submitted,'按次数完成后回填目标和开关，不保存计划');
  p=openPanel(daily);p.frequencyFromView('weekly');
  assert(p.weekdays.join()==='0,2,5','固定星期的选择往返不丢失');
  p.done();
  assert(daily.ruleTitle()==='每周 3 天' && daily.ruleDetails()==='周二、周五、周日' && !daily.candidate().carryOver,
    '星期按周一到周日排序，不提交隐藏的顺延');
  p=openPanel(daily);p.frequencyFromView('monthly',true);
  assert(p.amount==='28' && p.carryOver && !p.quotaPinned,'已完成并重开面板后保留每月目标和开关');
  p.frequencyFromView('monthly');p.done();
  assert(p.validation().includes('日期') && daily.optionsActive, '每月未选日期不能完成');
  for(const d of [30,31,30,1,15]) p.toggleDay(d);
  assert(p.monthDays.join()==='31,1,15' && !daily.monthDays.length, '勾选、反选月末日期不会提前污染主表单');
  p.done();
  assert(daily.ruleDetails()==='1、15、31 日' && daily.ruleTitle()==='每月 3 天','每月日期概览可回读');
  p=openPanel(daily);p.frequencyFromView('daily');p.done();
  assert(!daily.quotaMode && !daily.optionsActive && daily.candidate().quota===0 && daily.draftState()===original,
    '恢复每天时不提交隐藏的次数目标，未保存状态还原');
  const fixed=newEditor(newItem({frequency:'weekly',weekdays:[1,2,3,4,5]}));
  assert(!fixed.optionsVisible && fixed.ruleDetails()==='周一至周五','编辑已有工作日计划先显示摘要');
  const monthly = newEditor(newItem({frequency:'monthly',quota:12,carryOver:true}));
  p=openPanel(monthly);p.frequencyFromView('weekly',true);p.changeAmount('4');p.carryOver=false;p.cancel();
  p=openPanel(monthly);
  assert(p.amount==='12' && p.carryOver && p.frequency==='monthly','取消还原月目标和顺延开关');
  p.frequencyFromView('weekly',true);
  assert(p.amount==='3','取消过的周目标不会变成下次打开时的默认设置');
  p.cancel();
}
// 同一半模态内的二级页面进退执行真实 showModal，不替换其动画闭包。
const navigation = newView(); update(navigation, 'CHECKIN_SAVE', { checkIn: newItem() });
const sheetEvents = []; navigation.onSheetChange = shown => sheetEvents.push(shown);
navigation.openDetail(navigation.itemById('reading'));
navigation.focusedInput = 'old-input'; navigation.pressedButton = 'old-button'; navigation.actionError = 'old-error';
const beforeEditAnimation = navigation.testAnimations || 0; navigation.editSelected();
assert(navigation.modal === 'editor' && navigation.sheetShown && navigation.editorItem.id === 'reading' && navigation.testAnimations === beforeEditAnimation + 1, '详情进入编辑只推进同一弹层的动画子页');
assert(!navigation.focusedInput && !navigation.pressedButton && !navigation.actionError && sheetEvents.length === 1, '子页进退清除旧焦点与错误，不重复开关原生弹层');
const invalidSave = navigation.saveItem(newItem({ name: '' }));
assert(!!invalidSave && navigation.modal === 'editor' && navigation.sheetShown, '编辑校验失败返回错误并保留当前页面');
const editedItem = navigation.selected().clone(); editedItem.name = '复习单词289-298';
const saved = navigation.saveItem(editedItem);
assert(saved === '' && navigation.modal === 'detail' && navigation.sheetShown && navigation.selected().name === '复习单词289-298', '已有计划保存成功通过动画返回详情且保持弹层');
const stableData = JSON.stringify(navigation.data); const selectedStats = navigation.selectedStats; const overallStats = navigation.overallStats;
const beforeListAnimation = navigation.testAnimations; navigation.switchList(true);
assert(navigation.showAll && navigation.listDirection === 1 && navigation.testAnimations === beforeListAnimation + 1, '列表切换通过真实动画仅更新内容选择状态');
assert(navigation.modal === 'detail' && navigation.selectedId === 'reading' && navigation.sheetShown && sheetEvents.length === 1 && JSON.stringify(navigation.data) === stableData && navigation.selectedStats === selectedStats && navigation.overallStats === overallStats, '列表切换不关闭弹层、不更改业务数据或重新计算统计');
navigation.switchList(true);
assert(navigation.testAnimations === beforeListAnimation + 1, '重复选择相同列表不启动多余动画');
navigation.switchList(false);
assert(!navigation.showAll && navigation.listDirection === -1, '反向列表切换仅改变内容方向和选择');
navigation.openBackfill();
assert(navigation.modal === 'timeline' && navigation.recordKey === '2026-10-25' && navigation.sheetShown, '详情补卡入口选最近漏卡日期并推进同一弹层');
const futureError = navigation.backfill('2026-10-27', '未来');
assert(!!futureError && navigation.modal === 'timeline' && navigation.sheetShown && JSON.stringify(navigation.data) === stableData, '补卡未来日期返回错误且保留补卡页和数据');
const beforeBackAnimation = navigation.testAnimations; navigation.backToDetail();
assert(navigation.modal === 'detail' && navigation.testAnimations === beforeBackAnimation + 1 && navigation.sheetShown, '二级返回执行showModal动画并保留详情弹层');
navigation.closeSheet();
assert(!navigation.sheetShown && sheetEvents.at(-1) === false, '右侧关闭入口真正关闭整张弹层');
const creating = newView(); creating.openNew();
assert(creating.saveItem(newItem({ id: 'new-created' })) === '' && !creating.sheetShown && creating.data.checkIns.length === 1, '新建保存仍关闭编辑弹层，不进入不存在的详情来源');
const ordinary = new model.Task(); ordinary.id = 'ordinary'; ordinary.text = instance.selected().name;
instance.data.todayTasks.push(ordinary);
instance.openDetail(instance.selected());
instance.testDialogIndex = 0;
await instance.confirmAction('CHECKIN_DELETE', '删除', '测试', '完成');
assert(instance.sheetShown && instance.data.checkIns.length === 1, '取消永久删除保留计划与详情页面');
instance.testDialogIndex = 1;
await instance.confirmAction('CHECKIN_DELETE', '删除', '测试', '完成');
assert(instance.data.checkIns.length === 0 && instance.data.checkInRecords.length === 0, '真实删除确认方法永久清除计划和全部周期记录');
assert(!instance.sheetShown && !instance.selectedId && !instance.recordKey, '永久删除成功关闭弹层并清理已失效的选中内容');
assert(instance.data.todayTasks.length === 1 && instance.data.todayTasks[0].id === 'ordinary', '永久删除关联日程保留同名普通日程');
assert(instance.totalFromView('overall').includes('累计目标 0 次'), '永久删除后同一页面统计归零');

// 详情「结束打卡」：二次确认后收入历史打卡，周期快照保留，弹层关闭。
const management = builderSource('managementSection');
const compactMenu = newView();
compactMenu.getUIContext = () => ({ fp2px: v => v * 3, px2vp: v => v / 3 });
assert(management.includes('.width(this.managementWidth())') && compactMenu.managementWidth() === 120 &&
  builderSource('menuLabel').includes('minHeight: 46') && builderSource('menuLabel').includes('.justifyContent(FlexAlign.Center)'),
  '管理菜单按图标及四字操作收宽，保留整行触控高度');
assert(builderSource('menuLabel').includes(".width('100%')") &&
  builderSource('menuLabel').includes('.padding({ left: 8, right: 12 })'),
  '图标与文字统一向左校正 2vp，整行仍可点击');
compactMenu.getUIContext = () => ({ fp2px: v => v * 4.5, px2vp: v => v / 3 });
assert(compactMenu.managementWidth() === 150, '字号放大时菜单为四字操作名增加对应宽度');
assert(builderSource('manageMenu').includes('.bindMenu(this.managementSection()') && builderSource('detailHeader').includes('this.manageMenu()') &&
  !builderSource('sheetDetailBodyScroll').includes('managementSection') && !management.includes('补卡'),
  '右上角原生菜单管理计划，详情滚动正文不再堆叠按钮，补卡不混入计划管理');
const more = builderSource('manageMenu');
assert(more.includes("icon: 'more'") && more.includes("id('checkin-management-toggle')") &&
  more.includes(".accessibilityText('计划管理')") && more.includes('.width(44).height(44)') &&
  builderSource('detailHeader').includes('MaterialButtonScope') && more.includes('PlanerControlModifier') &&
  !more.includes("Text('管理')") && !more.includes("icon: 'down'"),
  '计划管理为与关闭按钮等大的中性更多图标，保留读屏名称与菜单热区');
const moreIcon = readFileSync(path.join(project,'entry/src/main/ets/components/PlanerIcon.ets'),'utf8');
const dots = readFileSync(path.join(project,'entry/src/main/resources/base/media/ellipsis_horizontal.svg'),'utf8');
const centers = [...dots.matchAll(/<circle cx="(\d+)" cy="(\d+)"/g)].map(m => [Number(m[1]),Number(m[2])]);
assert(moreIcon.includes("case 'more': return $r('app.media.ellipsis_horizontal')") &&
  centers.length===3 && centers.every(p => p[1]===centers[0][1]) &&
  centers[1][0]>centers[0][0] && centers[2][0]-centers[1][0]===centers[1][0]-centers[0][0],
  '更多入口使用等间隔的横向三点，避免系统 more 对应的四格图标');
assert(management.includes("'结束打卡'") && management.includes("'checkin-end'") && management.includes('CHECKIN_END'), '详情管理区把永久删除入口替换为结束打卡');
assert(!management.includes('checkin-delete') && !management.includes('CHECKIN_DELETE'), '详情页不再提供永久删除打卡入口');
assert(/!this\.selected\(\)\.deleted && !this\.selected\(\)\.endedDate/.test(viewSource), '已结束计划不再显示计划管理区');
const ending = newView();
update(ending, 'CHECKIN_SAVE', { checkIn: newItem({ autoIncrement: true }) });
ending.openDetail(ending.data.checkIns[0]);
ending.testDialogIndex = 0;
await ending.confirmAction('CHECKIN_END', '结束', '测试', '完成');
assert(ending.sheetShown && ending.data.checkIns[0].endedDate === '' && !ending.data.checkIns[0].paused, '取消结束保留详情页面与进行中状态');
ending.testDialogIndex = 1;
await ending.confirmAction('CHECKIN_END', '结束', '测试', '完成');
assert(ending.data.checkIns[0].endedDate === '2026-10-26' && ending.data.checkIns[0].paused, '确认结束标记结束日并转为暂停');
assert(ending.data.checkInRecords.length === 1 && ending.data.checkIns.length === 1, '结束保留计划与全部周期快照，不做永久删除');
assert(!ending.sheetShown && !ending.selectedId && !ending.recordKey, '结束成功关闭弹层并清理已失效的选中内容');
assert(ending.totalFromView('overall').includes('累计目标 0 次'), '结束后整体统计不再计入已结束计划');
assert(checkInEngine.previewCheckInRestore(ending.data, 'reading') !== undefined, '结束后的计划可以生成恢复预览');
assert(ending.active().length === 0 && ending.paused().length === 0 && ending.todayItems().length === 0, '已结束计划不再出现在进行中、已暂停或今日打卡分区');
ending.requestedItemId = 'reading'; ending.openRequestedItem();
assert(!ending.sheetShown && ending.testToasts.at(-1).includes('历史打卡'), '失效的已结束详情入口提示恢复位置');
const oldEditor = newView();
update(oldEditor, 'CHECKIN_SAVE', {checkIn: newItem()});
oldEditor.openDetail(oldEditor.data.checkIns[0]); oldEditor.editSelected();
oldEditor.data = initialData();
assert(oldEditor.saveItem(oldEditor.editorItem) && !oldEditor.data.checkIns.length && oldEditor.sheetShown,
  '编辑期间移除计划不能通过旧表单意外新建');
const arriving = newView();
update(arriving, 'CHECKIN_SAVE', {checkIn: newItem({startDate: '2026-10-27'})});
assert(!arriving.canActToday('reading'), '尚未开始的计划无打卡入口');
update(arriving, 'ROLLOVER_TO', {key: '2026-10-27'});
assert(arriving.canActToday('reading'), '同一 ID 到开始日后可打卡');
update(arriving, 'CHECKIN_PAUSE', {id: 'reading'});
assert(!arriving.canActToday('reading'), '暂停后同一 ID 不保留打卡入口');

// 从日程进入详情：进度目标只作用于该期，而不是今天 / 下一有效周期。
const targetedView = newView();
update(targetedView, 'CHECKIN_SAVE', { checkIn: newItem({ startDate: '2026-10-20', autoIncrement: true }) });
targetedView.data.checkInRecords.push(Object.assign(new checkInModel.CheckInRecord(), {
  itemId: 'reading', key: '2026-10-22', status: 'ready', name: '背单词289-298'
}));
targetedView.requestedItemId = 'reading';
targetedView.requestedKey = '2026-10-22';
targetedView.openRequestedItem();
assert(targetedView.modal === 'detail' && targetedView.progressKey === '2026-10-22', '从某期日程进入详情时记录该期作为进度目标');
assert(targetedView.focusedPeriod()[0].key==='2026-10-22' &&
  !targetedView.adjacentPeriods().some(row=>row.key==='2026-10-22'),'首页进入先显示所选期，附近记录不重复展示');
targetedView.openDetail(targetedView.data.checkIns[0]);
assert(targetedView.focusedPeriod()[0].key===targetedView.today() &&
  !targetedView.adjacentPeriods().some(row=>row.key===targetedView.today()),'打卡列表进入优先今天并在下方仅展示附近记录');
assert(targetedView.progressKey === '', '从列表打开同一计划时清除历史期目标，回退到常规周期');
targetedView.requestedKey = '2026-10-22';
targetedView.openRequestedItem();
assert(targetedView.progressKey === '2026-10-22', '再次从该期日程进入时恢复该期目标');
const targetedSaved = targetedView.saveItem(targetedView.data.checkIns[0], 50, targetedView.progressKey);
assert(targetedSaved === '' && targetedView.data.checkInRecords.find(value => value.key === '2026-10-22').progress === 50, '保存时把指定期数传给共享 reducer，只写该期进度');
assert(targetedView.data.todayTasks.some(value => value.checkInKey === '2026-10-22' && value.progress === 50), '该期延期的日程同步显示 50% 进度');

// 旧数字列迁移通过真实 normalizeData 验证，防止新版文本逻辑重写历史数值。
const legacy = initialData();
legacy.checkIns = [newItem({ name: '旧阅读', nameVersion: 0, useRange: true, rangeStart: 289, rangeEnd: 298, count: 10, autoIncrement: true })];
legacy.checkInRecords = [Object.assign(new checkInModel.CheckInRecord(), {
  itemId: 'reading', key: '2026-10-25', name: '旧阅读', nameVersion: 0, useRange: true,
  rangeStart: 279, rangeEnd: 288, status: 'completed'
})];
const history = new model.HistoryEntry(); history.date = '2026-10-25';
history.tasks = [Object.assign(new model.Task(), {
  id: 'linked', checkInId: 'reading', checkInKey: '2026-10-25', text: '旧显示', completed: true
})];
legacy.history = [history]; legacy.todayTasks = [ordinary.clone()];
const migrated = engine.normalizeData(JSON.parse(JSON.stringify(legacy)));
assert(migrated.checkIns[0].name === '旧阅读 289-298' && migrated.checkIns[0].step === 10, '旧独立范围只并入名称一次并保留每期数量');
assert(migrated.checkInRecords[0].rangeStart === 279 && migrated.checkInRecords[0].rangeEnd === 288 &&
  migrated.history[0].tasks[0].text === '旧阅读 279-288', '历史数字列保持原值且关联日程采用自己的周期快照');
assert(JSON.stringify(engine.normalizeData(JSON.parse(JSON.stringify(migrated)))) === JSON.stringify(migrated), 'JSON往返后二次迁移完全幂等不重复追加数字');
legacy.checkIns[0].name = '背单词289-298';
assert(engine.normalizeData(JSON.parse(JSON.stringify(legacy))).checkIns[0].name === '背单词289-298', '旧名称已有明确范围时迁移不追加重复数字');
legacy.checkIns[0].deleted = true;
const purged = engine.normalizeData(JSON.parse(JSON.stringify(legacy)));
assert(purged.checkIns.length === 0 && purged.checkInRecords.length === 0 && purged.history.length === 0 &&
  purged.todayTasks.length === 1 && purged.todayTasks[0].id === 'ordinary', '旧版删除标记迁移清理全部关联数据并保留普通任务');


// 未来预测与历史入口都执行真实组件方法，不创建临时未来日程。
const chronology = newView();
update(chronology, 'CHECKIN_SAVE', { checkIn: newItem({ autoIncrement: true }) });
const chronologyEvents = []; chronology.onSheetChange = shown => chronologyEvents.push(shown);
chronology.openDetail(chronology.itemById('reading'));
const chronologyBefore = JSON.stringify(chronology.data);
const descendingBefore = chronology.selectedTimeline.map(record => record.key).join(',');
assert(chronology.selectedFutureTimeline.length === 3 && chronology.timelineRecord('2026-10-27').name === '背单词299-308', '详情只预取近期日期，未来编号来自引擎投影');
assert(chronology.recordContentFromView('2026-10-28') === '背单词309-318' &&
  chronology.recordStatusFromView('2026-10-28') === '未来计划', '真实未来行按日期显示推算内容与未来状态');
const orderedKeys = chronology.adjacentPeriods().map(record => record.key);
assert(orderedKeys.join(',') === '2026-10-24,2026-10-25,2026-10-27' && chronology.selectedTimeline.map(r=>r.key).join(',')===descendingBefore,
  '近期记录不重复今天，按时间顺序显示且不修改过去缓存');
assert(chronology.selectedStats.missedDates.join(',')==='2026-10-24,2026-10-25' && JSON.stringify(chronology.data)===chronologyBefore,
  '统计提取完整漏打日，只读不落盘');
chronology.toggleHistory('2026-10-27'); chronology.toggleHistory('2026-10-26');
chronology.toggleHistory('2026-10-23');
assert(chronology.modal === 'detail' && !chronology.recordKey,'历史操作拒绝未来、今天和计划开始前日期');
chronology.previewFromView('2026-10-24');
assert(chronology.modal === 'timeline' && chronology.recordKey === '2026-10-24' && chronology.sheetShown &&
  JSON.stringify(chronology.data) === chronologyBefore,'无快照跳到选中日期填写，不伪造打卡');
chronology.backfill('2026-10-24','背单词269-278');
assert(chronology.timelineRecord('2026-10-24').status === 'completed' && chronology.timelineRecord('2026-10-24').backfilled &&
  chronology.timelineRecord('2026-10-24').name === '背单词269-278' && chronology.selectedStats.missedDates.length===1,
  '时间线补卡后累计与漏打日期同步');
chronology.backToDetail();
chronology.previewFromView('2026-10-24');
assert(chronology.modal==='timeline' && chronology.recordKey==='2026-10-24' && chronology.timelineRecord('2026-10-24').status==='completed',
  '已完成行点按仅查看当日，不能意外撤销');
chronology.undo('reading','2026-10-24'); chronology.backToDetail();
assert(chronology.timelineRecord('2026-10-24').status==='ready' && chronology.timelineRecord('2026-10-24').name==='背单词269-278',
  '撤销保留已确认的历史内容快照');
chronology.previewFromView('2026-10-24');
assert(chronology.timelineRecord('2026-10-24').status==='completed' && chronology.modal==='detail',
  '已有快照的历史日期可直接补卡，无需重复填写');
assert(chronology.selected().name==='背单词289-298' && chronology.data.futureTasks.length===0,
  '历史补卡撤销往返不改变当前编号或创建未来日程');
const weeklyHistory = newView();
update(weeklyHistory, 'CHECKIN_SAVE', { checkIn: newItem({ frequency: 'weekly', weekdays: [1, 3], startDate: '2026-10-01' }) });
weeklyHistory.openDetail(weeklyHistory.itemById('reading')); weeklyHistory.toggleHistory('2026-10-25');
assert(weeklyHistory.modal === 'detail' && !weeklyHistory.recordKey, '过去非频率周期不触发补卡输入或改变页面');
const advanceAnimations = chronology.testAnimations || 0; const advanceSheetEvents = chronologyEvents.length;
const currentNameBeforeAdvance = chronology.selected().name;
const tasksBeforeAdvance = JSON.stringify([chronology.data.todayTasks, chronology.data.futureTasks, chronology.data.history]);
chronology.previewFromView('2026-10-28');
assert(!chronology.actionError && chronology.timelineRecord('2026-10-28').advanced &&
  chronology.recordContentFromView('2026-10-28') === '背单词309-318', '真实提前动作保存该日期名称快照并刷新未来行');
assert(chronology.modal === 'detail' && chronology.sheetShown && chronologyEvents.length === advanceSheetEvents &&
  (chronology.testAnimations || 0) === advanceAnimations && chronology.selectedId === 'reading', '提前打卡留在详情，不重开弹层或触发子页跳转');
assert(JSON.stringify([chronology.data.todayTasks, chronology.data.futureTasks, chronology.data.history]) === tasksBeforeAdvance &&
  chronology.selected().name === currentNameBeforeAdvance, '提前完成不生成未来日程，也不改变今日任务和当前数字');
const afterAdvance = JSON.stringify(chronology.data);
assert(chronology.recordStatusFromView('2026-10-28') === '已提前打卡' && !!chronology.advance('2026-10-28') &&
  JSON.stringify(chronology.data) === afterAdvance, '未来完成状态立即更新且重复提前操作被拒绝');
assert(!!chronology.advance('2026-10-26') && JSON.stringify(chronology.data) === afterAdvance, '提前动作拒绝今天及过去的入口误用');
chronology.undo('reading','2026-10-28');
const undoneFuture = chronology.timelineRecord('2026-10-28');
assert(!chronology.actionError && undoneFuture.status === 'ready' && !undoneFuture.advanced && !undoneFuture.completedAt &&
  chronology.recordStatusFromView('2026-10-28') === '未来计划', '时间线撤销提前完成后立即刷新未来行');
assert(undoneFuture.name === '背单词309-318' && chronology.data.checkInRecords.filter(record =>
  record.itemId === 'reading' && record.key === '2026-10-28').length === 1, '撤销保留同一期名称快照且没有重复周期');
assert(JSON.stringify([chronology.data.todayTasks, chronology.data.futureTasks, chronology.data.history]) === tasksBeforeAdvance &&
  chronology.selected().name === currentNameBeforeAdvance && chronology.metricFromView('selected', 'completed') === '1 次',
  '未来撤销不生成或移动日程，不改变当前名称和截至今天的统计');
assert(chronology.modal === 'detail' && chronology.sheetShown && chronologyEvents.length === advanceSheetEvents &&
  (chronology.testAnimations || 0) === advanceAnimations, '未来撤销留在原时间线，不触发弹层或页面进退');
chronology.previewFromView('2026-10-28');
assert(chronology.timelineRecord('2026-10-28').status === 'completed' && chronology.timelineRecord('2026-10-28').advanced &&
  chronology.timelineRecord('2026-10-28').name === undoneFuture.name && chronology.data.checkInRecords.filter(record =>
  record.itemId === 'reading' && record.key === '2026-10-28').length === 1, '撤销后第三次点击重新提前完成原周期，不增加记录');
assert(JSON.stringify([chronology.data.todayTasks, chronology.data.futureTasks, chronology.data.history]) === tasksBeforeAdvance &&
  chronology.selected().name === currentNameBeforeAdvance, '未来完成撤销往返始终保持日程隔离和当前进度');
const pausing = newView();
for (const id of ['a', 'b', 'c']) update(pausing, 'CHECKIN_SAVE', { checkIn: newItem({ id, name: id, startDate: '2026-10-26' }) });
pausing.openDetail(pausing.itemById('b'));
pausing.progressKey = pausing.today();
assert(pausing.focusedPeriod()[0].key === pausing.today() && pausing.nextAdvanceDate() === '2026-10-27', '从当天日程打开详情显示本期和下一可提前日期');
const pauseAnimationCount = pausing.testAnimations || 0;
pausing.pauseSelected();
assert(pausing.selected().paused && pausing.heroLabel() === '恢复打卡' &&
  !pausing.testDialogs && pausing.modal === 'detail' && pausing.sheetShown, '暂停直接执行且显示恢复打卡，不请求确认或离开详情');
assert(!pausing.focusedPeriod().length && !pausing.adjacentPeriods().some(r => r.key === pausing.today()) &&
  !pausing.nextAdvanceDate(), '从日程入口暂停后不显示已收回的完成按钮，也不推荐未来日期');
pausing.pauseSelected();
assert(pausing.focusedPeriod()[0]?.key === pausing.today(), '恢复后重新显示对应日期的打卡操作');
assert(!pausing.selected().paused && !pausing.testDialogs && pausing.todayItems().map(item => item.id).join(',') === 'a,b,c' &&
  (pausing.testAnimations || 0) === pauseAnimationCount, '再次点击恢复计划，无确认且恢复今日原有顺序');
assert(!viewSource.includes('CHECKIN_SKIP') && !builderSource('recordRow').includes('跳过'), '打卡视图移除跳过操作，未完成周期保留在时间线');

// 前后台保护执行 Index 的真实读取、派发和持久化方法；只替换磁盘、动画与卡片服务。
const indexPath = path.join(project, 'entry/src/main/ets/pages/Index.ets');
const indexSource = readFileSync(indexPath, 'utf8');
function indexMethod(name) {
  const match = new RegExp('  private (?:async )?' + name + '\\(').exec(indexSource);
  if (!match) throw new Error('缺少 Index 方法：' + name);
  const end = indexSource.indexOf('\n  }', match.index);
  if (end < 0) throw new Error('Index 方法边界已变化：' + name);
  return indexSource.slice(match.index, end + '\n  }'.length);
}
const indexContext = vm.createContext({
  FormSync: { addRequested: false }, TransferInbox: { pending: [] }, BackupFileError: class extends Error {},
  ...loadModel('GestureTransfer'), ...loadModel('GestureBatch'), ...loadModel('LocalBackup'),
  Materials: { confirmation: (_, options) => options },
  ...model, ...engine, ...checkInEngine,
  todayKey: () => '2026-10-26', setTimeout: cb => { indexContext.undoTimeout=cb; return 1; }, clearTimeout: () => { indexContext.undoTimeout=null; },
  Motion: { theme: () => ({}), spring: () => ({}) },
  console: { warn() {}, error() {} }
});
const indexClassSource = 'class IndexForegroundHarness {\n' +
  ['load', 'foregroundChanged', 'handleWidgetAdd', 'adoptExternalChange', 'checkDate', 'dispatch', 'persist', 'retrySave',
    'offerArchiveUndo', 'clearArchiveUndo', 'undoRecentArchive',
    'manageBackup', 'selectedScheduleLink', 'receiveTransfers', 'confirmDelete', 'deleteEditingTask',
    'historyMembership','endedPlanMembership','clearHistory','confirmRestoreCheckIn',
    'confirmDeleteEndedCheckIn','clearCheckInHistory'].map(indexMethod).join('\n') +
  '\n}\nglobalThis.IndexForegroundHarness = IndexForegroundHarness;';
vm.runInContext(transpile(indexClassSource, indexPath), indexContext, { filename: indexPath });
function newIndexForeground() {
  const result = new indexContext.IndexForegroundHarness();
  Object.assign(result, {
    context: {}, palette: {}, ready: true, saving: false, saveRevision: 0, saveError: '',
    foregroundSyncPending: false, sheetShown: true, checkInSheetShown: true,
    dragId: '', dragIsGroup: false, splitRatio: 0.45, events: [], deferredSaves: [],
    readError: false, deferSave: false, data: initialData()
  });
  result.diskRaw = JSON.stringify(result.data);
  result.resetDrag = () => { result.dragId = ''; result.dragIsGroup = false; };
  result.updatePalette = () => { result.events.push({ type: 'palette' }); };
  result.restoreAnchor = () => {};
  result.messages = [];
  result.checkInFeedback = text => { result.messages.push(text); };
  result.initializeTutorial = () => {};
  result.syncForm = () => { result.events.push({ type: 'form' }); };
  result.getUIContext = () => ({ animateTo: (_options, callback) => callback(),
    getPromptAction: () => ({showDialog: async options => {result.dialog=options;return {index:result.choice};}}) });
  result.storage = {
    snapshot: result.diskRaw,
    adopt(raw) { this.snapshot = raw; this.conflictRaw = ''; },
    readRaw: async () => {
      result.events.push({ type: 'read' });
      if (result.readError) throw new Error('模拟卡片文件读取失败');
      return result.diskRaw;
    },
    save: async (_context, data, confirmed, allowMerge) => {
      const serialized = JSON.stringify(data);
      result.events.push({ type: 'save', serialized, confirmed, allowMerge });
      if (result.failSave) throw new Error('模拟保存失败');
      if (result.deferSave) await new Promise(resolve => {
        result.deferredSaves.push(() => { result.diskRaw = serialized; resolve(); });
      });
      else result.diskRaw = serialized;
      result.storage.adopt(serialized);
    }
  };
  // 包装只记录调用顺序，内部仍执行从 Index 提取的原方法。
  const checkDate = result.checkDate.bind(result);
  result.checkDate = () => { result.events.push({ type: 'date' }); return checkDate(); };
  const dispatch = result.dispatch.bind(result);
  result.dispatch = value => {
    result.events.push({ type: 'dispatch', action: value.type, serialized: JSON.stringify(result.data) });
    return dispatch(value);
  };
  return result;
}
const flushMicrotasks = () => new Promise(resolve => setImmediate(resolve));
{
  const page = newIndexForeground();
  for (const text of ['计划甲','计划乙','计划丙']) page.dispatch(action('ADD_TASK',{section:'future',text,dueDate:'2026-10-30'}));
  const id = page.data.futureTasks[1].id;
  page.dispatch(action('EDIT_TASK',{section:'future',id,text:'计划乙',progress:40,dueDate:'2026-10-30'}));
  page.dispatch(action('COMPLETE_FUTURE',{id}));
  assert(page.archiveUndo.id===id && page.archiveUndo.toIndex===1 && page.data.futureTasks.length===2, '勾选后提示最近一次归档并记录原位置');
  const stale=page.archiveUndo;
  page.undoRecentArchive();page.undoRecentArchive();
  assert(!page.archiveUndo && page.data.futureTasks.length===3 && page.data.futureTasks[1].id===id &&
    page.data.futureTasks[1].progress===40 && !page.data.history.length, '双点快捷撤销只恢复一项，保留排序和原进度');
  page.dispatch(action('EDIT_TASK',{section:'future',id,text:'新名称',progress:100,dueDate:'2026-10-30'}));
  assert(page.archiveUndo.text==='新名称' && page.data.history[0].tasks[0].id===id, '编辑进度完成时也提供撤销');
  stale.key='stale-token';
  assert(page.dispatch(stale) && page.data.history.length===1 && page.data.futureTasks.length===2,'过期提示不能撤销另一次归档');
  indexContext.undoTimeout();
  assert(!page.archiveUndo && page.data.history.length===1, '提示超时只隐藏入口，历史记录仍保留');
}
{
  const cold = newIndexForeground();
  cold.ready = false;
  let rejectRead;
  let reads = 0;
  cold.storage.load = () => { reads++; return new Promise((_, reject) => { rejectRead = reject; }); };
  const start = cold.load(); await cold.load();
  assert(cold.loading && !cold.ready && reads === 1, '加载期间重复请求只发起一次文件读取');
  rejectRead(new Error('模拟读取失败')); await start;
  assert(!cold.loading && !cold.ready && cold.loadError && !cold.events.length, '加载失败进入可重试错误页且从未保存空数据');
  cold.storage.load = async () => initialData();
  await cold.load(); await flushMicrotasks();
  assert(cold.ready && !cold.loadError && !cold.loading && cold.events.some(e => e.type === 'save'), '重试成功后重新同步周期并落盘');
}
{
  const page = newIndexForeground();
  const before = page.data;
  indexContext.selectBackup = async () => null;
  await page.manageBackup(true);
  assert(!page.backupBusy && page.data === before && !page.messages.length, '关闭文件选择器保持原数据且不显示成功');
  indexContext.selectBackup = async () => { throw new Error('无权限'); };
  await page.manageBackup(true);
  assert(!page.backupBusy && page.data === before && page.messages.at(-1).includes('导入未完成'), '文件选择失败解除占用且提示错误');
  indexContext.selectBackup = async () => { throw new indexContext.BackupFileError('请检查读取权限'); };
  await page.manageBackup(true);
  assert(page.messages.at(-1) === '请检查读取权限', '备份服务区分访问拒绝和文件内容错误');
  indexContext.selectBackup = async () => engine.reduce(initialData(), action('ADD_TASK', {section:'today',text:'备份内容'}));
  page.choice = 0; await page.manageBackup(true);
  assert(page.data === before && !page.events.length, '恢复确认取消不改动内存和磁盘');
  page.choice = 1; page.failSave = true;
  await Promise.all([page.manageBackup(true),page.manageBackup(true)]);
  assert(page.saveError && page.restorePending && page.messages.at(-1).includes('尚未保存') &&
    page.events.filter(e => e.type === 'save').length === 1, '重复恢复请求只执行一次，落盘失败不提示成功');
  page.failSave = false; await page.retrySave();
  assert(!page.restorePending && !page.saveError && JSON.parse(page.diskRaw).todayTasks[0].text === '备份内容' &&
    page.events.filter(e => e.type === 'save').every(e => !e.allowMerge), '整份恢复及重试均不自动拼接外部勾选');
  indexContext.exportBackup = async () => false;
  page.messages = []; await page.manageBackup(false);
  assert(!page.messages.length, '取消导出无成功提示');
  indexContext.exportBackup = async () => true;
  await page.manageBackup(false);
  assert(page.messages.at(-1) === '备份已导出', '导出成功后再提示结果');
}
{
  const sender = newIndexForeground();
  sender.selectedTask = Object.assign(new model.Task(), {id:'shared',text:'旧文字'});
  sender.data.futureTasks.push(Object.assign(sender.selectedTask.clone(), {text:'新文字',dueDate:'2026-10-30'}));
  const link = sender.selectedScheduleLink();
  const decoded = indexContext.decodeTransfer(link);
  assert(decoded.task.text === '新文字' && decoded.section === 'future', '发送读取同 ID 最新日程和当前分区');
  sender.data.futureTasks = [];
  let missing = false;
  try { sender.selectedScheduleLink(); } catch { missing = true; }
  assert(missing, '已归档的旧日程不再从编辑页发出');
  const receiver = newIndexForeground();
  indexContext.TransferInbox.pending.push('bad', link, link);
  receiver.backupBusy = true;
  await receiver.receiveTransfers();
  assert(indexContext.TransferInbox.pending.length === 3, '选择备份期间延后处理隔空接收');
  receiver.backupBusy = false;
  await Promise.all([receiver.receiveTransfers(),receiver.receiveTransfers()]);
  assert(receiver.data.futureTasks.length === 1 && !receiver.importing && !indexContext.TransferInbox.pending.length &&
    receiver.messages.join('|') === '无法读取传来的内容|已添加到日程|本机已有此项',
    '坏链接不阻塞队列，重复到达只导入一项并逐条提示');
}
const widgetPage = newIndexForeground();
{
  const page = newIndexForeground();
  page.data = engine.reduce(initialData(), action('ADD_TASK',{section:'today',text:'可删除的日程'}));
  page.selectedTask = page.data.todayTasks[0]; page.modal = 'edit';
  page.closeModal = () => { page.sheetShown = false; };
  page.choice = 0; await page.deleteEditingTask();
  assert(page.sheetShown && page.data.todayTasks.length === 1, '取消删除保留日程和编辑页');
  assert(page.dialog.message.includes('可删除的日程') && page.dialog.message.includes('不可恢复') &&
    page.dialog.buttons.map(button=>button.text).join()==='取消,永久删除',
    '常驻提示精简后，二次确认仍指明具体日程、删除后果和取消入口');
  page.choice = 1; await page.deleteEditingTask();
  assert(!page.sheetShown && !page.data.todayTasks.length, '确认删除生效后关闭原编辑页');
  page.sheetShown = true; await page.deleteEditingTask();
  assert(page.sheetShown && page.messages.at(-1).includes('移除'), '已归档或移除的旧确认不关闭草稿且告知原因');
  const historical = Object.assign(new model.HistoryEntry(), {date:'2026-10-24',tasks:[page.selectedTask]});
  page.data.history = [historical];
  page.choice = 0;
  assert(!await page.confirmDelete(page.selectedTask,historical.date) && page.data.history.length === 1,
    '取消单条删除保留历史日程');
  page.choice = 1;
  assert(await page.confirmDelete(page.selectedTask,historical.date) && !page.data.history.length,
    '确认单条删除后撤掉空日期分区');
  page.data.history = [historical];
  page.choice = 0; await page.clearHistory();
  assert(page.data.history.length === 1, '取消清空历史日程保留原记录');
  page.choice = 1; await page.clearHistory();
  assert(!page.data.history.length, '确认清空历史日程生效');
  assert(page.dispatch(action('RESTORE',{id:page.selectedTask.id,entryDate:historical.date,target:'today'})) &&
    !page.data.todayTasks.length, '已清空的历史日程不能再次恢复');
  assert(page.dispatch(action('TOGGLE_TODAY',{id:page.selectedTask.id})) &&
    page.dispatch(action('COMPLETE_FUTURE',{id:page.selectedTask.id})), '失效当日及未来日程勾选明确拒绝');
  page.data.currentDate = page.data.lastRolloverDate = '2026-10-25';
  page.data.history = [historical];
  page.data.todayTasks = [Object.assign(new model.Task(), {id:'midnight',text:'新归档',completed:true,completedDate:'2026-10-25'})];
  await page.clearHistory();
  assert(page.data.history.length === 2 && page.messages.at(-1).includes('重新确认'), '清空确认跨日时新归档不在旧授权内，需重新确认');
}
{
  const page = newIndexForeground();
  page.data = engine.reduce(initialData(),action('CHECKIN_SAVE',{checkIn:newItem()}));
  page.data = engine.reduce(page.data,action('CHECKIN_END',{id:'reading'}));
  const ended = page.data.checkIns[0];
  page.choice = 0; await page.confirmRestoreCheckIn(ended); await page.confirmDeleteEndedCheckIn(ended);
  await page.clearCheckInHistory();
  assert(page.data.checkIns[0].endedDate && !page.events.length, '历史打卡恢复、删除、清空取消时无数据动作');
  page.choice = 1; await page.confirmRestoreCheckIn(ended);
  assert(!page.data.checkIns[0].endedDate && !page.data.checkIns[0].paused, '确认恢复后计划重新启用');
  await page.confirmDeleteEndedCheckIn(ended);
  assert(page.data.checkIns.length === 1 && !page.data.checkIns[0].endedDate, '已经恢复的计划拒绝过时历史删除确认');
  page.dispatch(action('CHECKIN_END',{id:'reading'}));
  await page.confirmDeleteEndedCheckIn(page.data.checkIns[0]);
  assert(!page.data.checkIns.length && !page.data.checkInRecords.length, '确认永久删除移除历史打卡与周期');
  page.dispatch(action('CHECKIN_SAVE',{checkIn:newItem()}));
  page.dispatch(action('CHECKIN_END',{id:'reading'}));
  page.dispatch(action('CHECKIN_SAVE',{checkIn:newItem({id:'keep'})}));
  const clearing = page.clearCheckInHistory();
  page.dispatch(action('CHECKIN_END',{id:'keep'}));
  await clearing;
  assert(page.data.checkIns.length === 2 && page.messages.at(-1).includes('重新确认'), '清空确认期间新增的已结束计划也应受到保护');
  page.dispatch(action('CHECKIN_RESTORE',{id:'keep'}));
  await page.clearCheckInHistory();
  assert(page.data.checkIns.length === 1 && page.data.checkIns[0].id === 'keep', '确认清空只移除已结束计划');
}
const opens = [];
widgetPage.navigate = page => opens.push(page);
widgetPage.openEditor = section => opens.push(section);
indexContext.FormSync.addRequested = true;
widgetPage.handleWidgetAdd();
assert(!opens.length && !indexContext.FormSync.addRequested, '卡片新增不会覆盖已经打开的编辑面板');
widgetPage.sheetShown = widgetPage.checkInSheetShown = false;
indexContext.FormSync.addRequested = true;
widgetPage.handleWidgetAdd();
widgetPage.handleWidgetAdd();
assert(opens.join(',') === '0,today', '卡片新增请求只打开一次当日日程表单');
const foreground = newIndexForeground();
let cardData = engine.reduce(initialData(), action('CHECKIN_SAVE', { checkIn: newItem() }));
cardData = engine.reduce(cardData, action('CHECKIN_COMPLETE', { id: 'reading', key: '2026-10-26' }));
foreground.diskRaw = JSON.stringify(cardData);
await foreground.foregroundChanged();
await flushMicrotasks();
assert(foreground.data.checkInRecords[0].status === 'completed', '两种弹层打开时仍采纳卡片已完成状态');
const firstSync = foreground.events.find(event => event.type === 'dispatch');
assert(firstSync?.action === 'CHECKIN_SYNC' &&
  JSON.parse(firstSync.serialized).checkInRecords[0].status === 'completed' &&
  foreground.events.findIndex(event => event.type === 'read') < foreground.events.findIndex(event => event.type === 'date'),
  '读取并采纳卡片改动发生在日期检查和打卡同步之前');
assert(JSON.parse(foreground.events.find(event => event.type === 'save').serialized).checkInRecords[0].status === 'completed',
  '真实派发和持久化链路不会把卡片完成状态覆盖为旧值');
const sameData = foreground.data;
assert(await foreground.adoptExternalChange() === true && foreground.data === sameData, '相同磁盘快照返回成功且不替换内存数据');

const unavailable = newIndexForeground();
unavailable.context = undefined;
assert(await unavailable.adoptExternalChange() === false && unavailable.events.length === 0, '缺少上下文时明确读取失败且不访问存储');
unavailable.context = {}; unavailable.saving = true;
assert(await unavailable.adoptExternalChange() === false && unavailable.events.length === 0, '保存期间直接采纳请求返回失败且不读旧文件');

const failedRead = newIndexForeground();
failedRead.readError = true;
const beforeReadFailure = failedRead.data;
await failedRead.foregroundChanged();
await flushMicrotasks();
assert(failedRead.data === beforeReadFailure && failedRead.events.every(event => event.type === 'read'),
  '读取抛异常时不检查日期、不派发、不写盘或推送旧卡片数据');
const malformedRead = newIndexForeground();
malformedRead.diskRaw = '{invalid';
await malformedRead.foregroundChanged();
assert(malformedRead.events.every(event => event.type === 'read'), '文件解析失败同样中止后续同步与写入');
const emptyRead = newIndexForeground();
emptyRead.diskRaw = '';
await emptyRead.foregroundChanged();
assert(emptyRead.events.every(event => event.type === 'read'), '空文件读取不会触发旧内存持久化');
for (const raw of ['{}', 'null', '{"version":2}', '{"version":1,"settings":{}}']) {
  const broken = newIndexForeground();
  broken.diskRaw = raw;
  const original = broken.data;
  await broken.foregroundChanged();
  await flushMicrotasks();
  assert(broken.data === original && broken.diskRaw === raw && !broken.events.some(e => e.type === 'save'),
    '回前台拒绝不完整的 JSON，保留原文件与内存 ' + raw);
}
const dirty = newIndexForeground();
dirty.saveError = '模拟写入失败';
dirty.data = engine.reduce(dirty.data, action('ADD_TASK', { text: '未保存草稿' }));
dirty.diskRaw = JSON.stringify(cardData);
await dirty.foregroundChanged();
await flushMicrotasks();
assert(dirty.data.todayTasks[0].text === '未保存草稿' && dirty.saveError && dirty.diskRaw === JSON.stringify(cardData),
  '保存失败后回前台不以卡片文件覆盖内存，也不自动覆盖磁盘');

const delayed = newIndexForeground();
delayed.saving = true;
await delayed.foregroundChanged();
assert(delayed.foregroundSyncPending && delayed.events.length === 0, '已有保存未完成时记录待同步并跳过读取派发');
await delayed.persist();
await flushMicrotasks();
assert(delayed.events.filter(event => event.type === 'read').length === 1 &&
  delayed.events.filter(event => event.type === 'dispatch').length === 1, '最新保存完成后自动补做一次读取和打卡同步');
assert(!delayed.foregroundSyncPending && !delayed.saving, '补同步完成后清除待同步与保存状态');

const revisions = newIndexForeground();
revisions.deferSave = true;
const firstSave = revisions.persist();
const secondSave = revisions.persist();
await revisions.foregroundChanged();
revisions.deferredSaves[0]();
await firstSave;
assert(revisions.saving && revisions.foregroundSyncPending && !revisions.events.some(event => event.type === 'read'),
  '较早保存版本完成时不能提前恢复前台同步');
revisions.deferSave = false;
revisions.deferredSaves[1]();
await secondSave;
await flushMicrotasks();
assert(!revisions.foregroundSyncPending && revisions.events.filter(event => event.type === 'read').length === 1,
  '只有最新保存版本完成才解除延后状态并重新采纳磁盘数据');

console.log('25) 配额模式视图接线与分区置顶');
{
  const failed = newIndexForeground();
  failed.failSave = true;
  failed.dispatch(action('ADD_TASK', { text: '只提交一次' }));
  await flushMicrotasks();
  assert(failed.saveError && !failed.saving && !failed.events.some(e=>e.type==='form'), '落盘失败显示可重试提示且不推送未保存快照');
  failed.failSave = false;
  await Promise.all([failed.retrySave(), failed.retrySave()]);
  assert(!failed.saveError && JSON.parse(failed.diskRaw).todayTasks.length===1 &&
    failed.events.filter(e=>e.type==='save').length===2, '快速重复重试只保存一次，业务动作不重放');
}
for (const choice of [0,1,2]) {
  const page = newIndexForeground();
  page.choice = choice;
  page.saveError = '冲突';
  page.diskRaw = page.storage.conflictRaw = JSON.stringify(cardData);
  const prev = page.data;
  await page.retrySave();
  await flushMicrotasks();
  if (!choice) assert(page.data===prev && page.saveError && !page.events.length, '取消处理冲突保留双方的内容，不写文件');
  if (choice===1) assert(!page.saveError && page.data.checkInRecords[0]?.status==='completed', '选择载入文件采纳磁盘上的打卡进度');
  if (choice===2) assert(!page.saveError && page.events.find(e=>e.type==='save')?.confirmed===JSON.stringify(cardData) &&
    page.diskRaw===JSON.stringify(prev), '保存本页时传递确认过的磁盘版本');
}
{
  const page = newIndexForeground();
  const view = newView();
  page.data.currentDate = page.data.lastRolloverDate = '2026-10-25';
  const plan = newItem({frequency:'weekly', quota:3});
  page.data = engine.reduce(page.data, action('CHECKIN_SAVE', {checkIn: plan}));
  view.data = page.data;
  view.onAction = a => page.dispatch(a);
  const error = view.dispatch(action('CHECKIN_QUOTA_ADD', {id: plan.id, key:'2026-10-25'}), '已打卡');
  await flushMicrotasks();
  assert(error && !view.testToasts?.includes('已打卡') && !page.data.checkInRecords.length &&
    JSON.parse(page.diskRaw).lastRolloverDate==='2026-10-26','界面校验后跨日：拒绝向昨天加次数，仍保存跨日，不提示成功');
  assert(page.dispatch(action('ADD_TASK', {section:'future',text:'过期截止',dueDate:'2026-10-26'})) &&
    !page.data.futureTasks.length, '提交跨日后拒绝已到期的未来草稿');
  assert(page.dispatch(action('EDIT_TASK', {id:'missing',text:'过期编辑'})), '打开编辑后任务已离开列表，拒绝无目标保存');
}
const homeIndexSource = readFileSync(path.join(project, 'entry/src/main/ets/pages/Index.ets'), 'utf8');
const editorBlock = name => {
  const start=editorSource.indexOf('@Builder private '+name+'(');
  if (start<0) throw new Error('缺少编辑区 '+name);
  return editorSource.slice(start,editorSource.indexOf('\n  @Builder',start));
};
assert(editorBlock('nameSectionBody').includes('this.incrementSectionBody()') &&
  editorBlock('incrementSectionBody').includes('checkin-next-preview'),
  '递增设置和下一期预览跟随名称保留在第一张卡片');
const sections = [...editorBlock('editorBody').matchAll(/this\.(\w+)SectionBody\(\)/g)].map(hit=>hit[1]);
assert(sections.slice(0, 2).join()==='name,frequency', '先核对名称、重复频率，再设置日期和本期进度');
const periodBlock=editorBlock('progressSectionBody');
assert(['name','frequency','progress','group'].every(k=>editorBlock(k+'SectionBody').includes('left: 16, right: 16')) &&
  editorBlock('dateSectionBody').includes('left: 16') && periodBlock.indexOf('Text(this.progressDate)')<periodBlock.indexOf("id('checkin-progress-enable')") &&
  periodBlock.includes('responseRegion(this.switchRegion())') && periodBlock.includes('minHeight: 44'),
  '本期进度与名称、频率、日期、分组对齐，所属日期与标题同列，开关保留热区');
assert(optionsSource.includes("Button('设为今天', { type: ButtonType.Normal }).id('checkin-date-today').height(44)") &&
  optionsSource.includes(".accessibilityText('开始日期设为今天').onClick(() => this.pickToday())"),
  '开始日期与时间线回到今天区分动作，显示和读屏都说明设为今天');
assert(viewSource.includes('optionKeyboardInset: this.sheetInset(true)') &&
  viewSource.includes('.padding({ bottom: this.sheetInset(false) })') &&
  editorBlock('optionsContent').includes('keyboardInset: this.optionKeyboardInset') &&
  optionsSource.includes('this.maxBodyHeight - this.keyboardInset') && optionsSource.includes('bottom: 20 + this.keyboardInset'),
  '键盘遮挡量传给当前面板，面板底部留出键盘位置，正文限制在可视区域内');
assert([editorSource,optionsSource].every(source=>source.includes('x: -6, y: -12, width: 48, height: 44')),
  '开关使用真机可识别的 48 × 44 vp 热区');
{
  const rows = editorBlock('frequencySectionBody');
  const e = newEditor(newItem({ id: '', name: '读书' }));
  e.palette = { text: '#242439' };
  const idle = e.rowPressColor('frequency');
  e.pressedButton = 'frequency';
  const down = e.rowPressColor('frequency');
  const alpha = Number.parseInt(down.substring(1, 3), 16);
  assert(idle === '#00242439' && down.substring(3) === idle.substring(3) &&
    alpha > 0 && alpha <= 32 && e.rowPressColor('step') === idle,
    '按压仅淡入被点行的低透明度同色遮罩，未按的行保持透明');
  assert(rows.includes(".backgroundColor(this.rowPressColor('frequency'))") &&
    rows.includes(".id('checkin-rule-section').width('100%').borderRadius(18).clip(true)") &&
    !rows.includes('Materials.input('), '频率按压反馈覆盖整张卡片，由卡片圆角裁切');
  assert((rows.match(/this\.openOptions\('frequency'\)/g) || []).length === 1 &&
    !rows.includes('checkin-frequency-details') && (rows.match(/Button\(/g) || []).length === 1,
    '摘要和打卡日共用一个操作入口');
  const calendarSource = readFileSync(path.join(path.dirname(editorPath), 'CalendarPicker.ets'), 'utf8');
  assert([optionsSource, calendarSource].every(source => source.includes('Materials.choiceFill(') &&
    source.includes('Materials.choiceBorder(') && source.includes('accentStrong')) &&
    optionsSource.includes('PlanerCalendar({ value: this.dateText, checkInPicker: true') && !editorDateBuilder.includes('Materials.input('),
    '打卡频率和开始日期共用描边浅底选中态，日期在主表单直接显示');
}
assert(editorBlock('frequencySectionBody').includes('this.ruleTitle()') &&
  editorBlock('frequencySectionBody').includes('this.ruleDetails()') &&
  editorBlock('incrementSectionBody').includes("this.openOptions('step')") &&
  editorBlock('incrementSectionBody').includes("icon: 'tune'") &&
  editorSource.includes('checkin-name-edit') && editorSource.includes("requestFocus('checkin-name')"),
  '名称可直接修改，步长和重复频率摘要整行可点，打卡日或目标保留在频率内');
assert((optionsSource.match(/this\.frequencyOption\('/g) || []).length === 5 &&
  optionsSource.includes('.bindMenu(this.frequencyChoices()') && optionsSource.includes('this.quotaOptions()') &&
  optionsSource.includes('this.dayOptions()') && !editorSource.includes('this.frequencyOption('),
  '五种规则只在二级面板选择，目标、星期和月日期按需显示');
{
  const label = optionsSource.slice(optionsSource.indexOf('@Builder private frequencyLabel('),
    optionsSource.indexOf('@Builder private frequencyOption('));
  const picker = optionsSource.slice(optionsSource.indexOf('@Builder private modePicker('),
    optionsSource.indexOf('@Builder private dayButton('));
  assert(label.includes('alignContent: Alignment.End') && label.includes('textAlign(TextAlign.Center)') &&
    /left: (\d+), right: \1/.test(label) && label.includes("icon: 'check'") &&
    editorFrequencyBuilder.includes('.selectIcon(false)') && editorFrequencyBuilder.includes('，已选择'),
    '菜单文字按整行居中，勾号独立靠右并有可读选中态，不叠加系统前置勾号');
  assert(picker.includes('选择重复方式，') && picker.includes("icon: 'up'") && picker.includes("icon: 'down'") &&
    picker.includes('.fontColor(this.palette.text)') && !picker.includes('this.palette.accent'),
    '重复方式整行保留可操作提示，常态采用中性色和双向箭头');
  const dialog = optionsSource.slice(optionsSource.indexOf('@Builder private stepDialogBody('),
    optionsSource.indexOf('@Builder private sheetBody('));
  assert(dialog.indexOf('this.comparison()') >= 0 && dialog.indexOf('this.comparison()') < dialog.indexOf("id('checkin-step-scroll')") &&
    dialog.indexOf('Divider().strokeWidth(1)') > dialog.indexOf("id('checkin-step-scroll')") &&
    dialog.indexOf('this.numberRow()') > dialog.indexOf('Divider().strokeWidth(1)') &&
    dialog.indexOf('this.stepAction(false)') > dialog.indexOf('this.numberRow()') &&
    dialog.indexOf('this.stepAction(false)') > dialog.indexOf("id('checkin-step-scroll')") &&
    dialog.indexOf('this.stepAction(true)') > dialog.indexOf('this.stepAction(false)') &&
    !dialog.includes('this.modePicker()'), '步长先预览后调节，仅长名称滚动，操作区留在分隔线下方');
  assert(stepAction.includes("apply ? '完成' : '取消'") && stepAction.includes('ButtonStyleMode.TEXTUAL') &&
    stepAction.includes('apply ? this.palette.accent : this.palette.textSoft') && stepAction.includes('.layoutWeight(1)') &&
    stepAction.includes('.enabled(!apply || !this.validation())') && !dialog.includes('MaterialButtonScope') &&
    dialog.indexOf('Divider().vertical(true)') > dialog.indexOf('this.stepAction(false)') &&
    dialog.indexOf('Divider().vertical(true)') < dialog.indexOf('this.stepAction(true)'),
    '步长沿用确认框的等宽文字操作和中间竖线，输入无效时仍可取消');
  assert(editorSource.includes('.presentCustomDialog(') && !editorSource.includes('openCustomDialogWithController') &&
    !optionsSource.includes('SheetMaterialSurface') && editorSource.includes('SheetMaterialSurface({'),
    '步长使用系统弹窗容器，不在独立组件上绘制仿弹窗背板，频率和日期保留半模态');
  assert(dialog.includes('this.maxBodyHeight - this.keyboardInset') &&
    editorSource.includes('options.backgroundColor = Materials.sheetColor(this.palette)'),
    '步长可滚动高度考虑键盘，不支持系统材质时使用中性底色');
}
assert(optionsSource.includes("this.kind === 'step' ? 'checkin-step' : 'checkin-quota-value'") &&
  optionsSource.includes('.type(InputType.Number).selectAll(true)'), '首次聚焦次数和编号步长时全选旧值，数字可直接替换');
const numberControls = optionsSource.slice(optionsSource.indexOf('@Builder private stepButton('),
  optionsSource.indexOf('@Builder private numberRow('));
assert(numberControls.includes('this.stepButton(-1)') && numberControls.includes('this.stepButton(1)') &&
  numberControls.includes('MaterialButtonScope({') && numberControls.includes('this.stepButtonContent(direction)') &&
  stepContent.includes('new PlanerControlModifier(this.palette)') && !stepContent.includes('.borderWidth(') &&
  !stepContent.includes('.backgroundColor('), '步长和目标加减复用沉浸光感材质，无额外描边或色块');
assert(numberControls.includes("touchExpansion: this.kind === 'step' ? 0 : 2") &&
  stepContent.includes('x: -2, y: -2, width: 44, height: 44') &&
  stepContent.includes('.enabled(this.canStep(direction))') && stepContent.includes('ButtonFeedback.next('),
  '目标的材质宿主和按钮都保留 44 vp 热区，禁用和按压反馈仍在实际按钮上');
assert(optionsSource.includes("id('checkin-quota-carry')") && optionsSource.includes("id('checkin-quota-pin')"), '编辑器提供顺延与置顶开关');
assert(optionsSource.includes('this.dayButton(31, false)') && optionsSource.includes('checkin-short-month') &&
  optionsSource.includes('day > 28') && !optionsSource.includes('onReveal'), '短月提示留在末行，不要求主表单滚动');
const targetRow = optionsSource.slice(optionsSource.indexOf('@Builder private numberRow('),
  optionsSource.indexOf('@Builder private quotaOptions('));
assert(targetRow.includes("Text(this.stepLabel()).id('checkin-step-title')") && targetRow.includes('wrap: FlexWrap.Wrap') &&
  numberControls.includes("this.kind === 'step' ? 180 : 150") && !numberControls.includes('this.amount.length'),
  '步长的调节标签和控件一行优先，小窗口整组换行，按次数目标保持原宽度');
assert(targetRow.includes('checkin-option-error') && targetRow.includes('this.palette.danger') &&
  targetRow.includes('this.validation()'), '次数越界在数字行直接提示，键盘展开时不用滚到底部找错误');
assert(optionsSource.includes('.enabled(!this.validation())') && optionsSource.includes('.onClick(() => this.cancel())') &&
  optionsSource.includes('.onClick(() => this.done())') && editorSource.includes('onDisappear: (): void => this.optionsDisappeared()'),
  '取消、完成和系统关闭均有对应事件，非法值禁止完成');
assert(viewSource.includes("'checkin-quota-add-'") && viewSource.includes("'checkin-quota-remove-'"), '打卡卡片按次提供 +1 / −');
assert(viewSource.includes('this.quotaWindowRow(entry)') && menuActions.includes("id('checkin-quota-pinned')"), '次数详情展示邻近窗口与置顶入口');
assert(!homeIndexSource.includes('QuotaCardView') && !homeIndexSource.includes('home-quota-goals'), '主页不再显示配额卡片');
assert(!homeIndexSource.includes('CHECKIN_QUOTA_ADD') && !homeIndexSource.includes('CHECKIN_QUOTA_REMOVE') && !homeIndexSource.includes('raiseQuotaSplitRatio'), '主页移除配额操作及自动扩大分区逻辑');
assert(!viewSource.includes('showQuotaCard') && !editorSource.includes('showQuotaCard'), '打卡页不再提供失效的主页展示开关');

const quotaEditor = new editor.ComponentClass(); quotaEditor.item = newItem({ id: '' }); quotaEditor.aboutToAppear();
quotaEditor.frequency = 'weekly'; quotaEditor.quotaMode = true;
assert(quotaEditor.candidate().quotaPinned && quotaEditor.candidate().quota > 0, '新建次数配额默认开启置顶');
quotaEditor.item = newItem({ quota: 3, frequency: 'weekly', quotaPinned: false }); quotaEditor.aboutToAppear();
assert(!quotaEditor.quotaPinned && !quotaEditor.candidate().quotaPinned, '编辑已取消置顶的配额不重新打开开关');
quotaEditor.quotaPinned = true;
assert(quotaEditor.candidate().quotaPinned, '编辑表单的置顶选择随计划保存');

const pinned = newView();
{
  const repeated = { name: '阅读', entries: [{ name: '阅读' }, { name: '阅读' }] };
  assert(pinned.entryNames(repeated) === '阅读' && repeated.entries.length === 2, '按次数时间线的同名内容只显示一次，保留每次记录');
  repeated.entries.push({ name: '阅读第2章' });
  assert(pinned.entryNames(repeated) === '阅读、阅读、阅读第2章', '混合名称保留原始顺序和重复次数');
  assert(pinned.entryNames({ name: '旧记录', entries: [] }) === '旧记录', '无次数明细时显示已有记录名');
}
const mixed = initialData();
mixed.checkIns = [
  newItem({ id: 'daily', name: '日常', startDate: '2026-10-26' }),
  newItem({ id: 'loose', name: '不置顶', startDate: '2026-10-26', frequency: 'weekly', quota: 3, quotaPinned: false }),
  newItem({ id: 'pin-b', name: '配额第1次', startDate: '2026-10-26', frequency: 'weekly', quota: 3 }),
  newItem({ id: 'fixed', name: '固定日期', startDate: '2026-10-26', quotaPinned: true }),
  newItem({ id: 'pin-a', name: '配额甲', startDate: '2026-10-26', frequency: 'weekly', quota: 3 }),
  newItem({ id: 'future-pin', name: '未来配额', startDate: '2026-11-02', frequency: 'weekly', quota: 3 }),
  newItem({ id: 'paused-fixed', name: '暂停日常', paused: true }),
  newItem({ id: 'paused-pin', name: '暂停配额', frequency: 'weekly', quota: 3, paused: true }),
  newItem({ id: 'ended-pin', name: '结束配额', frequency: 'weekly', quota: 3, endedDate: '2026-10-25' })
];
pinned.data = mixed.checkIns.reduce((data, item) => engine.reduce(data, action('CHECKIN_SAVE', { checkIn: item })), initialData());
const ids = items => Array.from(items, item => item.id).join(',');
const storedIds = ids(pinned.data.checkIns);
assert(ids(pinned.todayItems()) === 'pin-b,pin-a,daily,loose,fixed', '今日区配额稳定置顶，同级保持存储顺序，日期计划不参与置顶');
assert(ids(pinned.active()) === 'pin-b,pin-a,future-pin,daily,loose,fixed', '全部计划中置顶配额稳定前置');
assert(ids(pinned.plansByStart(true)) === 'future-pin' && !ids(pinned.todayItems()).includes('future-pin'),
  '未来开始的置顶配额只列在全部计划的未开始分区');
assert(ids(pinned.paused()) === 'paused-pin,paused-fixed' && !ids(pinned.active()).includes('paused'), '暂停配额只在已暂停分区置顶');
assert(!ids(pinned.active()).includes('ended') && !ids(pinned.paused()).includes('ended'), '结束配额仍只在历史打卡中展示');
assert(ids(pinned.data.checkIns) === storedIds, '排序不改写底层计划数组');
assert(pinned.itemStatusFromView('pin-b').startsWith('置顶 · ') && !pinned.itemStatusFromView('fixed').startsWith('置顶'), '置顶标记随实际配额状态显示');
// 模拟旧版本留下的编号标记；显示偏好不能触发重新解析。
pinned.data.checkIns.find(item => item.id === 'pin-b').useRange = false;
pinned.openDetail(pinned.data.checkIns.find(item => item.id === 'pin-b'));
pinned.toggleQuotaPin(false);
assert(pinned.selected().useRange === false, '置顶视图回调不重新解析旧计划的编号字段');
assert(ids(pinned.todayItems()) === 'pin-a,daily,loose,pin-b,fixed' && !pinned.selected().quotaPinned, '详情取消置顶立即刷新列表，恢复非置顶项目原相对顺序');
assert(pinned.modal === 'detail' && pinned.sheetShown && pinned.testToasts.at(-1) === '已取消置顶', '切换置顶保留详情页面并反馈结果');
pinned.toggleQuotaPin(true);
assert(ids(pinned.todayItems()) === 'pin-b,pin-a,daily,loose,fixed' && pinned.selected().quotaPinned, '重新开启置顶即时恢复排序');
const beforeQuotaAction = ids(pinned.todayItems());
update(pinned, 'CHECKIN_QUOTA_ADD', { id: 'pin-b', key: '2026-10-26' });
assert(ids(pinned.todayItems()) === beforeQuotaAction, '完成次数打卡保持卡片原位');
update(pinned, 'CHECKIN_QUOTA_REMOVE', { id: 'pin-b', key: '2026-10-26' });
assert(ids(pinned.todayItems()) === beforeQuotaAction && ids(pinned.data.checkIns) === storedIds, '撤销次数打卡保持置顶与存储顺序');

{
  const counter=newView();
  update(counter,'CHECKIN_SAVE',{checkIn:newItem({startDate:'2026-10-26',name:'运动',frequency:'weekly',quota:2})});
  counter.openDetail(counter.itemById('reading'));
  assert(!counter.quotaAllowed('reading','minus') && counter.quotaAllowed('','plus'), '今日为0时禁用减号');
  counter.addQuota(counter.selected());counter.addQuota(counter.selected());
  assert(!counter.quotaAllowed('reading','plus') && !counter.quotaAllowed('','plus') &&
    counter.quotaAllowed('reading','minus'), '连续记录两次达标后内外入口一致禁用加号，减号可用');
  counter.removeQuota(counter.selected());
  assert(counter.quotaAllowed('','plus') && counter.quotaToday(counter.selected())===1,'撤销后可补记一次');
  counter.pauseSelected();
  assert(!counter.quotaAllowed('','plus') && !counter.quotaAllowed('reading','minus'), '暂停计划不再给出无效操作');
  counter.openDetail(counter.selected());
  assert(counter.heroLabel()==='恢复打卡' && counter.streakUnit('selected')==='周','暂停次数计划仍明确连续达标的计量单位');
}
const converted = newView();
const quotaFields = {name:'课01',step:1,autoIncrement:true,startDate:'2026-10-26',frequency:'weekly',quota:3};
update(converted,'CHECKIN_SAVE',{checkIn:newItem(quotaFields)});
update(converted,'CHECKIN_QUOTA_ADD',{id:'reading'});
update(converted,'CHECKIN_QUOTA_ADD',{id:'reading'});
update(converted,'CHECKIN_SAVE',{checkIn:Object.assign(converted.data.checkIns[0].clone(),{frequency:'daily',quota:0})});
converted.openDetail(converted.data.checkIns[0]);
assert(!converted.todayItems().length && !converted.completed().length && converted.recordStatusFromView('2026-10-26') === '次数记录' &&
  converted.recordContentFromView('2026-10-26') === '按次数完成 2 次 · 课01、课02',
  '转固定打卡时保留全部次数明细，不显示今日固定撤销');
const upcoming = newView();
update(upcoming,'CHECKIN_SAVE',{checkIn:newItem({...quotaFields,startDate:'2026-10-28'})});
upcoming.openDetail(upcoming.data.checkIns[0]);
assert(upcoming.quotaPreview()[0].start==='2026-10-26' && upcoming.quotaPreview()[0].base===3 &&
  !upcoming.todayItems().length,'本周稍后才开始的配额预告本周首期，未到开始日不可操作');
assert(upcoming.heroSubtitle()==='首期截至 11月1日' && upcoming.emptyStats()==='暂无到期目标',
  '未来按次数计划的状态区说明首期截止日，统计区不重复开始日期');
// 详情 A 的状态、时间线 B 的入口和统计 A 的口径必须始终指向同一份数据。
{
  const v=newView();
  v.data.currentDate=v.data.lastRolloverDate='2026-12-30';
  update(v,'CHECKIN_SAVE',{checkIn:newItem({startDate:'2026-12-28',frequency:'weekly',weekdays:[1,2,4,5,0]})});
  update(v,'CHECKIN_ADVANCE',{id:'reading',key:'2026-12-31'});
  v.openDetail(v.data.checkIns[0]);
  assert(v.heroTitle()==='今天休息' && v.heroLabel()==='看时间线' && v.nextAdvanceDate()==='2027-01-01',
    '本月最后一个计划日已提前完成，下次打卡在次年');
  const before=JSON.stringify(v.data);
  v.heroFromView();
  assert(v.recordKey===v.today() && v.modal==='timeline','上方看时间线默认定位今天，不直接跳到下一年');
  v.requestBack();v.openTimeline('2027-01-01');v.requestBack();v.heroFromView();
  assert(v.recordKey===v.today() && JSON.stringify(v.data)===before,'从指定日期返回后再看时间线，不复用之前的下次打卡日');
}
{
  const v=newView();
  update(v,'CHECKIN_SAVE',{checkIn:newItem({startDate:'2026-10-30'})});
  v.openDetail(v.data.checkIns[0]);
  assert(!v.selectedStats.total && v.metricValue('selected','rate')==='—' && v.emptyStats()==='暂无到期目标' &&
    v.fullSubtitle().endsWith('10月30日起') && !v.heroSubtitle() &&
    v.heroTitle()==='尚未开始' && v.heroLabel()==='看时间线','未到期的计划不显示 0% 或无效打卡');
  const before=JSON.stringify(v.data);
  v.heroFromView();
  assert(v.modal==='timeline' && v.recordKey==='2026-10-30' && JSON.stringify(v.data)===before,'未开始首卡可查看首个计划日且不直接打卡');
}
{
  const v=newView();
  update(v,'CHECKIN_SAVE',{checkIn:newItem({startDate:'2026-10-30',frequency:'weekly',weekdays:[1]})});
  v.openDetail(v.data.checkIns[0]);
  assert(v.fullSubtitle().endsWith('10月30日起') && v.heroSubtitle()==='首个打卡日 · 11月2日',
    '开始日与第一个计划日不一致时分别展示两天');
  update(v,'CHECKIN_ADVANCE',{id:'reading',key:'2026-11-02'});
  assert(v.heroSubtitle()==='首次打卡已提前完成' && v.emptyStats()==='提前完成的记录在打卡日计入' &&
    !v.selectedStats.completed, '提前完成首期时解释统计为零的原因');
}
{
  const v=newView();
  update(v,'CHECKIN_SAVE',{checkIn:newItem({startDate:v.today()})});
  v.openDetail(v.data.checkIns[0]);
  assert(v.heroTitle()==='今天待打卡' && v.heroLabel()==='打卡' && v.goalLabel('selected')==='应打卡 1 次','固定日期用次标明分母');
  v.heroFromView();
  assert(v.heroLabel()==='撤销打卡' && v.metricValue('selected','currentStreak')==='1 个打卡日' &&
    v.statsExplanation().includes('已完成 1 次') && v.selectedStats.rate===100,'首卡完成联动圆环、连续记录和统计口径');
  v.heroFromView();
  assert(v.selectedStats.completed===0 && v.heroLabel()==='打卡','首卡撤销联动统计与主操作');
  v.onAction=()=> '跨日，请重试';v.heroFromView();
  assert(v.actionError==='跨日，请重试' && v.heroLabel()==='打卡' && v.selectedStats.completed===0,
    '主操作被宿主拒绝时保持可重试，不误显完成');
}
{
  for(const frequency of ['weekly','monthly']){
    const v=newView();update(v,'CHECKIN_SAVE',{checkIn:newItem({startDate:v.today(),frequency,quota:2,quotaPinned:false})});
    v.openDetail(v.data.checkIns[0]);
    assert(v.heroLabel()==='记录一次' && v.heroTitle().includes('0 / 2 次') && v.streakUnit('selected')===(frequency==='weekly'?'周':'个月') &&
      v.streakUnit('overall')==='个打卡日',frequency+' 与总览的连续单位按各自口径显示');
    assert(v.itemStatus(v.selected()) === v.heroTitle(),frequency+' 计划列表与详情的次数单位一致');
    v.heroFromView();v.heroFromView();v.heroFromView();
    assert(v.heroLabel()==='已达标' && v.itemStatus(v.selected()).endsWith('已达标') && v.selectedStats.completed===2 && v.selectedStats.quotaCompleted===2 &&
      v.quotaAllowed('','minus') && v.selectedStats.currentStreak===1,frequency+' 详情达到目标后不可超记，仍能撤销');
    v.removeQuota(v.selected());
    assert(v.heroLabel()==='记录一次' && v.selectedStats.rate===50,frequency+' 撤销后恢复记录次数');
    v.pauseSelected();
    assert(v.heroLabel()==='恢复打卡' && !v.quotaAllowed('','minus'),frequency+' 已暂停只展示恢复操作');
    v.heroFromView();
    assert(v.heroLabel()==='记录一次' && v.selectedStats.completed===1,frequency+' 恢复不增加完成次数');
  }
}
assert(converted.selectedStats.quotaCompleted===2 && converted.breakdown()==='固定日期 0 次 · 按次数 2 次' &&
  converted.goalLabel('selected').startsWith('累计目标'), '旧次数转为固定计划后解释来源，不把次数误当打卡日');
assert(viewSource.includes('ProgressType.Ring') && builderSource('detailStats').includes('this.selectedStats.total > 0') &&
  builderSource('detailStats').includes('this.explainStats()') && !viewSource.includes("this.stats(scope).total + ' 期'"),
  '圆环只在有分母时显示，保留统计说明入口并移除含糊的期数');
console.log('\n打卡视图回归通过：' + passed + ' 项。');

