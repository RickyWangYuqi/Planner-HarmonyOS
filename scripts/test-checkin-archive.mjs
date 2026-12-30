// 历史打卡页面回归：真实组件方法分组/统计，标题行材质按钮与入口接线。
// 只做源码结构和方法级验证，不模拟 ArkUI 渲染、手势或系统材质档位。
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


const pagePath = path.join(project, 'entry/src/main/ets/components/CheckInHistoryView.ets');
const pageSource = readFileSync(pagePath, 'utf8');
const historySource = readFileSync(path.join(project, 'entry/src/main/ets/components/HistoryView.ets'), 'utf8');
const buttonSource = readFileSync(path.join(project, 'entry/src/main/ets/components/MaterialTextButton.ets'), 'utf8');
const indexSource = readFileSync(path.join(project, 'entry/src/main/ets/pages/Index.ets'), 'utf8');
const settingsSource = readFileSync(path.join(project, 'entry/src/main/ets/components/SettingsView.ets'), 'utf8');

let passed = 0;
function assert(condition, message) { if (!condition) throw new Error(message); passed++; console.log('  ✓ ' + message); }

// 编译真实的类方法与字段，Builder 与渲染节点不参与。
const start = pageSource.indexOf('@Component');
const end = pageSource.indexOf('  @Builder', start);
if (start < 0 || end < 0) throw new Error('CheckInHistoryView 方法提取边界已变化');
const classSource = pageSource.slice(start, end)
  .replace('@Component', '').replace('export struct CheckInHistoryView', 'class CheckInHistoryView')
  .replace(/@StorageProp\('[^']+'\)\s*/g, '').replace(/@Watch\('[^']+'\)\s*/g, '')
  .replace(/@(?:Prop|State)\s+/g, '') + '\n}\nglobalThis.ComponentClass = CheckInHistoryView;';
const context = vm.createContext({
  ...model, ...checkInModel, ...engine, ...checkInEngine, console, ScrollHeaderMotion,
  Palette: class {}, ArchivePosition: class {}, Scroller: class {}
});
vm.runInContext(transpile(classSource, pagePath), context, { filename: pagePath });
const Page = context.ComponentClass;

function item(fields = {}) {
  return Object.assign(new checkInModel.CheckInItem(), {
    id: 'plan', name: '背单词289-298', startDate: '2026-10-20', frequency: 'daily',
    autoIncrement: true, step: 10, createdAt: '2026-10-20T00:00:00.000Z'
  }, fields);
}
function record(id, key, status) {
  return Object.assign(new checkInModel.CheckInRecord(), { itemId: id, key, status, name: '背单词' + key });
}
const data = new model.AppData();
data.currentDate = data.lastRolloverDate = '2026-11-08';
function endedPause(date) {
  const pause = new checkInModel.CheckInPause(); pause.from = date; return pause;
}
data.checkIns = [
  item({ id: 'a', name: 'A计划', endedDate: '2026-11-01', paused: true, pauses: [endedPause('2026-11-01')], createdAt: '2026-10-01T00:00:00.000Z' }),
  item({ id: 'b', name: 'B计划', startDate: '2026-11-02', endedDate: '2026-11-02', paused: true, pauses: [endedPause('2026-11-02')], createdAt: '2026-10-02T00:00:00.000Z' }),
  item({ id: 'c', name: 'C计划', endedDate: '2026-11-01', paused: true, pauses: [endedPause('2026-11-01')], createdAt: '2026-10-03T00:00:00.000Z' }),
  item({ id: 'd', name: '进行中', endedDate: '', paused: false })
];
data.checkInRecords = [
  record('a', '2026-10-20', 'completed'), record('a', '2026-10-21', 'ready'),
  record('d', '2026-11-08', 'completed')
];
const page = new Page();
page.data = data;
page.aboutToAppear();

console.log('1) 历史打卡分组与统计');
const ended = page.endedItems();
assert(ended.length === 3 && ended.every(value => value.endedDate) && !ended.some(value => value.id === 'd'), '列表只收录已结束计划，进行中的计划不进入历史打卡');
assert(ended[0].id === 'b' && ended[1].id === 'c' && ended[2].id === 'a', '按结束日倒序排列，同一天按创建时间倒序稳定分组');
const live = new Page();
live.data = data;
const restore = new model.AppAction('CHECKIN_RESTORE');
restore.id = 'c';
live.data = engine.reduce(live.data, restore);
live.rebuild();
const survivor = live.rows.find(row => row.plan.id === 'a');
assert(!live.rows.some(row => row.plan.id === 'c') && survivor.first && survivor.last && survivor.count === 1, '同页恢复后记录消失，相邻行立即成为单项日期组');
live.data = engine.reduce(live.data, new model.AppAction('CHECKIN_CLEAR_ARCHIVE'));
live.rebuild();
assert(live.rows.length === 0, '继续清空后同一页面进入空状态');
assert(page.rows.filter(row => row.first).map(row => row.date).join(',') === '2026-11-02,2026-11-01', '日期分组去重并按结束日倒序');
assert(page.rows.filter(row => row.date === '2026-11-01').map(row => row.plan.id).join(',') === 'c,a', '同一天结束的计划归入同一分组');
assert(page.summary(ended[2]).includes('目标 12 次') && page.summary(ended[2]).includes('完成 1 次') && page.summary(ended[2]).includes('完成率 8.3%'), '卡片摘要按该计划自己的历史统计计算，结束后的日期不计入应打周期');
const noRecordPlan = ended.find(value => value.id === 'b');
assert(page.summary(noRecordPlan).includes('暂无到期目标') && page.summary(noRecordPlan).includes('每天'), '没有记录的已结束计划显示频率而不是 0% 假统计');
assert(page.frequencyLabel(item({ frequency: 'weekly', weekdays: [1, 3] })) === '每周一、三' && page.frequencyLabel(item({ frequency: 'monthly', monthDays: [1, 15] })) === '每月 1、15 日', '星期与每月日期文案沿用打卡页规则');
const preciseData = new model.AppData();
preciseData.currentDate = preciseData.lastRolloverDate = '2026-11-08';
preciseData.checkIns = [item({ id: 'p', startDate: '2026-10-20', endedDate: '2026-10-21', paused: true, pauses: [endedPause('2026-10-21')] })];
preciseData.checkInRecords = [record('p', '2026-10-20', 'completed'), record('p', '2026-10-21', 'ready')];
const precise = new Page();
precise.data = preciseData;
assert(precise.summary(preciseData.checkIns[0]) === '累计完成 1 次 · 目标 1 次 · 完成率 100%', '历史摘要保留已完成记录，并排除暂停当日尚未完成的周期');

console.log('2) 页面结构与材质入口');
assert(pageSource.includes("Text('历史打卡')") && pageSource.includes("id('checkin-history-title')"), '固定标题为历史打卡');
assert(pageSource.includes("MaterialTextButton({ title: '清空历史'") && pageSource.includes("id('clear-checkin-history')"), '清空历史使用共享材质文字按钮');
assert(pageSource.includes("icon: 'restore'") && pageSource.includes("icon: 'trash'"), '每条已结束计划提供恢复与永久删除');
assert(pageSource.includes('onRestore: (item: CheckInItem)') && pageSource.includes('onClear: () => void'), '恢复、删除、清空均由宿主回调处理');
assert(pageSource.includes('ScrollEffectType.GRADIENT_BLUR') && pageSource.includes('avoidLayoutSafeArea: true'), '标题与滚动渐变模糊沿用历史日程页结构');
assert(pageSource.includes('暂无历史打卡') && pageSource.includes('可随时恢复，恢复后从当天继续'), '空状态说明结束计划的去处与恢复语义');
assert(pageSource.includes("Text('开始于 ' + item.startDate + ' · ' + this.frequencyLabel(item)"), '卡片元信息以开始日期开头，窄屏不会只显示“开始于”而丢掉日期');
assert(!/Text\('开始于 '[\s\S]{0,220}?maxLines\(1\)/.test(pageSource), '开始日期与频率允许换行，不再限制单行截断');
assert(/Text\(item\.name\)[\s\S]{0,160}?textOverflow\(\{ overflow: TextOverflow\.Ellipsis \}\)/.test(pageSource), '计划名称超长时以省略号收尾而不是硬截断');
assert(!pageSource.includes('CHECKIN_'), '页面本身不直接发动作，确认与派发留在宿主');
assert(historySource.includes("MaterialTextButton({ title: '清空历史'") && !historySource.includes("Button('清空历史'"), '历史日程的清空历史按钮改由沉浸材质按钮承载');
assert(buttonSource.includes('MaterialButtonScope') && buttonSource.includes('PlanerControlModifier'), '共享文字按钮复用材质作用域与统一按压/降级修饰器');
assert(!buttonSource.includes('Materials.fallback'), '不再用普通底色代替沉浸材质');

console.log('3) 入口与路由接线');
assert(settingsSource.includes("'历史打卡'") && settingsSource.includes('onCheckInHistory'), '设置的数据与历史分区新增历史打卡入口');
assert(indexSource.includes('onCheckInHistory: () => this.openCheckInHistory()'), '设置入口接到历史打卡页面');
assert(indexSource.includes('CheckInHistoryView({') && indexSource.includes('if (this.page === 4)') && indexSource.includes(".id('checkin-history-page')"), 'Index 用独立页面层级和滑入转场承载历史打卡');
assert(indexSource.includes('if (this.page >= 3)') && indexSource.includes('this.navigate(2)'), '系统返回从历史打卡回到我的');
assert(indexSource.includes('previewCheckInRestore(this.data, item.id)'), '恢复确认使用引擎的下一期预览');
assert(indexSource.includes('CHECKIN_RESTORE') && indexSource.includes('CHECKIN_DELETE') && indexSource.includes('CHECKIN_CLEAR_ARCHIVE'), '恢复、永久删除、清空历史打卡都经过共享 reducer 动作');

console.log('4) 常驻设置页读取当前历史计数，不缓存Builder字符串');
const countMethods = ['historyCount', 'endedCheckInCount', 'historyDescription'].map(name => {
  const match = settingsSource.match(new RegExp('^  private ' + name + '\\([^]*?\\n  \\}', 'm'));
  if (!match) throw new Error('缺少设置计数方法：' + name);
  return match[0];
}).join('\n');
const expression = settingsSource.match(/Text\((this\.historyDescription\(id\))\)\.fontSize/);
if (!expression) throw new Error('历史描述Text必须在渲染时读取当前状态');
const statsContext = { exports: {} };
vm.runInNewContext(transpile(`class SettingsProbe { ${countMethods} render(id) { return ${expression[1]}; } }; exports.SettingsProbe=SettingsProbe;`, 'SettingsProbe.ts'), statsContext);
const stats = new statsContext.exports.SettingsProbe();
let current = new model.AppData();current.currentDate = current.lastRolloverDate = '2026-11-08';
current.checkIns = [item({id:'daily',autoIncrement:false}),item({id:'quota',frequency:'weekly',quota:3,autoIncrement:false})];
let reads=0;Object.defineProperty(stats,'data',{get(){reads++;return current;}});
function applyCountAction(type,id='') {const action=new model.AppAction(type);action.id=id;current=engine.reduce(current,action);}
assert(stats.render('settings-checkin-history')==='暂无已结束的打卡' && reads>0,'描述节点在渲染时直接读取可观察data，而非之前按值传入的描述');
applyCountAction('CHECKIN_END','daily');
assert(stats.render('settings-checkin-history')==='已结束 1 个计划，支持恢复或删除','同一设置实例结束普通打卡后显示1');
applyCountAction('CHECKIN_END','quota');
assert(stats.render('settings-checkin-history')==='已结束 2 个计划，支持恢复或删除','同一设置实例结束配额打卡后显示2');
applyCountAction('CHECKIN_END','quota');
assert(stats.render('settings-checkin-history').includes('已结束 2 个计划'),'重复结束不增加统计');
applyCountAction('CHECKIN_RESTORE','daily');
assert(stats.render('settings-checkin-history').includes('已结束 1 个计划'),'恢复后数量立即减少');
applyCountAction('CHECKIN_DELETE','quota');
assert(stats.render('settings-checkin-history')==='暂无已结束的打卡','删除最后一个已结束计划后回到空文案');
applyCountAction('CHECKIN_END','daily');applyCountAction('CHECKIN_CLEAR_ARCHIVE');
assert(stats.render('settings-checkin-history')==='暂无已结束的打卡','清空历史后不保留旧数量');
const historyEntry = new model.HistoryEntry();historyEntry.date='2026-11-07';historyEntry.tasks=[new model.Task(),new model.Task()];
current=Object.assign(new model.AppData(),current,{history:[historyEntry]});
assert(stats.render('settings-history')==='共 2 条记录，支持恢复或删除','历史日程复用行同样在渲染时读取最新条数');
current=Object.assign(new model.AppData(),current,{history:[]});
assert(stats.render('settings-history')==='暂无历史记录','历史日程清空后及时恢复空文案');

console.log(`历史打卡回归通过：${passed} 项。`);
