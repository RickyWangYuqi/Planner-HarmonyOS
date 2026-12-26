import { Task, AppData, AppAction } from './PlanerModel';
import { CheckInItem, CheckInRecord } from './CheckInModel';
import { realDateOf, reduce, placeReceivedTask } from './PlanerEngine';
import { taskFor, validateCheckIn } from './CheckInEngine';

export const transferPrefix = 'planerharmony://schedule/receive?v=1&data=';
const limit = 128 * 1024;

export class GestureTransfer {
  kind: string = '';
  section: string = '';
  task?: Task;
  plan?: CheckInItem;
  records?: CheckInRecord[];
  // 新版显式告知哪些周期仍有在列日程。旧链接缺省时沿用原推算。
  activeKeys?: string[];
}

function encode(value: GestureTransfer): string {
  const link = transferPrefix + encodeURIComponent(JSON.stringify(value));
  if (link.length > limit) throw new Error('内容太大，无法完整传送');
  return link;
}

export function shareSchedule(task: Task, section: string): string {
  const value = new GestureTransfer();
  value.kind = 'task'; value.section = section; value.task = Task.copy(task);
  return encode(value);
}

export function sharePlan(data: AppData, id: string): string {
  const item = data.checkIns.find((plan: CheckInItem) => plan.id === id);
  if (!item || item.deleted || item.endedDate) throw new Error('计划已结束或移除');
  const value = new GestureTransfer();
  value.kind = 'continue';
  value.plan = CheckInItem.copy(item);
  value.records = data.checkInRecords.filter((record: CheckInRecord) => record.itemId === id);
  value.activeKeys = data.todayTasks.filter(t => t.checkInId === id).map(t => t.checkInKey);
  return encode(value);
}

function validKey(key: string): boolean {
  return typeof key === 'string' && key.length > 0 && key.length <= 200 && /^[a-zA-Z0-9_-]+$/.test(key);
}

export function dateOk(key: string): boolean {
  if (typeof key !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(key)) return false;
  const date = new Date(key + 'T12:00:00Z');
  return Number.isFinite(date.getTime()) && date.toISOString().slice(0, 10) === key;
}

export function decodeTransfer(uri: string): GestureTransfer {
  if (!uri.startsWith(transferPrefix) || uri.length > limit) throw new Error('链接无效');
  const input = JSON.parse(decodeURIComponent(uri.slice(transferPrefix.length))) as GestureTransfer;
  const result = new GestureTransfer();
  result.kind = input.kind;
  if (input.kind === 'task' && input.task && !input.task.checkInId && validKey(input.task.id) &&
    (input.section === 'today' || input.section === 'future')) {
    const task = Task.copy(input.task);
    if (!task.text.trim() || [task.startDate, task.dueDate, task.scheduledDate, task.completedDate]
      .some((date: string | null) => !!date && !dateOk(date))) throw new Error('日程无效');
    result.task = task; result.section = input.section;
  } else if ((input.kind === 'continue' || input.kind === 'template') && input.plan && validKey(input.plan.id)) {
    const plan = CheckInItem.copy(input.plan);
    if (plan.deleted || plan.endedDate || validateCheckIn(plan) ||
      plan.pauses.some(p => !dateOk(p.from) || (!!p.to && !dateOk(p.to))) ||
      plan.schedules.some(s => !dateOk(s.startDate) || !dateOk(s.effectiveFrom)) ||
      [plan.rangeUpdatedFor, plan.nameAnchorDate].some((d: string) => !!d && !dateOk(d))) throw new Error('计划无效');
    result.plan = plan;
    if (input.kind === 'continue') {
      if (!Array.isArray(input.records)) throw new Error('缺少打卡记录');
      const keys = new Set<string>();
      if (input.activeKeys !== undefined) {
        if (!Array.isArray(input.activeKeys) || input.activeKeys.some(key => !dateOk(key))) throw new Error('在列周期无效');
        result.activeKeys = input.activeKeys.slice();
      }
      result.records = input.records.map((value: CheckInRecord) => {
        if (!value || value.itemId !== plan.id || !dateOk(value.key) || keys.has(value.key)) throw new Error('周期记录无效');
        keys.add(value.key);
        const record = CheckInRecord.copy(value);
        // 关联日程 ID 在本机按计划和周期生成。
        record.taskId = '';
        return record;
      });
    }
  } else { throw new Error('内容无效'); }
  return result;
}

// 同 ID 的本地条目优先，重复投送不会覆盖已经编辑或完成的条目。
export function importTransfer(data: AppData, transfer: GestureTransfer): AppData {
  const today = realDateOf(data);
  if (transfer.task) {
    const task = transfer.task;
    if (data.todayTasks.concat(data.futureTasks).some(t => t.id === task.id) ||
      data.history.some(entry => entry.tasks.some(t => t.id === task.id))) return data;
    const action = new AppAction('IMPORT_TASK');
    action.importedTask = task; action.section = transfer.section;
    return reduce(data, action);
  }
  const plan = transfer.plan;
  if (!plan || data.checkIns.some(item => item.id === plan.id)) return data;
  if (transfer.kind === 'template' || !data.settings.shareCheckInProgress) {
    const fresh = CheckInItem.copy(plan);
    fresh.startDate = fresh.startDate > today ? fresh.startDate : today;
    fresh.paused = false;
    const action = new AppAction('CHECKIN_SAVE'); action.checkIn = fresh;
    return reduce(data, action);
  }
  const next = data.clone();
  next.checkIns.push(plan);
  if (plan.group && !next.groups.includes(plan.group)) next.groups.push(plan.group);
  const active = transfer.activeKeys ? new Set<string>(transfer.activeKeys) : undefined;
  (transfer.records || []).forEach((source: CheckInRecord) => {
    const record = CheckInRecord.copy(source);
    next.checkInRecords.push(record);
    if (active && record.key <= today) {
      if (active.has(record.key) && !record.taskDetached && record.status !== 'pending' &&
        (!record.count || record.fixedSnapshot)) {
        const task = taskFor(next, record);
        // 当期已在发送端今日列表，不能因完成时间换算到另一时区而提前归档。
        if (record.key === today) next.todayTasks.push(task);
        else placeReceivedTask(next, task, 'today');
      } else if (record.key < today && record.status === 'ready') {
        // 计划曾结束时清走的旧待办不能仅因接收快照重新出现在首页。
        record.taskDetached = true;
      }
    } else if (!active && !plan.quota && !record.taskDetached && record.status === 'completed' && record.key === today) {
      next.todayTasks.push(taskFor(next, record));
    }
  });
  return reduce(next, new AppAction('CHECKIN_SYNC'));
}
