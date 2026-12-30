// 在内存中执行存储、备份和传送服务。不存在真实沙箱写入、设备连接或系统分享。
import { deflateSync, inflateSync } from 'node:zlib';
import { createRequire } from 'node:module';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import vm from 'node:vm';

const project = path.dirname(path.dirname(fileURLToPath(import.meta.url)));
const require = createRequire(import.meta.url);
const candidates = [process.env.TYPESCRIPT_PATH, 'typescript', path.join(project, '../Planer/node_modules/typescript'),
  'D:/Software/DevEco Studio/sdk/default/openharmony/ets/build-tools/ets-loader/node_modules/typescript'];
let ts;
for (const candidate of candidates.filter(Boolean)) {
  try { ts = require(candidate); break; } catch { /* 使用现有工具链，不下载依赖。 */ }
}
if (!ts) throw new Error('请设置 TYPESCRIPT_PATH 指向现有 TypeScript 模块。');
const files = new Map();
const descriptors = new Map();
let nextDescriptor = 1;
let failWrite = false;
let shortWrite = false;
const selected = { save: [], read: [], denied: false };
const picker = { DocumentViewPicker: class {
  async save() { return selected.save; }
  async select() { if (selected.denied) throw new Error('模拟授权拒绝'); return selected.read; }
} };
const util = {
  Type: { BASIC_URL_SAFE: 0 },
  Base64Helper: class {
    encodeToStringSync(bytes) { return Buffer.from(bytes).toString('base64url'); }
    decodeSync(text) { return Uint8Array.from(Buffer.from(text,'base64url')); }
  },
  TextEncoder: class { encodeInto(text) { return mockByteLength ? {byteLength:mockByteLength} : new TextEncoder().encode(text); } },
  TextDecoder: class extends TextDecoder { decodeToString(bytes) { return this.decode(bytes); } }
};
let readOffset = 0;
let mockByteLength = 0;
let reportedSize;
let syncCount = 0;
const fileIo = {
  OpenMode: { READ_ONLY: 0, CREATE: 1, WRITE_ONLY: 2, TRUNC: 4, READ_WRITE: 8 },
  access: async name => files.has(name),
  open: async (name, mode) => {
    const file = { fd: nextDescriptor++, lock: async () => {}, unlock() {} };
    if (mode === 0) readOffset = 0;
    else if (!files.has(name) || (mode & 4)) files.set(name, '');
    descriptors.set(file.fd, name);
    return file;
  },
  write: async (descriptor, text) => {
    if (failWrite) { failWrite = false; throw new Error('模拟磁盘写入失败'); }
    const value = shortWrite ? text.slice(0, 10) : text;
    shortWrite = false;
    files.set(descriptors.get(descriptor), value);
    return Buffer.byteLength(value);
  },
  fsync: async () => { syncCount++; },
  stat: async descriptor => ({ size: reportedSize ?? files.get(descriptors.get(descriptor)).byteLength }),
  read: async (descriptor, buffer) => {
    const bytes = new Uint8Array(files.get(descriptors.get(descriptor)));
    const chunk = bytes.subarray(readOffset, readOffset + Math.min(37, buffer.byteLength));
    new Uint8Array(buffer).set(chunk);
    readOffset += chunk.byteLength;
    return chunk.byteLength;
  },
  close: async file => { descriptors.delete(typeof file === 'number' ? file : file.fd); },
  readText: async name => {
    if (!files.has(name)) throw new Error('模拟文件不存在');
    return files.get(name);
  },
  copyFile: async (source, target) => { files.set(target, files.get(source)); },
  rename: async (source, target) => { files.set(target, files.get(source)); files.delete(source); }
};
let compressionError = false;
const zlib = { ReturnStatus: { OK: 0 }, CompressLevel: {},
  async createZip() {
    return {
      compressBound: size => size * 2 + 100,
      compress2(dest, bytes) {
        if (compressionError) throw new Error('模拟底层错误');
        const zipped = deflateSync(new Uint8Array(bytes));
        new Uint8Array(dest).set(zipped);
        return { status: 0, destLen: zipped.length };
      },
      uncompress(dest, bytes) {
        const data = inflateSync(new Uint8Array(bytes), {maxOutputLength: dest.byteLength});
        new Uint8Array(dest).set(data);
        return { status: 0, destLen: data.length };
      }
    };
  }
};
let supported = false;
let gesture;
const share = {
  harmonyShare: { on: (_event,_win,callback) => { gesture = callback; }, off: () => { gesture = undefined; } },
  systemShare: { SharedData: class { constructor(payload) { Object.assign(this,payload); } } }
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
  vm.runInThisContext(`(function(require,module,exports,canIUse){${result.outputText}\n})`, { filename })(request => {
    if (request === '@kit.CoreFileKit') return { fileIo, picker };
    if (request === '@kit.ArkTS') return { util };
    if (request === '@kit.BasicServicesKit') return { zlib };
    if (request === '@kit.ArkUI') return { window: {getLastWindow: async () => ({getWindowProperties:()=>({id: 42})})} };
    if (request === '@kit.ArkData') return {uniformTypeDescriptor: {UniformDataType:{HYPERLINK:'link'}}};
    if (request === '@kit.ShareKit') return share;
    return load(path.join(path.dirname(relative), request));
  }, module, module.exports, () => supported);
  modules.set(filename, module.exports);
  return module.exports;
}
const { PlanerStorage } = load('services/PlanerStorage');
const { AppData, Task } = load('model/PlanerModel');
const { freshData } = load('model/PlanerEngine');
const context = { filesDir: '/mock-sandbox' };
const dataPath = context.filesDir + '/data.json';
let passed = 0;
function assert(condition, message) {
  if (!condition) throw new Error(message);
  passed++;
  console.log(`✓ ${message}`);
}
async function failed(promise) {
  try { await promise; return false; } catch { return true; }
}
const storage = new PlanerStorage();
const initial = await storage.load(context);
assert(initial instanceof AppData, '首次加载返回有效 AppData 实例');
assert(files.size === 0, '首次加载不创建或改写任何数据文件');
for (const suffix of ['.card.tmp', '.bak.tmp', '.tmp', '.bak']) {
  files.set(dataPath + suffix, '待恢复');
  assert(await failed(new PlanerStorage().load(context)), '缺主文件时识别残留 ' + suffix);
  files.delete(dataPath + suffix);
}
await storage.save(context, initial);
assert(files.has(dataPath) && !files.has(dataPath + '.tmp'), '完整保存后原子替换主文件');
assert(!files.has(dataPath + '.bak'), '首次保存不虚构上一版备份');
const first = initial.clone();
const task = new Task();
task.id = 'one';
task.text = '第一版';
first.todayTasks.push(task);
const firstSave = storage.save(context, first);
first.todayTasks[0].text = '调用后修改';
const second = first.clone();
second.todayTasks[0].text = '最终版';
const secondSave = storage.save(context, second);
await Promise.all([firstSave, secondSave]);
assert(JSON.parse(files.get(dataPath)).todayTasks[0].text === '最终版', '连续保存按调用次序提交最新数据');
assert(JSON.parse(files.get(dataPath + '.bak')).todayTasks[0].text === '第一版', '备份保留调用时固定的前一版快照');
const roundTrip = await storage.load(context);
assert(roundTrip.todayTasks[0] instanceof Task && roundTrip.settings.clone(), '重读后还原模型实例方法');
const correctText = files.get(dataPath);
for (const invalid of [{ history: [{ date: '2026-11-01', tasks: '损坏' }] },
  { todayTasks: [task, task] }, { lastRolloverDate: '2026-02-30' }, { checkIns: [{}] }]) {
  const invalidText = JSON.stringify({ ...JSON.parse(correctText), ...invalid });
  files.set(dataPath, invalidText);
  const reader = new PlanerStorage();
  assert(await failed(reader.load(context)) && await failed(reader.save(context, initial)) &&
    files.get(dataPath) === invalidText, '有损迁移前阻止覆盖损坏的内层字段 ' + Object.keys(invalid)[0]);
}
files.set(dataPath, '{ broken json');
assert(await failed(storage.load(context)), '坏 JSON 明确报告读取失败');
assert(await failed(storage.save(context, initial)), '读取失败后禁止覆盖原文件');
assert(files.get(dataPath) === '{ broken json', '坏 JSON 原文件保持不变');
files.delete(dataPath);
assert(await failed(storage.load(context)), '发现孤立备份时不当作空白首次启动');
files.set(dataPath, correctText);
await storage.load(context);
failWrite = true;
assert(await failed(storage.save(context, freshData())), '写入失败返回可处理错误');
assert(files.get(dataPath) === correctText, '写入失败保留完整旧主文件');
await storage.save(context, roundTrip);
assert(files.get(dataPath) === JSON.stringify(roundTrip), '一次写入失败后后续保存仍可恢复');
shortWrite = true;
assert(await failed(storage.save(context, freshData())), '写入不完整时拒绝提交主文件');
assert(files.get(dataPath) === JSON.stringify(roundTrip), '短写保持旧主文件不变');
assert(await failed(new PlanerStorage().save(context, freshData())), '未加载实例禁止保存');
assert(descriptors.size === 0, '成功与失败路径均关闭文件描述符');
const { selectBackup, exportBackup } = load('services/BackupFile');
const beforeBackup = files.get(dataPath);
files.delete(dataPath);
assert(await failed(storage.save(context,roundTrip)) && !files.has(dataPath), '旧页面不能在主文件丢失后自行重建');
files.set(dataPath,'');
assert(await failed(storage.save(context,roundTrip)) && files.get(dataPath) === '', '主文件变为空文本时停止写入');
files.set(dataPath,beforeBackup);
mockByteLength = 64 * 1024 * 1024 + 1;
assert(await failed(exportBackup(context,roundTrip)), '模拟编码结果超出 64 MB，在调用保存窗口前拒绝导出');
mockByteLength = 0;
const backupName = 'mock://backup.json';
assert(!(await exportBackup(context, roundTrip)) && (await selectBackup(context)) === null &&
  !files.has(backupName), '系统选择器取消导出、导入都不创建文件');
selected.denied = true;
assert(await failed(selectBackup(context)) && !descriptors.size, '选择器拒绝访问时不打开文件');
selected.denied = false;
selected.save = selected.read = [backupName];
const syncBefore = syncCount;
shortWrite = true;
assert(await failed(exportBackup(context, roundTrip)) && syncCount === syncBefore && !descriptors.size,
  '备份短写不报告导出成功，释放文件');
assert(await exportBackup(context, roundTrip) && syncCount === syncBefore + 1 &&
  (await selectBackup(context)).todayTasks[0].text === '最终版' && !descriptors.size,
  '重新导出同步成功，分段读取跨 UTF-8 字符并正确还原');
for (reportedSize of [0, 64 * 1024 * 1024 + 1, files.get(backupName).byteLength + 1]) {
  assert(await failed(selectBackup(context)) && !descriptors.size, '空文件、超限和提前 EOF 关闭文件，大小 ' + reportedSize);
}
reportedSize = undefined;
files.set(backupName, Uint8Array.of(255).buffer);
assert(await failed(selectBackup(context)) && files.get(dataPath) === beforeBackup && !descriptors.size,
  '损坏编码拒绝导入，所有备份操作均未修改主文件');
const { batchSnapshot, batchPrefix, mergeBatch } = load('model/GestureBatch');
const { batchLink, readBatch } = load('services/GestureBatchLink');
const batch = batchSnapshot(roundTrip);
const link = await batchLink(batch);
const decoded = await readBatch(link);
const merged = mergeBatch(freshData(), decoded);
assert(decoded === batch && merged.message().includes('1 条日程') &&
  mergeBatch(merged.data,decoded).message().includes('已包含'), '批量压缩传送往返不丢内容，重复接收显示已包含');
for (const invalid of ['bad', batchPrefix + '0.x', batchPrefix + '16777217.x',
  batchPrefix + '12.bad', link.replace(/data=\d+\./,'data=50000.'), link + 'a'.repeat(90*1024)]) {
  assert(await failed(readBatch(invalid)), '传送长度、前缀、内容损坏时拒绝整批导入');
}
compressionError = true;
assert(await failed(batchLink(batch)), '压缩接口异常不发送半份数据');
compressionError = false;
mockByteLength = 16 * 1024 * 1024 + 1;
assert(await failed(batchLink(batch)), '模拟原文超过 16 MB 时整批拒绝压缩');
mockByteLength = 0;
const createZip = zlib.createZip;
zlib.createZip = async () => ({compressBound: () => 1, compress2: () => ({status:-1})});
assert(await failed(batchLink(batch)), '压缩接口返回失败码时中断发送');
zlib.createZip = createZip;
const Base64Helper = util.Base64Helper;
util.Base64Helper = class { encodeToStringSync() {return 'x'.repeat(90*1024);} };
assert(await failed(batchLink(batch)), '最终链接超过 90 KB 不截断发送');
util.Base64Helper = Base64Helper;
const { TaskGestureProbe } = load('services/TaskGestureProbe');
const probe = new TaskGestureProbe();
const sent = [], notices = [];
const target = {share: async payload => sent.push(payload.content)};
const notify = text => notices.push(text);
await probe.start(context, () => 'old', '日程', notify);
assert(!gesture, '设备无分享能力时不注册监听');
supported = true;
let content = 'first';
await probe.start(context, () => content, '日程', notify);
content = 'latest'; await gesture(target);
assert(sent.join() === 'latest', '握拳时才读取最新单条内容');
await probe.start(context, () => batchLink(batch), '批量', notify);
await gesture(target);
assert(sent[1] === link, '异步批量链接交付模拟分享目标');
await gesture({share:async()=>{throw new Error('模拟无法提交');}});
assert(notices.at(-1).includes('未能提交'), '系统分享提交失败向用户提示');
let late;
await probe.start(context, () => new Promise((_, reject) => {late = reject;}), '批量', notify);
const pending = gesture(target);
probe.stop(); late(new Error('已离开的页面')); await pending;
assert(!gesture && notices.length === 1 && sent.length === 2, '退出页面后迟到的失败回调不打断新页面');
const opening = probe.start(context,()=>link,'批量',notify);
probe.stop(); await opening;
assert(!gesture,'窗口尚未就绪就离开不注册旧监听');
await probe.start(context,()=>{throw new Error('当前没有日程');},'批量',notify);
await gesture(target);
assert(notices.at(-1).includes('当前没有日程'),'当前页面生成链接失败时给出原因');
const stale = gesture;
await probe.start(context,()=>link,'批量',notify);
await stale(target);
assert(sent.length === 2 && notices.length === 2,'旧页面监听触发时不发送内容');
const lateSuccess = gesture(target);probe.stop();await lateSuccess;
assert(sent.length === 2,'生成链接后页面失效，不再发起传送');
const register = share.harmonyShare.on;
share.harmonyShare.on = () => { throw new Error('模拟窗口不可用'); };
await probe.start(context,()=>link,'日程',notify);
assert(notices.at(-1).includes('窗口无法启用'),'注册失败时提示当前窗口不支持');
share.harmonyShare.on = register;
console.log(`存储、备份与传送：${passed} 项通过（内存 mock，未运行设备 API）。`);
