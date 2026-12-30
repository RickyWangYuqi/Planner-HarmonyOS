// 卡片勾选写回回归：在内存文件系统中执行真实 CardSnapshot / CardWriter，
// 验证「卡片点方框 → 写回 data.json」的完整链路与失败保护；不验证卡片渲染与手势。
import { createRequire } from 'node:module';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import vm from 'node:vm';

const project = path.dirname(path.dirname(fileURLToPath(import.meta.url)));
const require = createRequire(import.meta.url);
const candidates = [process.env.TYPESCRIPT_PATH, 'typescript',
  'D:/Software/DevEco Studio/sdk/default/openharmony/ets/build-tools/ets-loader/node_modules/typescript',
  path.join(project, '../Planer/node_modules/typescript')];
let ts;
for (const candidate of candidates.filter(Boolean)) {
  try { ts = require(candidate); break; } catch { /* 使用已有工具链，不下载依赖。 */ }
}
if (!ts) throw new Error('请设置 TYPESCRIPT_PATH 指向现有 TypeScript 模块。');

const files = new Map();
const descriptors = new Map();
let nextDescriptor = 1;
let held = false;
let waiting = 0;
const waiters = [];
let locks = 0;
let failLock = false;
const fileIo = {
  OpenMode: { CREATE: 1, WRITE_ONLY: 2, TRUNC: 4, READ_WRITE: 8 },
  accessSync: name => files.has(name),
  readTextSync: name => {
    if (!files.has(name)) throw new Error('模拟文件不存在');
    return files.get(name);
  },
  access: async name => files.has(name),
  open: async name => {
    const file = { fd: nextDescriptor++,
      async lock(exclusive) {
        if (failLock) throw new Error('模拟加锁失败');
        if (!exclusive || name !== context.filesDir + '/data.json.lock') throw new Error('锁文件或模式错误');
        if (held) { waiting++; await new Promise(resolve => waiters.push(resolve)); }
        held = true; locks++;
      },
      unlock() { if (waiters.length) waiters.shift()(); else held = false; }
    };
    files.set(name, '');
    descriptors.set(file.fd, name);
    return file;
  },
  write: async (descriptor, text) => {
    files.set(descriptors.get(descriptor), text);
    return Buffer.byteLength(text);
  },
  fsync: async () => {},
  close: async file => { descriptors.delete(typeof file === 'number' ? file : file.fd); },
  readText: async name => {
    if (!files.has(name)) throw new Error('模拟文件不存在');
    return files.get(name);
  },
  copyFile: async (source, target) => { files.set(target, files.get(source)); },
  rename: async (source, target) => { files.set(target, files.get(source)); files.delete(source); }
};

const modules = new Map();
function load(relative) {
  const filename = path.join(project, 'entry/src/main/ets', `${relative}.ets`);
  if (modules.has(filename)) return modules.get(filename);
  const source = readFileSync(filename, 'utf8');
  const result = ts.transpileModule(source, {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 }, reportDiagnostics: true
  });
  const errors = (result.diagnostics || []).filter(item => item.category === ts.DiagnosticCategory.Error);
  if (errors.length) throw new Error(errors.map(item => item.messageText).join('\n'));
  const module = { exports: {} };
  vm.runInThisContext(`(function(require,module,exports){${result.outputText}\n})`, { filename })(request => {
    if (request === '@kit.CoreFileKit') return { fileIo };
    return load(path.join(path.dirname(relative), request));
  }, module, module.exports);
  modules.set(filename, module.exports);
  return module.exports;
}

const { CardSnapshot } = load('services/CardSnapshot');
const { CardWriter } = load('services/CardWriter');
const { Task, AppAction } = load('model/PlanerModel');
const { freshData, todayKey, addDays, reduce } = load('model/PlanerEngine');

const context = { filesDir: '/mock-sandbox' };
const dataPath = context.filesDir + '/data.json';
let passed = 0;
function assert(condition, message) {
  if (!condition) throw new Error(message);
  passed++;
  console.log(`✓ ${message}`);
}

function task(id, text, completed) {
  const item = new Task();
  item.id = id;
  item.createdAt = '2026-01-01T01:02:03.000Z';
  item.text = text;
  item.completed = completed;
  return item;
}

function seed(tasks, currentDate) {
  const data = freshData();
  if (currentDate) data.currentDate = currentDate;
  data.todayTasks = tasks;
  files.clear();
  files.set(dataPath, JSON.stringify(data));
  return data;
}

function readFileState() {
  return JSON.parse(files.get(dataPath));
}

console.log('卡片勾选写回');

seed([task('a', '写实验报告', false), task('b', '整理周计划', false)], undefined);
assert(await CardWriter.toggleToday(context, 'a') === true, '勾选已存在的当日日程返回 true');
let state = readFileState();
assert(state.todayTasks[0].completed === true, '目标日程被写为已完成');
assert(!!state.todayTasks[0].completedAt, '完成时间一并写入');
assert(state.todayTasks[1].completed === false, '其它日程不受影响');
assert(files.has(dataPath + '.bak'), '写入前保留一份备份');
assert(!files.has(dataPath + '.card.tmp'), '临时文件已清理');

assert(await CardWriter.toggleToday(context, 'a') === true, '再次点击可取消完成');
state = readFileState();
assert(state.todayTasks[0].completed === false, '取消完成后状态回退');
assert(state.todayTasks[0].completedAt === null, '取消完成同时清空完成时间');

seed([task('a', '写实验报告', false)], undefined);
const before = files.get(dataPath);
assert(await CardWriter.toggleToday(context, 'nope') === false, '未知 id 返回 false');
assert(files.get(dataPath) === before, '未知 id 不写入文件');

const yesterday = new Date();
yesterday.setDate(yesterday.getDate() - 1);
const y = `${yesterday.getFullYear()}-${String(yesterday.getMonth() + 1).padStart(2, '0')}-${String(yesterday.getDate()).padStart(2, '0')}`;
seed([task('a', '昨日未完成', false), task('b', '昨日已完成', true)], y);
const snapshot = CardSnapshot.load(context);
assert(snapshot.currentDate > y, '卡片读取时在内存中顺延到真实今天');
assert(snapshot.todayTasks.length === 1, '已完成日程顺延时归档，不留在当日');
assert(await CardWriter.toggleToday(context, 'a') === true, '顺延后的日程仍可勾选');
state = readFileState();
assert(state.currentDate === snapshot.currentDate, '写回时保留顺延后的日期，不回到旧日期');
assert(state.todayTasks[0].completed === true, '顺延后勾选状态落到文件');
assert(state.history.length === 1, '昨日已完成日程留在历史中');

const futureOnly = freshData();
futureOnly.todayTasks = [];
const futureTask = task('f', '未来任务', false);
futureTask.dueDate = '2026-12-01';
futureOnly.futureTasks = [futureTask];
files.clear();
files.set(dataPath, JSON.stringify(futureOnly));
assert(await CardWriter.toggleToday(context, 'f') === false, '未来日程不在当日勾选范围内');
assert(await CardWriter.completeFuture(context, 'f') === true, '未来日程可在卡片上直接完成');
const futureState = readFileState();
assert(!futureState.futureTasks.some(item => item.id === 'f'), '完成后从未来列表移除');
assert(futureState.history.some(entry => entry.tasks.some(item => item.id === 'f')),
  '完成后归档到当日历史');
assert(await CardWriter.completeFuture(context, 'missing') === false, '未知未来日程返回 false');

files.clear();
assert(CardSnapshot.load(context).todayTasks.length === 0, '数据文件缺失时卡片回落到空数据');
assert(await CardWriter.toggleToday(context, 'a') === false, '无数据文件时勾选不会创建文件');

const retained = freshData();
retained.settings.retainCompletedFutureUntilDue = true;
const keep = task('keep', '完成后保留', false);
keep.dueDate = addDays(todayKey(), 2);
retained.futureTasks = [keep]; files.set(dataPath, JSON.stringify(retained));
assert(await CardWriter.completeFuture(context, 'keep'), '卡片保留模式接受完成操作');
assert(readFileState().futureTasks[0].completed && readFileState().history.length === 0, '卡片写回与应用共用保留规则，不提前归档');
assert(readFileState().settings.retainCompletedFutureUntilDue, '卡片写回不丢失新设置');
assert(await CardWriter.completeFuture(context, 'keep') && !readFileState().futureTasks[0].completed, '卡片再次点击可取消未来完成');
await CardWriter.completeFuture(context, 'keep');
let persisted = readFileState();
persisted.currentDate = addDays(todayKey(), -4);
persisted.lastRolloverDate = persisted.currentDate;
persisted.futureTasks[0].dueDate = addDays(todayKey(), -1);
files.set(dataPath, JSON.stringify(persisted));
const expiredRaw = files.get(dataPath);
const expired = CardSnapshot.load(context);
assert(expired.futureTasks.length === 0 && expired.history.some(entry => entry.date === persisted.futureTasks[0].dueDate), '应用未打开时卡片同样在截止日结束后归档');
assert(files.get(dataPath) === expiredRaw, '卡片仅刷新跨日快照时不额外写文件');
let previewed = freshData();
previewed.todayTasks = [task('real-done', '真实今天完成', true)];
previewed.todayTasks[0].scheduledDate = todayKey();
previewed.todayTasks[0].completedDate = todayKey();
const later = task('later', '未来计划', false); later.dueDate = addDays(todayKey(), 2); later.scheduledDate = later.dueDate;
previewed.futureTasks = [later];
const select = new AppAction('SELECT_DATE'); select.key = addDays(todayKey(), 5);
previewed = reduce(previewed, select); files.set(dataPath, JSON.stringify(previewed));
const rawPreview = files.get(dataPath); let realView = CardSnapshot.load(context);
assert(realView.currentDate === todayKey(), '桌面卡片展示真实今天，不沿用应用保存的未来预览日期');
assert(realView.todayTasks[0].id === 'real-done' && realView.history.length === 0, '从未来预览读取卡片不会提前归档今天完成项');
assert(realView.futureTasks.some(item => item.id === 'later'), '未来预览中拉入当日的未来计划在卡片正确归回未来');
assert(files.get(dataPath) === rawPreview, '切换卡片只读视角不修改应用保存的数据');
previewed.lastRolloverDate = addDays(todayKey(), -1);
previewed.todayTasks.find(item => item.id === 'real-done').completedDate = previewed.lastRolloverDate;
files.set(dataPath, JSON.stringify(previewed)); realView = CardSnapshot.load(context);
assert(realView.history.some(entry => entry.date === previewed.lastRolloverDate && entry.tasks.some(item => item.id === 'real-done')), '应用停在未来日期时卡片仍能处理真实午夜归档');
await CardWriter.completeFuture(context, 'later');
assert(readFileState().history.some(entry => entry.date === todayKey() && entry.tasks.some(item => item.id === 'later')), '卡片从预览存储完成未来计划仍按真实今天写入历史');
assert(readFileState().currentDate === select.key, '卡片写回不重置主应用预览日期');
const { PlanerStorage } = load('services/PlanerStorage');
const pair = () => seed([task('a','日程甲',false), task('b','日程乙',false)]);
const toggle = (data,id) => reduce(data, Object.assign(new AppAction('TOGGLE_TODAY'), { id }));
const completedIds = () => readFileState().todayTasks.filter(t=>t.completed).map(t=>t.id).join(',');
const app = new PlanerStorage();
pair();
const loaded = await app.load(context);
const local = toggle(loaded,'a');
await CardWriter.toggleToday(context,'b');
const merged = await app.save(context, local);
assert(completedIds()==='a,b' && merged?.todayTasks.every(t=>t.completed), '旧内存保存合并另一条卡片勾选并返回最新快照');
assert(JSON.parse(files.get(dataPath+'.bak')).todayTasks[1].completed, '交错写入的备份保留卡片版本');
pair();
await Promise.all([CardWriter.toggleToday(context,'a'), CardWriter.toggleToday(context,'b')]);
assert(completedIds()==='a,b' && !held, '并发卡片勾选从最新文件依次执行');
pair();
const appFirst = toggle(await app.load(context),'a');
await Promise.all([app.save(context, appFirst), CardWriter.toggleToday(context,'b')]);
assert(completedIds()==='a,b', '主应用先提交时，卡片读写不会覆盖主应用更改');
// 两份独立的模块缓存模拟两个运行时，只共享内存文件系统及其阻塞文件锁。
modules.clear();
const OtherWriter = load('services/CardWriter').CardWriter;
for (const cardFirst of [true, false]) {
  pair();
  const appChange = toggle(await app.load(context),'a');
  const before = waiting;
  const writeApp = () => app.save(context, appChange);
  const writeCard = () => OtherWriter.toggleToday(context,'b');
  await Promise.all(cardFirst ? [writeCard(), writeApp()] : [writeApp(), writeCard()]);
  assert(waiting > before && !held && !waiters.length && completedIds() === 'a,b',
    '独立模块队列跨锁等待后保留两端更改，先写入的是' + (cardFirst ? '卡片' : '应用'));
}
const { CheckInItem } = load('model/CheckInModel');
const plan = Object.assign(new CheckInItem(), { id: 'reading', name:'阅读', startDate: todayKey() });
const withPlan = reduce(pair(), Object.assign(new AppAction('CHECKIN_SAVE'), { checkIn: plan }));
files.set(dataPath, JSON.stringify(withPlan));
const linkId = withPlan.todayTasks.find(t => t.checkInId === plan.id).id;
const pendingApp = toggle(await app.load(context),'a');
await OtherWriter.toggleToday(context,linkId);
const both = await Promise.all([app.save(context, pendingApp), app.save(context, toggle(pendingApp,'b'))]);
assert(both[1]?.checkInRecords[0].status === 'completed' && readFileState().todayTasks.every(t => t.completed) &&
  readFileState().checkInRecords[0].completedAt === readFileState().todayTasks.find(t => t.id === linkId).completedAt,
  '连续排队的两次本地保存重放卡片打卡，保持日程、记录与完成时间一致');
pair();
const same = toggle(await app.load(context),'a');
await OtherWriter.toggleToday(context,'a');
const storedSame = files.get(dataPath);
assert(await rejected(app.save(context,same)) && files.get(dataPath) === storedSame, '同一日程冲突时不自动二次切换');
pair();
const original = await app.load(context);
await OtherWriter.toggleToday(context,'b');
assert(await rejected(app.save(context,toggle(original,'a'),'',false)), '备份整份替换不自动重放外部勾选');
const tomorrow = reduce(original,Object.assign(new AppAction('SELECT_DATE'),{key:addDays(todayKey(),1)}));
assert(await rejected(app.save(context,tomorrow)) && completedIds() === 'b', '预览跨视图时不自动合并');
const renamed = readFileState(); renamed.todayTasks[1].text = '同时改名';
files.set(dataPath,JSON.stringify(renamed));
assert(await rejected(app.save(context,toggle(original,'a'))) && readFileState().todayTasks[1].text === '同时改名',
  '外部勾选附带改名时不覆盖正文');
const options = original.clone(); options.settings.autoNumber = !original.settings.autoNumber;
files.set(dataPath,JSON.stringify(options));
assert(await rejected(app.save(context,toggle(original,'a'))), '外部只改设置也提示冲突');
files.clear();
const virgin = new PlanerStorage(); const blank = await virgin.load(context);
files.set(dataPath,JSON.stringify(original));
assert(await rejected(virgin.save(context,blank)) && readFileState().todayTasks.length===2, '首次空加载后出现的外部文件不能被覆盖');
pair();
const stale = toggle(await app.load(context),'a');
const other = readFileState();
other.todayTasks[0].text='外部更新';
const changed = JSON.stringify(other);
files.set(dataPath, changed);
async function rejected(operation) { try { await operation; return false; } catch { return true; } }
assert(await rejected(app.save(context, stale)) && files.get(dataPath)===changed && app.conflictRaw===changed,
  '无法证明安全的外部修改保留原文件并返回冲突');
other.todayTasks[1].text='对话框期间再次修改';
const newer = JSON.stringify(other);
files.set(dataPath,newer);
assert(await rejected(app.save(context, stale, changed)) && files.get(dataPath)===newer,
  '确认后文件再次变化，旧确认无效');
await app.save(context,stale,newer);
assert(completedIds()==='a' && files.get(dataPath+'.bak')===newer, '仅对确认的具体版本执行替换，备份保留该版本');
const bad = JSON.stringify({ version:1, todayTasks:stale.todayTasks });
files.set(dataPath, bad);
await rejected(CardWriter.toggleToday(context,'a'));
assert(await rejected(app.save(context,stale)) && files.get(dataPath)===bad && !app.conflictRaw,
  '无效外部文件不能被卡片或主应用覆盖，也不能提示强制替换');
pair();
failLock=true;
assert(await rejected(CardWriter.toggleToday(context,'a')) && !completedIds(), '锁失败时不降级为无锁写入');
failLock=false;
assert(await CardWriter.toggleToday(context,'a') && locks>0 && !held && !descriptors.size, '失败不堵塞下次写入，锁与描述符均释放');
// 执行卡片提供方接收方法，只替换系统刷新和日志。
const providerPath = path.join(project,'entry/src/main/ets/entryformability/EntryFormAbility.ets');
const provider = readFileSync(providerPath,'utf8');
const begin = provider.indexOf('  private async handleEvent(');
const end = provider.indexOf('\n  }',begin);
if (begin < 0 || end < 0) throw new Error('缺少卡片消息入口');
const messages = [], refreshed = [];
const receiveContext = { CardWriter, DOMAIN: 0, TAG: '', hilog: {
  info(){}, warn(_d,_t,message){messages.push(message);}, error(_d,_t,message){messages.push(message);}
} };
const harness = 'class Provider {\n' + provider.slice(begin,end + 4) + '\n}\nglobalThis.provider = new Provider()';
vm.runInNewContext(ts.transpileModule(harness,{compilerOptions:{target:ts.ScriptTarget.ES2021}}).outputText,receiveContext);
const service = receiveContext.provider;
service.context = context;
service.refresh = async id => refreshed.push(id);
service.refreshAll = async () => refreshed.push('all');
const event = body => service.handleEvent('card',typeof body === 'string' ? body : JSON.stringify(body));
pair();
const tap = { action:'toggle', id:'a', expectedMark:'0' };
await Promise.all([event({params:tap}),event(tap)]);
assert(completedIds() === 'a' && refreshed[0] === 'card' && refreshed.includes('all'),
  '同一未完成画面重复发出的扁平和嵌套消息只勾选一次');
await event({...tap,expectedMark:'1'});
assert(!completedIds(), '看到已完成状态后仍可再次点击撤销');
await event('refresh');
assert(refreshed.at(-1) === 'card', '兼容非结构化刷新');
await event('损坏');
assert(messages.at(-1).includes('解析'), '坏消息归类为解析错误');
failLock = true;
await event(tap);
assert(messages.at(-1).includes('日程操作失败') && !completedIds() && refreshed.at(-1) === 'card', '写入失败时正确归类并回读本卡');
failLock = false;
files.set(dataPath, JSON.stringify(retained));
const complete = { action:'completeFuture', id:'keep', expectedMark:'0', expectedRetention:'1' };
await event({...complete, expectedRetention:'0'});
assert(!readFileState().futureTasks[0].completed, '未来日程保留策略发生变化时拒绝旧卡片操作');
await Promise.all([event(complete), event(complete)]);
assert(readFileState().futureTasks[0].completed, '保留模式未来日程重复消息只切换一次');
await event({action:'completeFuture', id:'keep'});
assert(!readFileState().futureTasks[0].completed && !descriptors.size, '仍兼容旧卡片无状态字段的消息');
console.log(`\n卡片写回：${passed} 项通过`);
