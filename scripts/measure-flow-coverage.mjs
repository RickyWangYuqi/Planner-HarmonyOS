// 独立进程运行。只在 Node 读取真实 ArkTS 源码时插桩，不改文件，不加载设备 API。
// 统计 if / 三元条件的真假两侧。动作名另计，进入 reduce 也可能被拒绝。
// 不含逻辑短路子条件、循环、catch、原生渲染、手势或系统接口的覆盖率。
import fs from 'node:fs';
import path from 'node:path';
import { createRequire, syncBuiltinESMExports } from 'node:module';
import { fileURLToPath } from 'node:url';

const project = fileURLToPath(new URL('../', import.meta.url));
const require = createRequire(import.meta.url);
let ts;
for (const location of [process.env.TYPESCRIPT_PATH, 'typescript', path.join(project, '../Planer/node_modules/typescript'),
  'D:/Software/DevEco Studio/sdk/default/openharmony/ets/build-tools/ets-loader/node_modules/typescript'].filter(Boolean)) {
  try { ts = require(location); break; } catch { /* 仅使用已有依赖。 */ }
}
if (!ts) throw new Error('请设置 TYPESCRIPT_PATH 指向现有 TypeScript 模块。');

const tests = ['engine', 'checkin', 'checkin-editor-groups', 'checkin-view', 'checkin-navigation', 'checkin-archive',
  'checkin-history', 'checkin-backfill', 'editor', 'index-sheets', 'scroll-form', 'card-write', 'storage', 'task-card'];
const targets = new Set(['CompletionProgress', 'PlanerEngine', 'CheckInEngine', 'PlanerStorage', 'CardWriter', 'ScheduleFile',
  'LocalBackup', 'GestureTransfer', 'GestureBatch', 'BackupFile', 'GestureBatchLink', 'TaskGestureProbe']);
const files = new Map(), counters = [], actions = new Set(), calls = new Set();
function instrument(code, name) {
  const source = ts.createSourceFile(name + '.ts', code, ts.ScriptTarget.Latest, true, ts.ScriptKind.TS);
  const edits = [], conditions = [];
  const isEngine = name === 'PlanerEngine' || name === 'CheckInEngine';
  function visit(node) {
    if (ts.isIfStatement(node) || ts.isConditionalExpression(node)) {
      const expr = ts.isIfStatement(node) ? node.expression : node.condition;
      const id = counters.push(0) - 1;
      const line = source.getLineAndCharacterOfPosition(expr.getStart(source)).line + 1;
      conditions.push({ id, line, expression: expr.getText(source).replace(/\s+/g, ' ').slice(0, 96) });
      edits.push([expr.getStart(source), 'globalThis.__planerCondition(' + id + ',('], [expr.end, '))']);
    }
    if (name === 'PlanerEngine' && ts.isFunctionDeclaration(node) && node.name?.text === 'reduce') {
      edits.push([node.body.getStart(source) + 1, ' globalThis.__planerAction(action.type); ']);
    }
    if (isEngine && ts.isCaseClause(node) && ts.isStringLiteral(node.expression)) actions.add(node.expression.text);
    if (isEngine && ts.isBinaryExpression(node) && node.left.getText(source) === 'action.type' &&
      ts.isStringLiteral(node.right)) actions.add(node.right.text);
    ts.forEachChild(node, visit);
  }
  visit(source);
  for (const [offset, text] of edits.sort((a, b) => b[0] - a[0])) code = code.slice(0, offset) + text + code.slice(offset);
  files.set(name, { code, conditions });
  return code;
}

const read = fs.readFileSync;
const log = console.log;
try {
  globalThis.__planerCondition = (id, value) => { counters[id] |= value ? 1 : 2; return value; };
  globalThis.__planerAction = name => calls.add(name);
  fs.readFileSync = function (filename, ...args) {
    const code = read(filename, ...args);
    if (typeof filename !== 'string' || typeof code !== 'string' || !filename.endsWith('.ets')) return code;
    const name = path.basename(filename, '.ets');
    if (!targets.has(name)) return code;
    return files.get(name)?.code ?? instrument(code, name);
  };
  syncBuiltinESMExports();
  if (!process.argv.includes('--verbose')) console.log = () => {};
  for (const test of tests) await import('./test-' + test + '.mjs');
} finally {
  fs.readFileSync = read;
  syncBuiltinESMExports();
  console.log = log;
  delete globalThis.__planerCondition;
  delete globalThis.__planerAction;
}
const missing = [...actions].filter(name => !calls.has(name));
log('插桩通过的脚本', tests.length, '进入 reduce 的已知动作', actions.size - missing.length, '/', actions.size);
if (missing.length) log('未触达动作', missing.join(', '));
for (const name of targets) {
  const unit = files.get(name);
  if (!unit) throw new Error('没有读取 ' + name);
  const total = unit.conditions.length * 2;
  const hit = unit.conditions.reduce((n, c) => n + (counters[c.id] === 3 ? 2 : counters[c.id] ? 1 : 0), 0);
  log(name, hit + '/' + total, total ? (100 * hit / total).toFixed(1) + '%' : '无条件');
  if (process.argv.includes('--missing')) {
    for (const { id, line, expression } of unit.conditions) {
      if (counters[id] !== 3) log('  L' + line, ['两侧均缺', '缺假', '缺真'][counters[id]], expression);
    }
  }
}
