import { ProgressState, copyProgress } from './CompletionProgress';

// 打卡条目与周期快照独立存储，编辑计划不回写已经生成的历史。
export type CheckInFrequency = 'daily' | 'weekly' | 'monthly';
export type CheckInStatus = 'pending' | 'ready' | 'completed' | 'skipped';
export type CheckInIncrementMode = 'segment' | 'shift';

// 数字模板只描述名称中唯一的一处整数或整数范围；前导零仅用于显示。
export class CheckInNamePattern {
  valid: boolean = false;
  error: string = '';
  mode: 'none' | 'single' | 'range' = 'none';
  prefix: string = '';
  suffix: string = '';
  separator: string = '-';
  start: number = 0;
  end: number = 0;
  startWidth: number = 0;
  endWidth: number = 0;
  step: number = 1;
}
export class CheckInPause {
  resumeNumberChecked: boolean = false;
  // 结束后恢复时仍需识别旧配额的结算边界。普通暂停不清欠账。
  endedOn: string = '';
  from: string = '';
  to: string = '';
  static copy(value: CheckInPause): CheckInPause {
    const result = new CheckInPause();
    result.resumeNumberChecked = value.resumeNumberChecked === true;
    result.endedOn = typeof value.endedOn === 'string' ? value.endedOn : '';
    result.from = value.from || ''; result.to = value.to || '';
    return result;
  }
}

export class CheckInSchedule {
  effectiveFrom: string = '';
  startDate: string = '';
  frequency: CheckInFrequency = 'daily';
  weekdays: number[] = [];
  monthDays: number[] = [];
  // 配额模式：0 = 固定星期 / 日期；>0 = 每周 / 每月完成次数。
  quota: number = 0;
  carryOver: boolean = false;
  static copy(value: CheckInSchedule): CheckInSchedule {
    const result = new CheckInSchedule();
    result.effectiveFrom = value.effectiveFrom || ''; result.startDate = value.startDate || '';
    result.frequency = value.frequency === 'weekly' || value.frequency === 'monthly' ? value.frequency : 'daily';
    result.weekdays = Array.isArray(value.weekdays) ? value.weekdays.filter((day: number): boolean => Number.isInteger(day) && day >= 0 && day <= 6) : [];
    result.monthDays = Array.isArray(value.monthDays) ? value.monthDays.filter((day: number): boolean => Number.isInteger(day) && day >= 1 && day <= 31) : [];
    result.quota = typeof value.quota === 'number' && Number.isFinite(value.quota) ? Math.max(0, Math.floor(value.quota)) : 0;
    result.carryOver = value.carryOver === true;
    return result;
  }
}

export class CheckInEntry {
  name: string = '';
  completedAt: string = '';
  backfilled: boolean = false;
  advanced: boolean = false;
  static copy(value: CheckInEntry): CheckInEntry {
    const entry = new CheckInEntry();
    entry.name = typeof value.name === 'string' ? value.name : '';
    entry.completedAt = typeof value.completedAt === 'string' ? value.completedAt : '';
    entry.backfilled = value.backfilled === true;
    entry.advanced = value.advanced === true;
    return entry;
  }
}

export class CheckInItem {
  id: string = '';
  name: string = '';
  group: string = '';
  nameVersion: number = 1;
  goal: string = '';
  startDate: string = '';
  frequency: CheckInFrequency = 'daily';
  weekdays: number[] = [];
  monthDays: number[] = [];
  // 配额模式：0 = 固定星期 / 日期；>0 = 每周 / 每月完成次数。
  quota: number = 0;
  carryOver: boolean = false;
  // 仅次数配额计划使用：在打卡页优先展示；旧数据缺省开启，显式取消后持久保留。
  quotaPinned: boolean = true;
  paused: boolean = false;
  deleted: boolean = false;
  autoIncrement: boolean = false;
  useRange: boolean = false;
  rangeStart: number = 1;
  rangeEnd: number = 10;
  incrementMode: CheckInIncrementMode = 'segment';
  step: number = 1;
  count: number = 10;
  // 保留旧字段读取兼容；开启自动递增即确认后续周期规则。
  confirmNext: boolean = false;
  notes: string = '';
  createdAt: string = '';
  deletedDate: string = '';
  // 结束打卡后收入历史打卡；空串表示仍在进行中。恢复时清空并闭合暂停区间。
  endedDate: string = '';
  rangeUpdatedFor: string = '';
  // 未生成首期或手动重设数字后，从此日期起的首个有效周期使用当前名称。
  nameAnchorDate: string = '';
  pauses: CheckInPause[] = [];
  schedules: CheckInSchedule[] = [];

  clone(): CheckInItem { return CheckInItem.copy(this); }
  static copy(value: CheckInItem): CheckInItem {
    const item = new CheckInItem();
    item.id = typeof value.id === 'string' ? value.id : '';
    item.name = typeof value.name === 'string' ? value.name : '';
    item.group = typeof value.group === 'string' ? value.group.trim() : '';
    item.nameVersion = typeof value.nameVersion === 'number' ? value.nameVersion : 0;
    item.goal = typeof value.goal === 'string' ? value.goal : '';
    item.startDate = typeof value.startDate === 'string' ? value.startDate : '';
    item.frequency = value.frequency === 'weekly' || value.frequency === 'monthly' ? value.frequency : 'daily';
    item.weekdays = Array.isArray(value.weekdays) ? value.weekdays.slice() : [];
    item.monthDays = Array.isArray(value.monthDays) ? value.monthDays.slice() : [];
    item.quota = typeof value.quota === 'number' && Number.isFinite(value.quota) ? Math.max(0, Math.floor(value.quota)) : 0;
    item.carryOver = value.carryOver === true;
    // 旧 showQuotaCard 控制首页展示，与打卡页置顶无关，不沿用其布尔值。
    item.quotaPinned = value.quotaPinned !== false;
    item.paused = value.paused === true; item.deleted = value.deleted === true;
    item.autoIncrement = value.autoIncrement === true; item.useRange = value.useRange === true;
    item.rangeStart = typeof value.rangeStart === 'number' ? value.rangeStart : 1;
    item.rangeEnd = typeof value.rangeEnd === 'number' ? value.rangeEnd : 10;
    item.incrementMode = value.incrementMode === 'shift' ? 'shift' : 'segment';
    item.step = typeof value.step === 'number' ? value.step : 1;
    item.count = typeof value.count === 'number' ? value.count : 10;
    item.confirmNext = false;
    item.notes = typeof value.notes === 'string' ? value.notes : '';
    item.createdAt = value.createdAt || ''; item.deletedDate = value.deletedDate || '';
    item.endedDate = value.endedDate || '';
    item.rangeUpdatedFor = value.rangeUpdatedFor || '';
    item.nameAnchorDate = value.nameAnchorDate || '';
    item.pauses = Array.isArray(value.pauses) ? value.pauses.filter((entry: CheckInPause): boolean => !!entry).map((entry: CheckInPause): CheckInPause => CheckInPause.copy(entry)) : [];
    item.schedules = Array.isArray(value.schedules) ? value.schedules.filter((entry: CheckInSchedule): boolean => !!entry).map((entry: CheckInSchedule): CheckInSchedule => CheckInSchedule.copy(entry)) : [];
    return item;
  }
}

export class CheckInRecord implements ProgressState {
  itemId: string = '';
  key: string = '';
  status: CheckInStatus = 'pending';
  // 进度属于单个周期，不作为后续周期的默认值。
  progress: number | null = null;
  progressBeforeCompletion?: number | null;
  name: string = '';
  group: string = '';
  nameVersion: number = 1;
  goal: string = '';
  useRange: boolean = false;
  rangeStart: number = 0;
  rangeEnd: number = 0;
  notes: string = '';
  completedAt: string = '';
  backfilled: boolean = false;
  advanced: boolean = false;
  // 配额模式允许同一天多次完成：count 为当天次数，entries 保存每次名称与时间。
  count: number = 0;
  entries: CheckInEntry[] = [];
  // 同日从固定日期切到配额后，原周期字段继续归固定快照，次数单独存放在 entries。
  fixedSnapshot: boolean = false;
  // 已完成的历史周期被用户主动撤销，区别于暂停时自动收回的待办。
  reopened: boolean = false;
  // 删除日程只解除显示，不再把周期标为跳过。
  taskDetached: boolean = false;
  taskId: string = '';
  generatedAt: string = '';
  clone(): CheckInRecord { return CheckInRecord.copy(this); }
  static copy(value: CheckInRecord): CheckInRecord {
    const record = new CheckInRecord();
    record.itemId = typeof value.itemId === 'string' ? value.itemId : '';
    record.key = typeof value.key === 'string' ? value.key : '';
    record.status = value.status === 'skipped' ? 'ready' : (['ready', 'completed'].includes(value.status) ? value.status : 'pending');
    copyProgress(value, record);
    record.name = typeof value.name === 'string' ? value.name : '';
    record.group = typeof value.group === 'string' ? value.group.trim() : '';
    record.nameVersion = typeof value.nameVersion === 'number' ? value.nameVersion : 0;
    record.goal = typeof value.goal === 'string' ? value.goal : '';
    record.useRange = value.useRange === true;
    record.rangeStart = Number.isFinite(value.rangeStart) ? value.rangeStart : 0;
    record.rangeEnd = Number.isFinite(value.rangeEnd) ? value.rangeEnd : 0;
    record.notes = typeof value.notes === 'string' ? value.notes : '';
    record.completedAt = value.status === 'skipped' ? '' : (value.completedAt || ''); record.backfilled = value.backfilled === true;
    record.advanced = value.advanced === true; record.taskDetached = value.taskDetached === true || value.status === 'skipped';
    record.taskId = value.taskId || ''; record.generatedAt = value.generatedAt || '';
    record.entries = Array.isArray(value.entries)
      ? value.entries.filter((entry: CheckInEntry): boolean => !!entry).map((entry: CheckInEntry): CheckInEntry => CheckInEntry.copy(entry)) : [];
    record.count = record.entries.length > 0 ? record.entries.length
      : (typeof value.count === 'number' && Number.isFinite(value.count) ? Math.max(0, Math.floor(value.count)) : 0);
    record.fixedSnapshot = value.fixedSnapshot === true;
    record.reopened = value.reopened === true;
    if (record.entries.length > 0 && !record.fixedSnapshot) {
      const last = record.entries[record.entries.length - 1];
      record.name = last.name; record.completedAt = last.completedAt;
      record.backfilled = last.backfilled; record.advanced = last.advanced;
    }
    return record;
  }
}

export class CheckInRange {
  start: number = 0;
  end: number = 0;
  constructor(start: number = 0, end: number = 0) { this.start = start; this.end = end; }
}

// 配额模式当前窗口的实时状态；主页卡片、打卡页和统计共用。
export class CheckInQuotaStatus {
  active: boolean = false;
  paused: boolean = false;
  windowStart: string = '';
  windowEnd: string = '';
  base: number = 0;
  debtIn: number = 0;
  target: number = 0;
  completed: number = 0;
  remaining: number = 0;
  met: boolean = false;
  carryOver: boolean = false;
}

export class CheckInQuotaWindow {
  start: string = '';
  end: string = '';
  base: number = 0;
  debtIn: number = 0;
  target: number = 0;
  completed: number = 0;
  remaining: number = 0;
  met: boolean = false;
  paused: boolean = false;
  entries: CheckInRecord[] = [];
}

// 首页按当前清单汇总。按次数计划没有每日应完成数，不进入固定日期的分母。
export class CheckInTodayStats {
  fixedDue: number = 0;
  fixedDone: number = 0;
  quotaPlans: number = 0;
  quotaEntries: number = 0;
}

export class CheckInStats {
  // 仅用于展示，不写入 AppData。混合规则拆分已完成次数，漏打日期按升序供月历跨月定位。
  fixedTotal: number = 0;
  quotaCompleted: number = 0;
  missedDates: string[] = [];
  completed: number = 0;
  total: number = 0;
  rate: number = 0;
  currentStreak: number = 0;
  longestStreak: number = 0;
}
