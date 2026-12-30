import { AppData, AppAction, HistoryEntry, Task } from './PlanerModel';
import { CheckInItem, CheckInPause, CheckInRecord } from './CheckInModel';
import { realDateOf, placeReceivedTask, reduce } from './PlanerEngine';
import { alignQuotaName, isCheckInDate, saveItem, taskFor, validateCheckIn } from './CheckInEngine';
import { dateOk } from './GestureTransfer';
import { copyProgress } from './CompletionProgress';

export const batchPrefix = 'planerharmony://schedule/receive?v=2&data=';

class Batch {
  format: string = 'planer-batch-1';
  progress: boolean = true;
  today: Task[] = [];
  future: Task[] = [];
  history: HistoryEntry[] = [];
  plans: CheckInItem[] = [];
  records: CheckInRecord[] = [];
}

export function batchSnapshot(data: AppData): string {
  const batch = new Batch();
  batch.today = data.todayTasks;
  batch.future = data.futureTasks;
  if (data.settings.sendScheduleHistory) batch.history = data.history.filter(group => group.tasks.length > 0);
  batch.plans = data.checkIns.filter(item => !item.deleted);
  batch.records = data.checkInRecords;
  if (!batch.today.length && !batch.future.length && !batch.history.length && !batch.plans.length && !batch.records.length) {
    throw new Error('本机暂无可传送的日程或打卡');
  }
  return JSON.stringify(batch);
}

export class BatchResult {
  data: AppData;
  tasks: number = 0;
  plans: number = 0;
  periods: number = 0;
  constructor(data: AppData) { this.data = data; }
  message(): string {
    return this.tasks || this.plans || this.periods ?
      '已接收 ' + this.tasks + ' 条日程、' + this.plans + ' 个计划、' + this.periods + ' 条打卡记录' : '本机已包含这些内容';
  }
}

export function mergeBatch(local: AppData, json: string): BatchResult {
  const batch = JSON.parse(json) as Batch;
  if (!batch || batch.format !== 'planer-batch-1' || typeof batch.progress !== 'boolean' ||
    !Array.isArray(batch.today) || !Array.isArray(batch.future) || !Array.isArray(batch.history) ||
    !Array.isArray(batch.plans) || !Array.isArray(batch.records)) throw new Error('批量格式无效');
  const withProgress = batch.progress && local.settings.shareCheckInProgress;
  const data = local.clone();
  const result = new BatchResult(local);
  const today = realDateOf(data);
  const plans = new Map<string, CheckInItem>();
  data.checkIns.forEach(item => plans.set(item.id, item));
  for (const raw of batch.plans) {
    const plan = CheckInItem.copy(raw);
    if (!plan.id || plan.deleted || validateCheckIn(plan) || (plan.endedDate && !dateOk(plan.endedDate)) ||
      plan.schedules.some(s => !dateOk(s.startDate) || !dateOk(s.effectiveFrom)) ||
      plan.pauses.some(p => !dateOk(p.from) || (!!p.to && !dateOk(p.to)))) throw new Error('计划无效');
    if (plans.has(plan.id)) continue;
    if (!withProgress && plan.endedDate) {
      const pause = new CheckInPause();
      pause.from = plan.endedDate;
      plan.pauses = [pause];
      plan.schedules = [];
      plan.rangeUpdatedFor = '';
      plan.nameAnchorDate = '';
      plan.createdAt = '';
    }
    if (!withProgress && !plan.endedDate) {
      plan.startDate = plan.startDate > today ? plan.startDate : today;
      plan.paused = false;
      saveItem(data, plan);
    } else {
      if (plan.endedDate) plan.paused = true;
      data.checkIns.push(plan);
    }
    if (plan.group && !data.groups.includes(plan.group)) data.groups.push(plan.group);
    plans.set(plan.id, plan);
    result.plans++;
  }
  const periodKey = (id: string, key: string): string => id + '/' + key;
  const existingPeriods = new Map<string, CheckInRecord>();
  data.checkInRecords.forEach(r => existingPeriods.set(periodKey(r.itemId, r.key), r));
  const receivedPeriods = new Set<string>();
  const localPlans = new Set<string>(local.checkIns.map(item => item.id));
  const alignIds = new Set<string>();
  const permitsPending = (id: string, key: string): boolean => {
    if (!localPlans.has(id)) return true;
    const plan = plans.get(id);
    return !!plan && !plan.endedDate && !plan.deleted && !plan.quota &&
      !(plan.paused && key >= today) && isCheckInDate(plan, key);
  };
  for (const raw of (withProgress ? batch.records : [])) {
    const r = CheckInRecord.copy(raw);
    if (!r.itemId || !dateOk(r.key)) throw new Error('打卡记录无效');
    const k = periodKey(r.itemId, r.key);
    if (existingPeriods.has(k) || receivedPeriods.has(k)) continue;
    // 对端可能仍在运行本机已暂停、结束或改期的计划。周期和日程两条导入路径都要过滤。
    if (r.status !== 'completed' && !r.count && !permitsPending(r.itemId, r.key)) continue;
    if (r.count || r.advanced) alignIds.add(r.itemId);
    receivedPeriods.add(k); data.checkInRecords.push(r); result.periods++;
  }
  alignIds.forEach(id => {
    const item = plans.get(id);
    if (item && localPlans.has(id)) alignQuotaName(data, item);
  });
  const ids = new Set<string>();
  const linked = new Set<string>();
  const remember = (t: Task): void => {
    ids.add(t.id);
    if (t.checkInId) linked.add(periodKey(t.checkInId, t.checkInKey));
  };
  data.todayTasks.forEach(remember); data.futureTasks.forEach(remember);
  data.history.forEach(group => group.tasks.forEach(remember));
  const days = new Map<string, HistoryEntry>();
  data.history.forEach(entry => days.set(entry.date, entry));
  const add = (raw: Task, section: string, day: string): void => {
    if (!withProgress && raw.checkInId) return;
    let task = Task.copy(raw);
    if (!task.id || !task.text.trim() || [task.scheduledDate, task.dueDate, task.startDate, task.completedDate]
      .some((key: string | null) => !!key && !dateOk(key))) throw new Error('日程无效');
    const k = periodKey(task.checkInId, task.checkInKey);
    if (task.checkInId && (!batch.progress || !dateOk(task.checkInKey))) throw new Error('周期日程无效');
    if (ids.has(task.id) || (task.checkInId && linked.has(k))) return;
    if (task.checkInId && !task.completed && !permitsPending(task.checkInId, task.checkInKey)) return;
    const localRecord = existingPeriods.get(k);
    if (localRecord && day) {
      // 周期完成记录与归档卡片分别去重；接收端撤销过的周期保持原状态。
      if (!task.completed || localRecord.status !== 'completed' || localRecord.taskDetached) return;
      copyProgress(localRecord, task);
      task.group = localRecord.group || null;
      task.completedAt = localRecord.completedAt || task.completedAt;
    } else if (localRecord) {
      // 周期快照与首页卡片分别去重。仅在发送端确有待办卡片时补齐，进度以接收端为准。
      const plan = plans.get(task.checkInId);
      if (section !== 'today' || task.completed || localRecord.status !== 'ready' || localRecord.taskDetached ||
        localRecord.key > today || !plan || plan.deleted || plan.endedDate || plan.quota > 0 ||
        !isCheckInDate(plan, localRecord.key) || (plan.paused && localRecord.key === today)) return;
      const localId = localRecord.taskId || 'checkin:' + localRecord.itemId + ':' + localRecord.key;
      if (ids.has(localId)) return;
      task = taskFor(data, localRecord);
    }
    remember(task);
    if (day) {
      let group = days.get(day);
      if (!group) { group = new HistoryEntry(); group.date = day; data.history.push(group); days.set(day, group); }
      group.tasks.push(task);
    } else { placeReceivedTask(data, task, section); }
    result.tasks++;
  };
  batch.history.forEach(group => {
    if (!dateOk(group.date) || !Array.isArray(group.tasks)) throw new Error('归档日期无效');
    group.tasks.forEach(task => add(task, 'history', group.date));
  });
  batch.today.forEach(task => add(task, 'today', ''));
  batch.future.forEach(task => add(task, 'future', ''));
  if (result.tasks || result.plans || result.periods) result.data = reduce(data, new AppAction('CHECKIN_SYNC'));
  return result;
}
