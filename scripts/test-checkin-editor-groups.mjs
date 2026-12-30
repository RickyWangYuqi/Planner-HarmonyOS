// 执行真实打卡表单方法与真实领域引擎，检查分组草稿、保存及外部变化；不访问用户数据。
import { createRequire } from 'node:module';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import vm from 'node:vm';
const project = path.dirname(path.dirname(fileURLToPath(import.meta.url)));
const require = createRequire(import.meta.url);
let ts;
for (const location of [process.env.TYPESCRIPT_PATH, 'typescript', path.join(project, '../Planer/node_modules/typescript'),
  'D:/Software/DevEco Studio/sdk/default/openharmony/ets/build-tools/ets-loader/node_modules/typescript'].filter(Boolean)) {
  try { ts = require(location); break; } catch {}
}
if (!ts) throw new Error('请设置 TYPESCRIPT_PATH 指向已有 TypeScript 模块。');
function transpile(source, filename) {
  const result = ts.transpileModule(source, { compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 }, reportDiagnostics: true, fileName: filename });
  const errors = (result.diagnostics || []).filter(value => value.category === ts.DiagnosticCategory.Error);
  if (errors.length) throw new Error(errors.map(value => value.messageText).join('\n'));
  return result.outputText;
}
const models = new Map();
function load(name) {
  if (models.has(name)) return models.get(name);
  const filename = path.join(project, 'entry/src/main/ets/model', name + '.ets');
  const module = { exports: {} };
  models.set(name, module.exports);
  vm.runInThisContext('(function(require,module,exports){' + transpile(readFileSync(filename, 'utf8'), filename) + '\n})')(
    request => load(path.basename(request)), module, module.exports);
  return module.exports;
}
const model = load('PlanerModel'), checkInModel = load('CheckInModel'), engine = load('PlanerEngine'), checkInEngine = load('CheckInEngine');
const source = readFileSync(path.join(project, 'entry/src/main/ets/components/CheckInEditor.ets'), 'utf8');
const start = source.indexOf('@Component'), end = source.indexOf('  @Builder', start);
function builder(name) {
  const i = source.indexOf('@Builder private ' + name + '(');
  if (i < 0) throw new Error('缺少真实Builder：' + name);
  const j = source.indexOf('@Builder', i + 1);
  return source.slice(i, j < 0 ? undefined : j);
}
const chipColor = builder('groupLabelButton').match(/\.fontColor\(([^\n]+)\)/)[1];
const chipModifier = builder('groupLabelButton').match(/\.attributeModifier\(([^\n]+)\)/)[1];
const visible = source.match(/if \((this\.data\.settings\.showGroups)\) \{\s*MaterialSection\([^\n]+this\.groupSectionBody/)[1];
const cls = source.slice(start, end).replace('@Component', '').replace('export struct CheckInEditor', 'class CheckInEditor')
  .replace(/@(?:Prop|State)\s*(?:@Watch\([^)]*\)\s*)?/g, '') + `
  getUIContext() { return { getFrameNodeById: () => undefined, getKeyboardAvoidMode: () => 'none', setKeyboardAvoidMode() {},
    getFocusController: () => ({ clearFocus() {} }), animateTo: (options, fn) => { this.animations++; fn(); options.onFinish?.(); }, getPromptAction: () => ({presentCustomDialog: async (_, controller, options) => { this.stepOptions = options; }, showToast() {}, showDialog: async options => {
    this.dialogs = (this.dialogs || 0)+1;this.prompt=options;
    return this.resolvePrompt ? this.resolvePrompt() : {index:this.choice ?? 0};
  }}) }; }
  colorFromView(group) { return ${chipColor}; }
  modifierFromView(group) { return ${chipModifier}; }
  groupVisibleFromView() { return ${visible}; }
}\nglobalThis.Editor = CheckInEditor;`;
const context = vm.createContext({ ...model, ...checkInModel, ...engine, ...checkInEngine,
  promptAction: {DialogController: class { close() {} }},
  deviceInfo: {apiAvailable: () => false}, BlurStyle: {NONE: 0},
  DialogAlignment: {Center: 0}, KeyboardAvoidMode: {DEFAULT: 0}, PageKeyboardAvoidMode: {NONE: 'none', OFFSET: 'offset'},
  Palette: class {}, Scroller: class {}, Materials: {confirmation:(_palette,opts)=>opts, supported:()=>false, sheetColor:()=>'#fff'}, Motion: { quick: () => ({}), spring: () => ({}) },
  EditorMaterialRefresh: { request() {} }, PlanerControlModifier: class { constructor(palette, selected, danger, border, style) { this.selected = selected; this.danger = danger; this.border = border; this.style = style; } },
  BorderStyle: { Solid: 'solid' } });
vm.runInContext(transpile(cls, 'CheckInEditor.ets'), context);
let passed = 0;
function assert(condition, message) { if (!condition) throw new Error(message); passed++; console.log('✓ ' + message); }
function fresh() {
  const data = new model.AppData(); data.currentDate = data.lastRolloverDate = '2026-10-27';
  data.settings.showGroups = true; data.groups = ['学习', '生活']; return data;
}
function make(data = fresh(), item = new checkInModel.CheckInItem()) {
  const editor = new context.Editor(); editor.animations = 0; editor.saved = [];
  editor.data = data; editor.item = item; editor.palette = { accent: 'accent', textSoft: 'soft' };
  editor.onSave = (candidate, progress, key = '') => {
    const action = Object.assign(new model.AppAction('CHECKIN_SAVE'), { checkIn: candidate, progress, key });
    const error = checkInEngine.validateCheckInAction(editor.data, action);
    if (error) return error;
    editor.data = engine.reduce(editor.data, action); editor.saved.push(candidate); return '';
  };
  editor.aboutToAppear(); editor.startDate = '2026-10-27';
  return editor;
}
const form = make();
{
  const rule = make();
  rule.changeName('晨读'); rule.frequency = 'weekly'; rule.scheduleChanged();
  assert(!rule.error, '选择频率时不在首次保存前主动报错');
  rule.save();
  assert(rule.error.includes('星期') && !rule.saved.length && rule.optionsVisible, '每周未选择星期阻止提交并打开频率设置');
  rule.closeOptions(); rule.optionsDisappeared();
  rule.frequency = 'monthly'; rule.scheduleChanged();
  assert(rule.error.includes('每月日期') && !rule.error.includes('星期'), '切换每月后提示与当前规则一致');
  rule.monthDays = [29]; rule.scheduleChanged();
  assert(!rule.error, '选中有效的每月日期即清除过期错误');
  rule.frequency = 'weekly'; rule.scheduleChanged(); rule.save();
  rule.closeOptions(); rule.optionsDisappeared();
  rule.quotaMode = true; rule.scheduleChanged();
  assert(!rule.error && !rule.saved.length, '改为按次数后未选择星期的错误立即消失且不自动提交');
  rule.quotaMode = false; rule.scheduleChanged(); rule.save();
  rule.applyOptions(Object.assign(rule.optionSource.clone(), { weekdays:[2] }), '3', '3');
  rule.optionsDisappeared();
  assert(!rule.error, '补选星期后无需再次点击保存才清除提示');
  rule.error = '保存失败'; rule.progressTargetChanged();
  assert(rule.error === '保存失败', '外部数据刷新不会清除仍需处理的保存失败');
}
{
  const draft = make();
  draft.changeName('读书第3章'); draft.changeAutoIncrement(true); draft.pickGroup('学习');
  draft.openOptions('step');
  assert(draft.stepOptions.backgroundColor === '#fff' && draft.stepOptions.backgroundBlurStyle === 0 &&
    !('systemMaterial' in draft.stepOptions), '无系统材质时使用不透明底色');
  draft.applyOptions(Object.assign(draft.optionSource.clone(), {step:2}), '3', '3');
  draft.optionsDisappeared(); draft.openOptions('frequency');
  draft.applyOptions(Object.assign(draft.optionSource.clone(), {
    frequency:'weekly', quota:4, carryOver:true, quotaPinned:false
  }), '4', '3');
  draft.optionsDisappeared();
  assert(!draft.data.checkIns.length && draft.currentGroup()==='学习' && draft.shortPreview()==='读书第5章',
    '完成设置仅回填草稿，保留名称、步长和分组，不提前落盘');
  await draft.save();
  const saved = draft.data.checkIns[0];
  assert(draft.saved.length===1 && saved.step===2 && saved.group==='学习' && saved.quota===4 &&
    saved.carryOver && !saved.quotaPinned && saved.autoIncrement && !draft.data.todayTasks.length,
    '主保存一次写入按周次数、顺延与置顶、步长和分组，不生成固定日程');
  const reopen = make(draft.data, saved.clone());
  assert(reopen.ruleTitle()==='每周 4 次' && reopen.ruleDetails()==='按次数 · 未完成顺延' && reopen.stepSummary()==='步长 +2',
    '重新编辑已保存的计划，摘要与实际设置一致');
}
const repeated = make();
repeated.name = '连续点击';
repeated.save(); repeated.save();
assert(repeated.saved.length === 1 && repeated.data.checkIns.length === 1 &&
  repeated.data.todayTasks.length === 1, '退场前双击保存只新增一个计划和一条关联日程');
assert(form.currentGroup() === '' && form.groupVisibleFromView(), '新计划默认未分组，开启分组显示时表单可见');
assert(form.groups().join(',') === '学习,生活', '读取日程共享分组目录');
form.pickGroup('学习');
assert(form.currentGroup() === '学习' && form.candidate().group === '学习', '选择已有分组进入候选计划');
assert(form.colorFromView('学习') === 'accent' && form.modifierFromView('学习').selected, '同一标签真实文字与材质表达式同步选中状态');
form.pickGroup('学习');
assert(form.currentGroup() === '' && form.colorFromView('学习') === 'soft' && !form.modifierFromView('学习').selected, '再次点击取消选中并恢复普通材质');
form.pickGroup('生活'); form.openGroupForm(); form.groupName = '  阅读  '; form.createGroup();
assert(form.currentGroup() === '阅读' && !form.creatingGroup && form.groupName === '', '创建并选中去除空白，收起输入区');
assert(form.groups().includes('阅读') && !form.data.groups.includes('阅读') && form.data.checkIns.length === 0, '新组只在当前草稿可见，不提前保存');
form.openGroupForm(); form.groupName = '阅读'; form.createGroup();
assert(form.groups().filter(value => value === '阅读').length === 1, '同名草稿分组复用，不产生重复标签');
form.openGroupForm(); form.groupName = '学习'; form.createGroup();
assert(form.currentGroup() === '学习' && form.draftGroups.length === 1, '同名已保存组直接选用，不增加草稿');
form.openGroupForm(); form.groupName = '不保存'; form.cancelGroupForm();
assert(!form.creatingGroup && form.groupName === '' && form.currentGroup() === '学习' && !form.groups().includes('不保存'), '取消创建清除输入且保留已选组');
form.openGroupForm(); form.groupName = '   '; form.createGroup();
assert(form.creatingGroup && form.currentGroup() === '学习', '空白创建不会清空原选择');
form.cancelGroupForm();
const abandoned = make(); abandoned.openGroupForm(); abandoned.groupName = '取消整页'; abandoned.createGroup(); abandoned.aboutToDisappear();
assert(!abandoned.data.groups.includes('取消整页') && abandoned.data.checkIns.length === 0, '关闭整张表单不保存计划或草稿分组');
form.name = '看网课第1节'; form.openGroupForm(); form.groupName = '  运动  '; form.save();
assert(form.saved.length === 1 && form.data.groups.includes('运动') && !form.data.groups.includes('阅读'), '直接主保存原子提交当前输入组，不提交未采用的草稿');
assert(form.data.checkIns[0].group === '运动' && form.data.todayTasks[0].group === '运动', '新计划与实际生成日程使用所选分组');
const invalid = make(); invalid.openGroupForm(); invalid.groupName = '无效计划组'; invalid.save();
assert(!!invalid.error && invalid.saved.length === 0 && !invalid.data.groups.includes('无效计划组'), '计划校验失败时不泄漏新组到全局目录');
invalid.name = '读书'; invalid.save();
assert(invalid.saved.length === 1 && invalid.data.groups.includes('无效计划组'), '修正输入后保存沿用分组草稿');
const existing = form.data.checkIns[0].clone();
const edit = make(form.data, existing);
assert(edit.currentGroup() === '运动' && edit.candidate().group === '运动', '编辑已选分组正确回填');
edit.pickGroup('生活'); edit.save();
assert(edit.data.checkIns[0].group === '生活' && edit.data.todayTasks[0].group === '生活', '编辑更换分组同步当期日程');
const external = make(edit.data, edit.data.checkIns[0].clone());
external.data = engine.reduce(external.data, Object.assign(new model.AppAction('DELETE_GROUP'), { group: '生活', section: 'today' }));
assert(external.currentGroup() === '' && external.candidate().group === '' && !external.groups().includes('生活'), '外部删除分组后，未手改的打开表单跟随清除');
external.save();
assert(!external.data.groups.includes('生活') && external.data.checkIns[0].group === '', '保存旧表单不会复活外部删除的分组');
const hidden = make(edit.data, edit.data.checkIns[0].clone()); hidden.pickGroup('学习'); hidden.data.settings.showGroups = false;
assert(!hidden.groupVisibleFromView() && hidden.candidate().group === '生活', '关闭分组显示隐藏分区并保留当前计划归属，不提交隐藏选择');
const hiddenNew = make(); hiddenNew.data.settings.showGroups = false; hiddenNew.name = '走路'; hiddenNew.creatingGroup = true; hiddenNew.groupName = '隐藏草稿'; hiddenNew.save();
assert(hiddenNew.data.checkIns[0].group === '' && !hiddenNew.data.groups.includes('隐藏草稿'), '关闭分组时主保存不创建隐藏草稿');
const failure = make(); failure.name = '失败重试'; failure.openGroupForm(); failure.groupName = '本地草稿'; failure.onSave = () => '保存失败'; failure.save();
assert(failure.error === '保存失败' && failure.currentGroup() === '本地草稿' && !failure.data.groups.includes('本地草稿'), '保存失败保留可重试选择且不污染全局');
assert(form.animations > 0 && invalid.animations > 0, '分组选择及表单展开收起通过既有布局动画与材质刷新');
// 真实表单的进度回填、脏标记与主保存透传，避免仅测试领域API而遗漏UI入口。
const progressData = fresh();
const progressPlan = Object.assign(new checkInModel.CheckInItem(), { id: 'progress-form', name: '看网课第10节', startDate: progressData.currentDate, autoIncrement: true });
const savedProgressData = engine.reduce(progressData, Object.assign(new model.AppAction('CHECKIN_SAVE'), { checkIn: progressPlan }));
const progressForm = make(savedProgressData, savedProgressData.checkIns[0].clone());
const overnight = make(savedProgressData, savedProgressData.checkIns[0].clone());
overnight.changeProgressEnabled(true); overnight.changeProgress(65);
overnight.data = engine.reduce(overnight.data, Object.assign(new model.AppAction('ROLLOVER_TO'), { key: '2026-10-28' }));
overnight.progressTargetChanged(); overnight.save();
assert(overnight.progressDate === '2026-10-27' && overnight.saved.length === 1 &&
  overnight.data.checkInRecords.some(r => r.key === '2026-10-27' && r.progress === 65) &&
  overnight.data.checkInRecords.some(r => r.key === '2026-10-28' && r.progress === null),
  '跨日后保留手动输入的原周期进度，不写入新一期');
assert(!progressForm.progressEnabled && progressForm.progressValue === 0 && !progressForm.progressDirty, '未设置进度的编辑表单默认关闭，不产生变更');
progressForm.changeProgressEnabled(true); progressForm.changeProgress(50); progressForm.save();
assert(progressForm.data.todayTasks[0].progress === 50 && !progressForm.data.todayTasks[0].completed, '表单主保存把50%同步到当前打卡日程');
const progressReopen = make(progressForm.data, progressForm.data.checkIns[0].clone());
assert(progressReopen.progressEnabled && progressReopen.progressValue === 50 && !progressReopen.progressDirty, '再次编辑回填独立周期进度，不标记为改动');
progressReopen.startDate = '2026-10-28'; progressReopen.progressTargetChanged();
assert(!progressReopen.progressEnabled && progressReopen.progressValue === 0 && progressReopen.progressDate === '2026-10-28', '移动开始日后未手改的进度显示跟随新首期，不保留旧百分比');
progressReopen.startDate = '2026-10-27'; progressReopen.progressTargetChanged();
assert(progressReopen.progressEnabled && progressReopen.progressValue === 50, '改回当前周期会恢复其已有进度');
progressReopen.changeProgress(100); progressReopen.save();
assert(progressReopen.data.todayTasks[0].completed && progressReopen.data.checkInRecords[0].status === 'completed', '表单保存100%同步完成日程及打卡记录');
const lowerProgress = make(progressReopen.data, progressReopen.data.checkIns[0].clone());
lowerProgress.changeProgress(25); lowerProgress.save();
assert(!lowerProgress.data.todayTasks[0].completed && lowerProgress.data.checkInRecords[0].status === 'ready', '表单降低进度同步取消完成');
const clearProgress = make(lowerProgress.data, lowerProgress.data.checkIns[0].clone());
clearProgress.changeProgressEnabled(false); clearProgress.save();
assert(clearProgress.data.todayTasks[0].progress === null && clearProgress.data.checkInRecords[0].progress === null, '关闭本期进度同步清除日程与周期数值');
const untouchedProgress = make(lowerProgress.data, lowerProgress.data.checkIns[0].clone());
untouchedProgress.data = engine.reduce(untouchedProgress.data, Object.assign(new model.AppAction('CHECKIN_SAVE'), { checkIn: untouchedProgress.data.checkIns[0].clone(), progress: 75 }));
untouchedProgress.changeName('课程第10节'); untouchedProgress.save();
assert(untouchedProgress.data.todayTasks[0].progress === 75 && untouchedProgress.data.todayTasks[0].text === '课程第10节', '仅改名不覆盖表单打开后外部更新的进度');
const futureProgress = make(savedProgressData, savedProgressData.checkIns[0].clone());
futureProgress.startDate = '2026-10-28'; futureProgress.changeProgressEnabled(true); futureProgress.changeProgress(50); futureProgress.save();
assert(futureProgress.data.todayTasks.length === 0 && futureProgress.data.futureTasks.length === 0 && checkInEngine.checkInEditableRecord(futureProgress.data, futureProgress.data.checkIns[0]).progress === 50, '移动开始日期并编辑进度只保存新首期，不把它放入今日或未来日程');
const futureComplete = make(futureProgress.data, futureProgress.data.checkIns[0].clone());
futureComplete.startDate = '2026-10-28'; futureComplete.changeProgress(100); futureComplete.save();
assert(futureComplete.data.todayTasks.length === 0 && futureComplete.data.checkInRecords.some(record => record.key === '2026-10-28' && record.status === 'completed' && record.advanced), '未来首期编辑到100%记录提前完成，仍隔离日程列表');
const movedFromHome = make(savedProgressData, savedProgressData.checkIns[0].clone());
movedFromHome.progressKey = '2026-10-27';
movedFromHome.startDate = '2026-10-29'; movedFromHome.progressTargetChanged();
movedFromHome.changeProgressEnabled(true); movedFromHome.changeProgress(60); movedFromHome.save();
assert(movedFromHome.progressDate === '2026-10-29' && !movedFromHome.data.todayTasks.length &&
  movedFromHome.data.checkInRecords.some(r => r.key === '2026-10-29' && r.progress === 60),
  '从首页的今日待办编辑开始日，指定日期随新首期移动并保存进度');
const changedMode = make(savedProgressData, savedProgressData.checkIns[0].clone());
changedMode.changeProgressEnabled(true); changedMode.changeProgress(60);
changedMode.frequency = 'weekly'; changedMode.quotaMode = true; changedMode.progressTargetChanged(); await changedMode.save();
assert(!changedMode.saved.length && changedMode.prompt.message.includes('60%') && !changedMode.ruleChangeHint() &&
  changedMode.prompt.message.includes('1 条关联日程') && changedMode.dialogs===1 && changedMode.progressValue===60,
  '表单不常驻变更警告，关联日程与手填进度合并在一次保存确认里，取消后草稿保留');
changedMode.choice=1;
await changedMode.save();
assert(!changedMode.progressDate && !changedMode.error && changedMode.data.checkIns[0].quota === 3 &&
  !changedMode.data.checkInRecords.length, '确认后改按次数且不提交已隐藏的进度');
{
  const withoutProgress = make(savedProgressData,savedProgressData.checkIns[0].clone());
  withoutProgress.frequency='weekly';withoutProgress.quotaMode=true;withoutProgress.progressTargetChanged();
  await withoutProgress.save();
  assert(!withoutProgress.saved.length && withoutProgress.dialogs===1 &&
    withoutProgress.prompt.message.includes('1 条关联日程') && !withoutProgress.prompt.message.includes('进度') &&
    withoutProgress.data.todayTasks.length===1, '没有进度但会移除日程时也只在保存时确认，取消不丢日程');
  withoutProgress.choice=1;await withoutProgress.save();
  assert(withoutProgress.saved.length===1 && !withoutProgress.data.todayTasks.length,
    '确认后实际移除的日程数与提醒一致');
  const newQuota=make();newQuota.name='锻炼';newQuota.frequency='weekly';newQuota.quotaMode=true;
  await newQuota.save();
  assert(newQuota.saved.length===1 && !newQuota.dialogs && !newQuota.ruleChangeHint(),
    '新建按次数计划不显示变更提醒，不弹确认');
  const futureOnly=make(futureComplete.data,futureComplete.data.checkIns[0].clone());
  futureOnly.frequency='monthly';futureOnly.quotaMode=true;futureOnly.progressTargetChanged();await futureOnly.save();
  assert(futureOnly.saved.length===1 && !futureOnly.dialogs && !futureOnly.ruleChangeHint(),
    '没有要移除的日程和未完成进度，切到按次数可直接保存');
  const editing = () => {
    const x = make(lowerProgress.data, lowerProgress.data.checkIns[0].clone());
    x.frequency='weekly';x.quotaMode=true;x.progressTargetChanged();return x;
  };
  const paused = editing();
  await Promise.all([paused.save(),paused.save()]);
  assert(paused.dialogs===1 && !paused.submitted && !paused.saved.length && paused.prompt.message.includes('25%') &&
    paused.prompt.message.includes('2026-10-27') && paused.data.todayTasks[0].progress===25,
    '双击保存只确认一次，取消后原计划和25%进度均保留');
  paused.choice=1;await paused.save();
  assert(paused.saved.length===1 && !paused.data.todayTasks.length && !paused.data.checkInRecords.length,
    '用户确认后才按原业务规则移除不再适用的关联日程及进度');
  const late = editing();late.choice=1;
  const pending = late.save();late.aboutToDisappear();await pending;
  assert(!late.saved.length, '编辑器离开后，延迟的确认不能继续提交');
  const refreshed = editing();refreshed.choice=1;
  const pending2=refreshed.save();
  refreshed.data=engine.reduce(refreshed.data, Object.assign(new model.AppAction('CHECKIN_SAVE'),
    {checkIn:refreshed.data.checkIns[0].clone(),progress:75}));await pending2;
  assert(!refreshed.saved.length && refreshed.error.includes('核对') && refreshed.data.todayTasks[0].progress===75,
    '对话框期间外部写回进度后，旧确认失效');
  const unavailable=editing();unavailable.resolvePrompt=()=>{throw new Error('系统返回')};await unavailable.save();
  assert(!unavailable.saved.length && !unavailable.confirmingChange, '系统关闭对话框保留原进度并解除重入保护');
  const dateOnly=editing();dateOnly.quotaMode=false;dateOnly.weekdays=[3];dateOnly.progressTargetChanged();
  await dateOnly.save();
  assert(!dateOnly.saved.length && dateOnly.prompt.message.includes('25%'), '固定星期排除今天也会先提醒用户即将失去进度');
  dateOnly.weekdays=[2,3];dateOnly.progressTargetChanged();await dateOnly.save();
  assert(dateOnly.saved.length===1 && dateOnly.dialogs===1 && dateOnly.data.todayTasks[0].progress===25,
    '改回包含今天的规则，无需额外确认且保留25%');
  const completed=make(progressReopen.data,progressReopen.data.checkIns[0].clone());
  completed.frequency='weekly';completed.quotaMode=true;completed.progressTargetChanged();await completed.save();
  assert(completed.saved.length===1 && !completed.dialogs && completed.data.checkInRecords[0].status==='completed',
    '已完成快照不会被移除，无需额外确认');
  const counted=engine.reduce(paused.data,Object.assign(new model.AppAction('CHECKIN_QUOTA_ADD'),
    {id:paused.data.checkIns[0].id,key:paused.data.currentDate}));
  const convert=make(counted,counted.checkIns[0].clone());
  convert.frequency='daily';convert.quotaMode=false;convert.progressTargetChanged();
  assert(convert.ruleChangeHint().includes('明天起'),'当日已有次数时解释切回固定模式的生效时间');
}
console.log(`\n打卡分组与进度表单回归：${passed} 项断言通过。`);
