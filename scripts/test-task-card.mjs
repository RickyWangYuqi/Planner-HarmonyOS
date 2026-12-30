// 日程卡片布局回归：延期 / 进度显示条件与元信息同一行结构。
// 只做方法级与结构级验证，不模拟 ArkUI 渲染、换行测量或真实设备字体。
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
const engine = loadModel('PlanerEngine');
const cardPath = path.join(project, 'entry/src/main/ets/components/TaskCardView.ets');
const cardSource = readFileSync(cardPath, 'utf8');

let passed = 0;
function assert(condition, message) { if (!condition) throw new Error(message); passed++; console.log('  ✓ ' + message); }

// 只编译属性与方法，Builder 与渲染节点不参与。
const start = cardSource.indexOf('@Component');
const end = cardSource.indexOf('  @Builder', start);
if (start < 0 || end < 0) throw new Error('TaskCardView 方法提取边界已变化');
const classSource = cardSource.slice(start, end)
  .replace('@Component', '').replace('export struct TaskCardView', 'class TaskCardView')
  .replace(/@StorageProp\('[^']+'\)\s*/g, '').replace(/@Watch\('[^']+'\)\s*/g, '')
  .replace(/@(?:Prop|State)\s+/g, '') + '\n}\nglobalThis.ComponentClass = TaskCardView;';
let clock = 1000;
const context = vm.createContext({
  ...model, ...engine, ...loadModel('../components/ToggleGuard'), console,
  Date: class extends Date { static now() { return clock; } },
  Palette: class {}, Materials: { fallback: () => '' }, Motion: { reveal: () => ({}) }
});
vm.runInContext(transpile(classSource, cardPath), context, { filename: cardPath });
const Card = context.ComponentClass;

function task(fields = {}) {
  return Object.assign(new model.Task(), { id: 'layout', text: '布局验证', scheduledDate: '2026-11-09' }, fields);
}
function card(fields = {}, props = {}) {
  const value = new Card();
  Object.assign(value, { realDate: '2026-11-09', viewedDate: '2026-11-09' }, props);
  value.task = task(fields);
  return value;
}

{
  const c = card();
  let clicks = 0;
  c.onToggle = () => { clicks++; };
  c.toggleTask(); clock += 305; c.toggleTask();
  assert(clicks === 1, '同一日程连点不会在刚完成后立即撤销');
  clock += 95; c.toggleTask();
  assert(clicks === 2, '日程完成后可以正常撤销');
  c.task = task({ id: 'another' }); c.toggleTask();
  assert(clicks === 3, '不同日程互不阻塞');
}

console.log('1) 延期提示的显示时机');
assert(card({ completed: true }, { showDates: true }).toggleLabel() === '标记为未完成，布局验证', '旧版已完成的未来日程可撤销，读屏提示与点击效果一致');
assert(card({ completed: true, dueDate: '2026-11-09' },
  { showDates: true, retainCompletedFutureUntilDue: true }).toggleLabel() === '标记为未完成，布局验证', '保留至截止日可撤销且能区分具体日程');
assert(card({ scheduledDate: '2026-11-10', dueDate: '2026-11-10' }, { viewedDate: '2026-11-10' })
  .toggleLabel().includes('归入历史'), '预览提前完成时读出归档后果');
assert(card({ scheduledDate: '2026-11-07' }).delayLabel() === '延期 2 天', '真实今天已过计划日时显示实际延期天数');
assert(card({ scheduledDate: '2026-11-09' }, { viewedDate: '2026-11-10' }).delayLabel() === '预计延期 1 天', '浏览未来时对尚未到期的旧计划显示预计延期');
assert(card({ scheduledDate: '2026-11-07' }, { viewedDate: '2026-11-10' }).delayLabel() === '延期 2 天', '浏览未来不把已真实延期的旧计划降级为预计延期');
assert(card({ scheduledDate: '2026-11-09', completed: true }).delayLabel() === '' && card({ scheduledDate: '' }).delayLabel() === '', '已完成或没有计划日的日程不显示延期提示');

console.log('2) 进度条显示条件');
assert(card({ progress: 50 }).showProgress() === true, '设置进度的未完成日程显示进度条');
assert(card({ progress: 0 }).showProgress() === true, '零进度也显示进度条，不把 0 当作未设置');
assert(card({ progress: 50, completed: true }).showProgress() === false, '已完成日程不显示进度条');
assert(card({ progress: null }, { showDefaultProgress: true }).showProgress() === true, '开启未设进度默认显示 0% 时未完成日程也显示进度条');
assert(card({ progress: null }).showProgress() === false, '关闭默认显示时未设进度不显示进度条');

console.log('3) 元信息同一行结构');
const metaStart = cardSource.indexOf('Flex({ direction: FlexDirection.Row, wrap: FlexWrap.Wrap');
const metaEnd = cardSource.indexOf('}.width(\'100%\')', metaStart);
assert(metaStart > 0 && metaEnd > metaStart, '日期、延期与进度共用一个可换行的行容器');
const metaBlock = cardSource.slice(metaStart, metaEnd);
assert(metaBlock.includes('this.dateChip()') && metaBlock.includes('this.delayChip()') && metaBlock.includes('this.progressChip()'), '同一行依次放置日期、延期与进度');
assert(metaBlock.indexOf('this.delayChip()') < metaBlock.indexOf('this.progressChip()'), '延期提示排在进度条之前，进度条不再被提示单独挤到下一行');
assert(metaBlock.includes('this.dateChip()') && metaBlock.indexOf('this.dateChip()') < metaBlock.indexOf('this.progressChip()'), '未来日程的日期与进度条在同一行并排');
assert(!/if \(taskDelayText[\s\S]*?Text\(taskDelayText/.test(cardSource), '不再保留独立的延期整行和进度整行旧布局');

console.log(`日程卡片布局回归通过：${passed} 项。`);
