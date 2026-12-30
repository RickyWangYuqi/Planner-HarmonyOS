import { common } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';
import { AppAction, AppData, Task } from '../model/PlanerModel';
import { freshData, parseStoredData, realDateOf, reduce } from '../model/PlanerEngine';
import { ScheduleFile } from './ScheduleFile';

// 只自动合并能用当日勾选完整重放的外部变化。当天的打卡、进度和锚点都走原 reducer。
// 改了同一任务、跨日、归档等不能证明安全的组合留给用户选择。
function replayToggle(data: AppData, target: Task): AppData {
  const action = new AppAction('TOGGLE_TODAY');
  action.id = target.id;
  const next = reduce(data, action);
  const changed = next.todayTasks.find(task => task.id === target.id);
  if (changed) changed.completedAt = target.completedAt;
  if (target.checkInId) {
    const record = next.checkInRecords.find(r => r.itemId === target.checkInId && r.key === target.checkInKey);
    if (record) record.completedAt = target.completedAt || '';
  }
  return next;
}

function mergeToggles(base: string, external: AppData, local: string, raw: string): AppData | undefined {
  if (!base) return undefined;
  let original = parseStoredData(base);
  let result = parseStoredData(local);
  // 迁移、未知字段或额外修改不能因规范化而在比较中消失。
  if (JSON.stringify(result) !== local || JSON.stringify(external) !== raw) return undefined;
  const date = realDateOf(original);
  if (date !== realDateOf(external) || date !== realDateOf(result) || original.currentDate !== date ||
    external.currentDate !== date || result.currentDate !== date) return undefined;
  for (const target of external.todayTasks) {
    const old = original.todayTasks.find(task => task.id === target.id);
    if (!old || old.completed === target.completed) continue;
    const pending = result.todayTasks.find(task => task.id === target.id);
    if (!pending || JSON.stringify(pending) !== JSON.stringify(old)) return undefined;
    original = replayToggle(original, target);
    result = replayToggle(result, target);
    const merged = result.todayTasks.find(task => task.id === target.id);
    if (JSON.stringify(merged) !== JSON.stringify(target)) return undefined;
  }
  return JSON.stringify(original) === raw ? result : undefined;
}

export class PlanerStorage {
  private loadedPath: string = '';
  private baseRaw: string = '';
  conflictRaw: string = '';

  get snapshot(): string { return this.baseRaw; }

  // 仅在页面确认采纳时推进基线，过期的异步读取不能解除冲突。
  adopt(raw: string): void {
    this.baseRaw = raw;
    this.conflictRaw = '';
  }

  async load(context: common.UIAbilityContext): Promise<AppData> {
    const dataPath = context.filesDir + '/data.json';
    this.loadedPath = '';
    this.adopt('');
    try {
      if (!(await fileIo.access(dataPath))) {
        for (const suffix of ['.bak', '.tmp', '.card.tmp', '.bak.tmp']) {
          if (await fileIo.access(dataPath + suffix)) throw new Error('主文件缺失，请先恢复 data.json。');
        }
        this.loadedPath = dataPath;
        return freshData();
      }
      const text = await fileIo.readText(dataPath);
      const data = parseStoredData(text);
      this.adopt(text);
      this.loadedPath = dataPath;
      return data;
    } catch (error) {
      throw new Error('读取日程失败，原文件已保留。' + String(error));
    }
  }

  async readRaw(context: common.UIAbilityContext): Promise<string> {
    const dataPath = context.filesDir + '/data.json';
    try {
      return await fileIo.readText(dataPath);
    } catch (_) {
      throw new Error('读取日程文件失败。');
    }
  }

  async save(context: common.UIAbilityContext, data: AppData, confirmedRaw: string = '',
    allowMerge: boolean = true): Promise<AppData | undefined> {
    const dataPath = context.filesDir + '/data.json';
    if (this.loadedPath !== dataPath) throw new Error('日程尚未成功加载，禁止覆盖本地数据。');
    const serialized = JSON.stringify(data);
    return ScheduleFile.run(dataPath, async (): Promise<AppData | undefined> => {
      this.conflictRaw = '';
      const exists = await fileIo.access(dataPath);
      const raw = exists ? await fileIo.readText(dataPath) : '';
      if (!raw && (exists || this.baseRaw)) throw new Error('主文件为空或已移除，已停止写入。');
      let merged: AppData | undefined;
      if (raw !== this.baseRaw) {
        const external = parseStoredData(raw);
        if (confirmedRaw !== raw) {
          if (allowMerge && !confirmedRaw) merged = mergeToggles(this.baseRaw, external, serialized, raw);
          if (!merged) {
            this.conflictRaw = raw;
            throw new Error('磁盘数据已变化，请先处理保存冲突。');
          }
        }
      }
      await ScheduleFile.replace(dataPath, merged ? JSON.stringify(merged) : serialized, '.tmp');
      // 已排队的下一份输入仍来自旧页面，直到最新回调采纳合并结果前都要重放差异。
      this.adopt(serialized);
      return merged;
    });
  }
}
