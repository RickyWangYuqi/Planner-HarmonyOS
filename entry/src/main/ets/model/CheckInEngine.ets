// 打卡业务只使用传入的真实业务日期；浏览未来日期不产生任何新周期。
import { AppAction, AppData, HistoryEntry, Task } from './PlanerModel';
import { CheckInItem, CheckInRecord, CheckInRange, CheckInStats, CheckInSchedule, CheckInPause, CheckInNamePattern, CheckInEntry, CheckInQuotaStatus, CheckInQuotaWindow } from './CheckInModel';

function actualDate(data: AppData): string { return data.lastRolloverDate || data.currentDate; }
function validDate(key: string): boolean {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(key)) return false;
  const parts = key.split('-').map((part: string): number => Number(part));
  const date = new Date(parts[0], parts[1] - 1, parts[2], 12);
  return date.getFullYear() === parts[0] && date.getMonth() === parts[1] - 1 && date.getDate() === parts[2];
}
function dateValue(key: string): Date {
  const parts = key.split('-');
  return new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2]), 12);
}
function nextDay(key: string): string {
  const date = dateValue(key); date.setDate(date.getDate() + 1);
  return `${String(date.getFullYear()).padStart(4, '0')}-${String(date.getMonth() + 1).padStart(2, '0')}-${String(date.getDate()).padStart(2, '0')}`;
}
function recordFor(data: AppData, id: string, key: string): CheckInRecord | undefined {
  return data.checkInRecords.find((record: CheckInRecord): boolean => record.itemId === id && record.key === key);
}
function scheduleOf(item: CheckInItem, key: string): CheckInSchedule {
  let schedule: CheckInSchedule;
  if (item.schedules.length > 0) {
    schedule = item.schedules[0];
    item.schedules.forEach((value: CheckInSchedule): void => { if (value.effectiveFrom < schedule.effectiveFrom) schedule = value; });
  } else {
    schedule = new CheckInSchedule(); schedule.startDate = item.startDate; schedule.frequency = item.frequency;
    schedule.weekdays = item.weekdays; schedule.monthDays = item.monthDays;
  }
  item.schedules.forEach((value: CheckInSchedule): void => {
    if (value.effectiveFrom <= key && (!schedule.effectiveFrom || value.effectiveFrom >= schedule.effectiveFrom)) schedule = value;
  });
  return schedule;
}

// 只识别唯一的整数或范围，多个分散数字、日期、小数和负数均不猜测。
export function parseCheckInName(name: string): CheckInNamePattern {
  const result = new CheckInNamePattern();
  const text = name.trim(); const numbers = text.match(/\d+/g) || [];
  if (numbers.length === 0) { result.error = '名称中没有可递增的数字'; return result; }
  if (numbers.length > 2) { result.error = '名称中有多组数字，若要开启自动递增/接续功能，请只保留一处数字或范围'; return result; }
  const firstNumber: string = numbers[0] || '';
  const first = text.indexOf(firstNumber); const firstEnd = first + firstNumber.length;
  result.prefix = text.substring(0, first);
  if (/[.．+＋\-−－﹣]\s*$/.test(result.prefix)) { result.error = '自动递增仅支持非负整数'; return result; }
  result.start = Number(firstNumber); result.end = result.start;
  result.startWidth = firstNumber.length > 1 && firstNumber.startsWith('0') ? firstNumber.length : 0;
  result.endWidth = result.startWidth;
  result.suffix = text.substring(firstEnd);
  if (numbers.length === 2) {
    const secondNumber: string = numbers[1] || '';
    const second = text.indexOf(secondNumber, firstEnd);
    result.separator = text.substring(firstEnd, second);
    if (!/^\s*[-–—~～至到]\s*$/.test(result.separator)) { result.error = '名称中有多组数字，若要开启自动递增/接续功能，请只保留一处数字或范围'; return result; }
    result.end = Number(secondNumber); result.suffix = text.substring(second + secondNumber.length);
    result.endWidth = secondNumber.length > 1 && secondNumber.startsWith('0') ? secondNumber.length : 0;
    result.mode = 'range';
  } else result.mode = 'single';
  if (!Number.isSafeInteger(result.start) || !Number.isSafeInteger(result.end)) { result.error = '名称中的数字超出安全整数范围'; return result; }
  if (result.start > result.end) { result.error = '名称中的范围起点不能大于终点'; return result; }
  result.step = result.mode === 'range' ? result.end - result.start + 1 : 1;
  if (!Number.isSafeInteger(result.step)) { result.error = '范围数量超出安全整数范围'; return result; }
  result.valid = true; return result;
}

export function validateCheckInName(name: string): string {
  if (!name.trim()) return '请输入打卡名称';
  return parseCheckInName(name).error;
}

export function formatCheckInName(pattern: CheckInNamePattern, start: number, end: number = start): string {
  if (!pattern.valid || !Number.isSafeInteger(start) || !Number.isSafeInteger(end) || start < 0 || end < start) return '';
  const first = start.toString().padStart(pattern.startWidth, '0');
  const last = end.toString().padStart(pattern.endWidth, '0');
  return pattern.prefix + first + (pattern.mode === 'range' ? pattern.separator + last : '') + pattern.suffix;
}

function nextNameRange(pattern: CheckInNamePattern, step: number): CheckInRange {
  return pattern.mode === 'range' ? new CheckInRange(pattern.end + 1, pattern.end + step) : new CheckInRange(pattern.start + step, pattern.start + step);
}

// 编辑器的预览始终是下一期，首期是否生成由真实周期状态单独决定。
export function nextCheckInName(item: CheckInItem): string {
  const pattern = parseCheckInName(item.name);
  if (!pattern.valid || !Number.isSafeInteger(item.step) || item.step < 1) return '';
  const next = nextNameRange(pattern, item.step);
  return formatCheckInName(pattern, next.start, next.end);
}

export function validateCheckInRange(start: number, end: number): string {
  if (!Number.isFinite(start) || !Number.isFinite(end) || start < 0 || end < 0 || start > Number.MAX_SAFE_INTEGER || end > Number.MAX_SAFE_INTEGER) return '范围必须是有效的非负数';
  return start > end ? '范围起点不能大于终点' : '';
}

export function validateCheckIn(item: CheckInItem): string {
  if (!item || !item.name.trim()) return '请输入打卡名称';
  if (!validDate(item.startDate)) return '请选择有效的开始日期';
  if (!['daily', 'weekly', 'monthly'].includes(item.frequency)) return '请选择有效的重复频率';
  if (item.quota > 0) {
    if (item.frequency !== 'weekly' && item.frequency !== 'monthly') return '配额模式仅支持每周或每月';
    if (!Number.isSafeInteger(item.quota)) return '完成次数必须是整数';
    if (item.frequency === 'weekly' && (item.quota < 1 || item.quota > 6)) return '每周完成次数必须在 1 到 6 之间';
    if (item.frequency === 'monthly' && (item.quota < 1 || item.quota > 28)) return '每月完成次数必须在 1 到 28 之间';
  } else {
    if (item.frequency === 'weekly' && (!Array.isArray(item.weekdays) || item.weekdays.length === 0 || item.weekdays.some((day: number): boolean => !Number.isInteger(day) || day < 0 || day > 6))) return '请至少选择一个有效星期';
    if (item.frequency === 'monthly' && (!Array.isArray(item.monthDays) || item.monthDays.length === 0 || item.monthDays.some((day: number): boolean => !Number.isInteger(day) || day < 1 || day > 31))) return '请选择有效的每月日期';
  }
  if (item.autoIncrement) {
    const error = validateCheckInName(item.name); if (error) return error;
    if (!Number.isSafeInteger(item.step) || item.step < 1) return '递增步长或每期数量必须为正整数';
  }
  return '';
}

// 历史日期使用当时的节律与暂停区间；不存在的月日自然跳过，不挪到月底。
export function isCheckInDate(item: CheckInItem, key: string): boolean {
  if (!validDate(key) || (item.deletedDate && key >= item.deletedDate)) return false;
  const schedule = scheduleOf(item, key);
  if (!validDate(schedule.startDate) || key < schedule.startDate) return false;
  if (pausedOn(item, key)) return false;
  const date = dateValue(key);
  if (schedule.frequency === 'weekly') return schedule.weekdays.includes(date.getDay());
  if (schedule.frequency === 'monthly') return schedule.monthDays.includes(date.getDate());
  return true;
}

function previousDay(key: string): string {
  const date = dateValue(key); date.setDate(date.getDate() - 1);
  return String(date.getFullYear()).padStart(4, '0') + '-' + String(date.getMonth() + 1).padStart(2, '0') + '-' + String(date.getDate()).padStart(2, '0');
}
function calendarDayCount(from: string, to: string): number {
  const a = dateValue(from); const b = dateValue(to);
  return Math.floor((Date.UTC(b.getFullYear(), b.getMonth(), b.getDate()) - Date.UTC(a.getFullYear(), a.getMonth(), a.getDate())) / 86400000) + 1;
}
function countSchedule(schedule: CheckInSchedule, from: string, to: string): number {
  if (!validDate(schedule.startDate)) return 0;
  const start = from < schedule.startDate ? schedule.startDate : from;
  if (start > to) return 0;
  const days = calendarDayCount(start, to);
  if (schedule.frequency === 'daily') return days;
  const first = dateValue(start); const last = dateValue(to);
  if (schedule.frequency === 'weekly') {
    let count = 0; const seen: number[] = [];
    schedule.weekdays.forEach((weekday: number): void => {
      if (seen.includes(weekday) || weekday < 0 || weekday > 6) return;
      seen.push(weekday); const offset = (weekday - first.getDay() + 7) % 7;
      if (offset < days) count += Math.floor((days - 1 - offset) / 7) + 1;
    });
    return count;
  }
  const selected = schedule.monthDays.filter((day: number, index: number): boolean => day >= 1 && day <= 31 && schedule.monthDays.indexOf(day) === index);
  let count = 0;
  for (let month = first.getFullYear() * 12 + first.getMonth(); month <= last.getFullYear() * 12 + last.getMonth(); month++) {
    const year = Math.floor(month / 12); const monthIndex = month % 12;
    const end = new Date(year, monthIndex + 1, 0, 12).getDate();
    const lower = year === first.getFullYear() && monthIndex === first.getMonth() ? first.getDate() : 1;
    const upper = year === last.getFullYear() && monthIndex === last.getMonth() ? last.getDate() : end;
    selected.forEach((day: number): void => { if (day >= lower && day <= upper && day <= end) count++; });
  }
  return count;
}
// 按节律版本和暂停边界分段，避免多年日期投影逐日扫描。
function countPeriods(item: CheckInItem, from: string, to: string): number {
  if (!validDate(from) || !validDate(to) || from > to) return 0;
  const boundaries: string[] = [from];
  const add = (date: string): void => { if (validDate(date) && date > from && date <= to && !boundaries.includes(date)) boundaries.push(date); };
  item.schedules.forEach((schedule: CheckInSchedule): void => add(schedule.effectiveFrom));
  item.pauses.forEach((pause: CheckInPause): void => { add(pause.from); add(pause.to); }); add(item.deletedDate);
  boundaries.sort(); let count = 0;
  boundaries.forEach((start: string, index: number): void => {
    if (item.deletedDate && start >= item.deletedDate) return;
    if (item.pauses.some((pause: CheckInPause): boolean => pause.from <= start && (!pause.to || start < pause.to))) return;
    const end = index + 1 < boundaries.length ? previousDay(boundaries[index + 1]) : to;
    count += countSchedule(scheduleOf(item, start), start, end);
  });
  return count;
}

// 配额模式：按周 / 月窗口累计次数，不生成固定日期。编号只在真正完成时前进。
export function isQuotaItem(item: CheckInItem): boolean { return !!item && item.quota > 0; }

function keyOfDate(date: Date): string {
  return String(date.getFullYear()).padStart(4, '0') + '-' + String(date.getMonth() + 1).padStart(2, '0') + '-' + String(date.getDate()).padStart(2, '0');
}
export function quotaWindowStart(item: CheckInItem, key: string): string {
  if (item.frequency === 'monthly') return key.substring(0, 7) + '-01';
  const date = dateValue(key); const offset = (date.getDay() + 6) % 7;
  date.setDate(date.getDate() - offset); return keyOfDate(date);
}
export function quotaWindowEnd(item: CheckInItem, key: string): string {
  const start = dateValue(quotaWindowStart(item, key));
  if (item.frequency === 'monthly') return keyOfDate(new Date(start.getFullYear(), start.getMonth() + 1, 0, 12));
  start.setDate(start.getDate() + 6); return keyOfDate(start);
}
function pausedOn(item: CheckInItem, key: string): boolean {
  return item.pauses.some((pause: CheckInPause): boolean => pause.from <= key && (!pause.to || key < pause.to));
}
// 窗口内至少有一个未暂停日才算活跃；整窗暂停不产生新目标，已有欠账原样带到下一活跃窗口。
function quotaWindowActive(item: CheckInItem, start: string, end: string): boolean {
  if (item.deleted || !validDate(item.startDate) || item.startDate > end) return false;
  const from = start < item.startDate ? item.startDate : start;
  const to = item.endedDate && item.endedDate <= end ? item.endedDate : end;
  if (from > to) return false;
  for (let key = from; key <= to; key = nextDay(key)) { if (!pausedOn(item, key)) return true; }
  return false;
}
function quotaBaseAt(item: CheckInItem, key: string): number { return scheduleOf(item, key).quota; }
function quotaSeriesStart(item: CheckInItem, today: string): string {
  // 只从最近一段连续的配额版本算起；切回固定模式或改频率后重新开始，不跨规则累计欠账。
  const schedules = item.schedules.filter((schedule: CheckInSchedule): boolean => schedule.effectiveFrom <= today)
    .sort((a: CheckInSchedule, b: CheckInSchedule): number => a.effectiveFrom < b.effectiveFrom ? -1 : (a.effectiveFrom > b.effectiveFrom ? 1 : 0));
  let start = '';
  schedules.forEach((schedule: CheckInSchedule): void => {
    if (schedule.quota > 0 && schedule.frequency === item.frequency) {
      if (!start) start = schedule.effectiveFrom;
    } else {
      start = '';
    }
  });
  if (start) return start;
  if (item.quota > 0 && item.frequency !== 'daily') return item.startDate;
  return '';
}
function quotaWindowCount(data: AppData, item: CheckInItem, start: string, end: string, seriesStart: string): number {
  const from = start < seriesStart ? seriesStart : start;
  if (from > end) return 0;
  return data.checkInRecords.filter((record: CheckInRecord): boolean =>
    record.itemId === item.id && record.key >= from && record.key <= end)
    .reduce((sum: number, record: CheckInRecord): number => sum + Math.max(0, record.count), 0);
}
export function quotaStatus(data: AppData, item: CheckInItem, at: string = ''): CheckInQuotaStatus {
  const status = new CheckInQuotaStatus();
  const today = actualDate(data); const key = validDate(at) ? at : today;
  if (!isQuotaItem(item) || item.frequency === 'daily' || !validDate(key)) return status;
  const schedule = scheduleOf(item, key);
  if (schedule.quota <= 0) return status;
  const seriesStart = quotaSeriesStart(item, today);
  if (!validDate(seriesStart) || key < seriesStart) return status;
  status.windowStart = quotaWindowStart(item, key); status.windowEnd = quotaWindowEnd(item, key);
  status.base = schedule.quota; status.carryOver = schedule.carryOver;
  if (item.endedDate) return status;
  let cursor = quotaWindowStart(item, seriesStart); let debt = 0;
  while (cursor <= status.windowStart) {
    const end = quotaWindowEnd(item, cursor); const current = cursor === status.windowStart;
    if (quotaWindowActive(item, cursor, end)) {
      const windowSchedule = scheduleOf(item, current ? key : cursor);
      const base = current ? schedule.quota : windowSchedule.quota;
      const target = base + debt;
      const completed = quotaWindowCount(data, item, cursor, end, seriesStart);
      const carry = current ? schedule.carryOver : windowSchedule.carryOver;
      if (current) {
        status.active = true; status.base = base; status.debtIn = debt; status.target = target;
        status.completed = completed; status.remaining = Math.max(0, target - completed);
        status.met = completed >= target; status.paused = !!item.paused || pausedOn(item, key);
        return status;
      }
      debt = carry ? Math.max(0, target - completed) : 0;
    }
    cursor = nextDay(end);
  }
  return status;
}
export function quotaTodayCount(data: AppData, item: CheckInItem, key: string = actualDate(data)): number {
  const record = recordFor(data, item.id, key); return record ? Math.max(0, record.count) : 0;
}
export function quotaWindowEntries(data: AppData, item: CheckInItem, start: string, end: string): CheckInRecord[] {
  return data.checkInRecords.filter((record: CheckInRecord): boolean =>
    record.itemId === item.id && record.key >= start && record.key <= end && record.count > 0)
    .sort((a: CheckInRecord, b: CheckInRecord): number => a.key < b.key ? -1 : (a.key > b.key ? 1 : 0));
}
export function checkInQuotaTimeline(data: AppData, itemId: string, limit: number = 60): CheckInQuotaWindow[] {
  const item = data.checkIns.find((value: CheckInItem): boolean => value.id === itemId);
  if (!item || !isQuotaItem(item)) return [];
  const today = actualDate(data); const seriesStart = quotaSeriesStart(item, today);
  if (!validDate(seriesStart)) return [];
  const currentStart = quotaWindowStart(item, today);
  const result: CheckInQuotaWindow[] = []; let cursor = quotaWindowStart(item, seriesStart); let debt = 0;
  while (cursor <= currentStart) {
    const end = quotaWindowEnd(item, cursor); const current = cursor === currentStart;
    const active = quotaWindowActive(item, cursor, end);
    const windowSchedule = scheduleOf(item, current ? today : cursor);
    const window = new CheckInQuotaWindow(); window.start = cursor; window.end = end;
    window.base = windowSchedule.quota; window.debtIn = debt; window.target = window.base + debt;
    window.completed = quotaWindowCount(data, item, cursor, end, seriesStart);
    window.remaining = Math.max(0, window.target - window.completed);
    window.met = window.completed >= window.target;
    window.paused = !active;
    window.entries = quotaWindowEntries(data, item, cursor, end);
    if (active || window.completed > 0) result.push(window);
    // 整窗暂停但已有完成时仍要结算目标与欠账；完全没有完成的暂停窗口不产生新目标。
    if (active || window.completed > 0) debt = windowSchedule.carryOver ? Math.max(0, window.target - window.completed) : 0;
    cursor = nextDay(end);
  }
  return result.slice(Math.max(0, result.length - Math.max(1, limit))).reverse();
}
export function checkInQuotaStats(data: AppData, itemId: string, through: string = actualDate(data)): CheckInStats {
  const stats = new CheckInStats();
  const item = data.checkIns.find((value: CheckInItem): boolean => value.id === itemId);
  if (!item || !isQuotaItem(item)) return stats;
  const today = actualDate(data); const end = validDate(through) && through < today ? through : today;
  const windows = checkInQuotaTimeline(data, itemId, 520).filter((window: CheckInQuotaWindow): boolean => window.start <= end).reverse();
  let streak = 0; let last = 0;
  windows.forEach((window: CheckInQuotaWindow): void => {
    // 暂停窗口若有完成（例如结束当天已完成），仍按当期目标计入统计。
    if (window.paused && window.completed === 0) return;
    stats.total += window.base; stats.completed += window.completed;
    if (window.completed >= window.base) {
      streak++; last = streak; stats.longestStreak = Math.max(stats.longestStreak, streak);
    } else if (window.end < today) { streak = 0; last = 0; }
  });
  stats.currentStreak = last;
  stats.rate = stats.total > 0 ? Math.min(100, Math.round(stats.completed * 1000 / stats.total) / 10) : 0;
  return stats;
}

// 配额模式的名称表示「下一次完成」；每次完成前进一个步长，不按日历槽位跳号。
export function quotaNextName(item: CheckInItem): string { return item.name; }
function advanceQuotaName(item: CheckInItem): void {
  if (!item.autoIncrement) return;
  const next = nextCheckInName(item);
  if (!next) return;
  item.name = next;
  const pattern = parseCheckInName(next);
  item.useRange = pattern.valid && pattern.mode === 'range';
  if (pattern.valid) { item.rangeStart = pattern.start; item.rangeEnd = pattern.end; }
}
function quotaEntryNextName(item: CheckInItem, entry: CheckInEntry): string {
  const temp = item.clone(); temp.name = entry.name; temp.autoIncrement = true;
  return nextCheckInName(temp);
}
function quotaUndoError(item: CheckInItem, record: CheckInRecord | undefined): string {
  if (!record || record.count <= 0 || record.entries.length === 0) return '今天还没有完成，无法撤销';
  const last = record.entries[record.entries.length - 1];
  if (item.autoIncrement) {
    const expected = quotaEntryNextName(item, last);
    if (expected && item.name !== expected) return '计划名称已修改，无法撤销这次完成';
  }
  return '';
}
function addQuotaCompletion(data: AppData, item: CheckInItem, key: string): string {
  const status = quotaStatus(data, item, key);
  if (!status.active) return '当前周期不可打卡';
  if (status.paused) return '该打卡已暂停';
  if (status.remaining <= 0) return '本期目标已达成';
  if (key !== actualDate(data)) return '只能记录今天的完成';
  let record = recordFor(data, item.id, key);
  if (!record) {
    record = new CheckInRecord(); record.itemId = item.id; record.key = key; record.group = item.group;
    record.status = 'completed'; record.progress = null; record.generatedAt = new Date().toISOString();
    data.checkInRecords.push(record);
  }
  const entry = new CheckInEntry(); entry.name = item.name; entry.completedAt = new Date().toISOString();
  record.entries.push(entry); record.count = record.entries.length;
  record.status = 'completed'; record.name = entry.name; record.completedAt = entry.completedAt;
  record.backfilled = false; record.advanced = false; record.progress = null; record.taskId = '';
  const pattern = parseCheckInName(entry.name);
  record.useRange = pattern.valid; record.rangeStart = pattern.valid ? pattern.start : 0; record.rangeEnd = pattern.valid ? pattern.end : 0;
  advanceQuotaName(item);
  return '';
}
function removeQuotaCompletion(data: AppData, item: CheckInItem, key: string): string {
  const record = recordFor(data, item.id, key);
  const error = quotaUndoError(item, record);
  if (error) return error;
  const target = record as CheckInRecord; const last = target.entries[target.entries.length - 1];
  target.entries.pop(); target.count = target.entries.length;
  if (target.entries.length === 0) {
    data.checkInRecords = data.checkInRecords.filter((value: CheckInRecord): boolean => value !== target);
  } else {
    const tail = target.entries[target.entries.length - 1];
    target.name = tail.name; target.completedAt = tail.completedAt; target.backfilled = tail.backfilled; target.advanced = tail.advanced;
  }
  item.name = last.name;
  const pattern = parseCheckInName(last.name);
  item.useRange = pattern.valid && pattern.mode === 'range';
  if (pattern.valid) { item.rangeStart = pattern.start; item.rangeEnd = pattern.end; }
  return '';
}

// 名称与真实日期绑定。漏开应用的有效周期仍占用编号，休息和暂停日不占用。
function projectedPeriods(item: CheckInItem, key: string): number {
  const generated = validDate(item.rangeUpdatedFor);
  const anchor = generated ? item.rangeUpdatedFor : (validDate(item.nameAnchorDate) ? item.nameAnchorDate : item.startDate);
  if (!validDate(anchor) || key < anchor) return 0;
  const count = countPeriods(item, generated ? nextDay(anchor) : anchor, key);
  return generated ? count : Math.max(0, count - 1);
}
function rangeAfterPeriods(item: CheckInItem, count: number): CheckInRange {
  const pattern = parseCheckInName(item.name);
  if (!pattern.valid) return new CheckInRange();
  if (!item.autoIncrement || count === 0) return new CheckInRange(pattern.start, pattern.end);
  if (pattern.mode === 'range') return new CheckInRange(pattern.end + 1 + (count - 1) * item.step, pattern.end + count * item.step);
  return new CheckInRange(pattern.start + count * item.step, pattern.start + count * item.step);
}
export function recommendedRange(item: CheckInItem, records: CheckInRecord[] = [], key: string = ''): CheckInRange {
  return rangeAfterPeriods(item, key ? projectedPeriods(item, key) : (item.rangeUpdatedFor ? 1 : 0));
}

export function checkInTaskText(record: CheckInRecord): string { return record.name; }

function candidateName(item: CheckInItem, record: CheckInRecord | undefined, records: CheckInRecord[], key: string, action: AppAction): string {
  return action.text.length > 0 ? action.text.trim() : (record ? record.name : (action.type === 'CHECKIN_BACKFILL' ? '' : createRecord(item, key, records).name));
}

export function validateCheckInAction(data: AppData, action: AppAction): string {
  if (action.type === 'CHECKIN_SYNC') return '';
  if (action.type === 'CHECKIN_CLEAR_ARCHIVE') return '';
  if (action.type === 'CHECKIN_SKIP') return '不再支持跳过，可保留未完成或暂停整个计划';
  if (action.type === 'CHECKIN_SAVE') {
    if (!action.checkIn) return '缺少打卡内容';
    if (action.progress !== undefined && action.progress !== null && (!Number.isFinite(action.progress) || action.progress < 0 || action.progress > 100)) return '进度必须是 0 到 100 之间的有效数字';
    return validateCheckIn(action.checkIn);
  }
  const item = data.checkIns.find((value: CheckInItem): boolean => value.id === action.id);
  if (!item) return '找不到此打卡';
  if (action.type === 'CHECKIN_QUOTA_PIN') {
    if (item.quota <= 0) return '该打卡不是配额模式';
    if (item.endedDate) return '该打卡已结束';
    if (typeof action.quotaPinned !== 'boolean') return '置顶状态无效';
    return '';
  }
  if (action.type === 'CHECKIN_END') return item.endedDate ? '该打卡已结束' : '';
  if (action.type === 'CHECKIN_RESTORE') return item.endedDate ? '' : '该打卡尚未结束';
  if (action.type === 'CHECKIN_PAUSE') return item.paused ? '该打卡已暂停' : '';
  if (action.type === 'CHECKIN_RESUME') return !item.paused ? '该打卡已在进行中' : '';
  if (action.type === 'CHECKIN_DELETE') return '';
  if (item.quota > 0) {
    const quotaKey = action.key || actualDate(data); const quotaToday = actualDate(data);
    if (action.type === 'CHECKIN_QUOTA_ADD') {
      if (quotaKey !== quotaToday) return '只能记录今天的完成';
      const status = quotaStatus(data, item, quotaKey);
      if (!status.active) return '当前周期不可打卡';
      if (status.paused) return '该打卡已暂停';
      if (status.remaining <= 0) return '本期目标已达成';
      return '';
    }
    if (action.type === 'CHECKIN_QUOTA_REMOVE') {
      if (quotaKey !== quotaToday) return '只能撤销今天的完成';
      return quotaUndoError(item, recordFor(data, item.id, quotaKey));
    }
    if (action.type === 'CHECKIN_COMPLETE' || action.type === 'CHECKIN_UNDO' || action.type === 'CHECKIN_BACKFILL' ||
      action.type === 'CHECKIN_ADVANCE' || action.type === 'CHECKIN_GENERATE') return '配额打卡请使用 +1 打卡';
    return '';
  }
  if (action.type === 'CHECKIN_QUOTA_ADD' || action.type === 'CHECKIN_QUOTA_REMOVE') return '该打卡不是配额模式';
  const key = action.key || actualDate(data); const today = actualDate(data);
  if (action.type === 'CHECKIN_ADVANCE') {
    if (!validDate(key) || key <= today) return '提前打卡只能选择未来的有效日期';
    const existing = recordFor(data, item.id, key);
    if (existing?.status === 'completed') return '该周期已完成，无需重复提前打卡';
    if (item.paused || !isCheckInDate(item, key)) return '这一天不是该打卡的有效周期';
    const preview = previewCheckInRecord(data, item.id, key);
    if (!preview?.name || preview.status === 'pending') return '未来内容无法生成，请先调整计划名称或递增规则';
    if (action.text.length > 0 || action.rangeStart !== undefined || action.rangeEnd !== undefined) return '提前打卡使用该日期的计划内容，请先编辑计划再确认';
    return '';
  }
  if (action.type === 'CHECKIN_UNDO' && validDate(key) && key > today) {
    const existing = recordFor(data, item.id, key);
    if (!existing || existing.status !== 'completed' || !existing.advanced) return '该未来周期尚未提前完成';
    if (action.text.length > 0 || action.rangeStart !== undefined || action.rangeEnd !== undefined) return '撤销只改变完成状态，不修改当期内容';
    return '';
  }
  if (!validDate(key) || key > today) return '只能操作今天或过去的有效日期';
  const record = recordFor(data, item.id, key);
  if (!record && !isCheckInDate(item, key)) return '这一天不是该打卡的有效周期';
  if (action.type === 'CHECKIN_BACKFILL' && key >= today) return '补卡只能选择过去的日期';
  if (action.rangeStart !== undefined || action.rangeEnd !== undefined) return '请直接修改打卡名称中的数字';
  switch (action.type) {
    case 'CHECKIN_GENERATE': {
      if (item.paused) return '请先恢复此打卡';
      if (record && record.status !== 'pending') return '该周期已生成';
      const name = candidateName(item, record, data.checkInRecords, key, action);
      if (!name) return '请填写有效的本期名称；数字溢出时请手动调整';
      return item.autoIncrement ? validateCheckInName(name) : '';
    }
    case 'CHECKIN_COMPLETE': return !record || record.status === 'pending' ? '请先确认本期内容并生成日程' : (record.status === 'completed' ? '该周期已完成' : '');
    case 'CHECKIN_UNDO': return !record || record.status !== 'completed' ? '该周期尚未完成' : '';
    case 'CHECKIN_BACKFILL': {
      if (record?.status === 'completed') return '该周期已完成，无需重复补卡';
      return candidateName(item, record, data.checkInRecords, key, action) ? '' : '请填写本期实际完成的打卡名称';
    }
    default: return '不支持的打卡操作';
  }
}

function nameSnapshot(record: CheckInRecord, name: string): void {
  record.name = name; record.nameVersion = 1;
  const pattern = parseCheckInName(name); record.useRange = pattern.valid;
  record.rangeStart = pattern.valid ? pattern.start : 0; record.rangeEnd = pattern.valid ? pattern.end : 0;
}

function createRecord(item: CheckInItem, key: string, records: CheckInRecord[], periods: number = -1): CheckInRecord {
  const record = new CheckInRecord(); let range = periods >= 0 ? rangeAfterPeriods(item, periods) : recommendedRange(item, records, key);
  const pattern = parseCheckInName(item.name);
  // 提前完成的名称是快照。暂停压缩节律后，抵达该日期仍要跨过实际已用的编号。
  const anchor = item.rangeUpdatedFor || item.nameAnchorDate || item.startDate;
  if (item.autoIncrement && pattern.valid && item.pauses.some(p => !!p.to && p.from < p.to && p.to <= key)) {
    for (const saved of records) {
      if (saved.itemId !== item.id || !saved.advanced || saved.status !== 'completed' ||
        saved.key < anchor || saved.key > key || (saved.key === anchor && item.rangeUpdatedFor)) continue;
      const used = parseCheckInName(saved.name);
      if (!used.valid || used.prefix !== pattern.prefix || used.suffix !== pattern.suffix || used.mode !== pattern.mode) continue;
      const after = countPeriods(item, nextDay(saved.key), key);
      const reservedEnd = used.end + after * item.step;
      if (reservedEnd > range.end) {
        const start = used.mode === 'single' ? reservedEnd : (after ? reservedEnd - item.step + 1 : used.start);
        range = new CheckInRange(start, reservedEnd);
      }
    }
  }
  const name = item.autoIncrement && pattern.valid ? formatCheckInName(pattern, range.start, range.end) : item.name;
  record.itemId = item.id; record.key = key; record.group = item.group; nameSnapshot(record, name);
  // 溢出的建议保留为待手改状态，绝不回退到上一期名称后自动生成。
  if (!name && item.autoIncrement) { record.useRange = true; record.rangeStart = range.start; record.rangeEnd = range.end; }
  return record;
}

function allTasks(data: AppData): Task[] {
  let tasks = data.todayTasks.concat(data.futureTasks);
  data.history.forEach((entry: HistoryEntry): void => { tasks = tasks.concat(entry.tasks); });
  return tasks;
}
function removeLinkedTask(data: AppData, record: CheckInRecord): void {
  if (data.todayTasks.some((task: Task): boolean => task.checkInId === record.itemId && task.checkInKey === record.key && task.id === data.todayAnchorId)) data.todayAnchorId = null;
  data.todayTasks = data.todayTasks.filter((task: Task): boolean => task.checkInId !== record.itemId || task.checkInKey !== record.key);
  data.futureTasks = data.futureTasks.filter((task: Task): boolean => task.checkInId !== record.itemId || task.checkInKey !== record.key);
  data.history.forEach((entry: HistoryEntry): void => { entry.tasks = entry.tasks.filter((task: Task): boolean => task.checkInId !== record.itemId || task.checkInKey !== record.key); });
  data.history = data.history.filter((entry: HistoryEntry): boolean => entry.tasks.length > 0);
}
export function taskFor(data: AppData, record: CheckInRecord): Task {
  const task = new Task();
  task.id = record.taskId || 'checkin:' + record.itemId + ':' + record.key;
  record.taskId = task.id; task.checkInId = record.itemId; task.checkInKey = record.key;
  // 已删除的目录不因历史撤销而复活，原历史快照仍保留当时归属。
  task.group = record.group && data.groups.includes(record.group) ? record.group : null;
  task.text = checkInTaskText(record); task.createdAt = record.generatedAt || new Date().toISOString();
  task.scheduledDate = record.key; task.completed = record.status === 'completed'; task.progress = record.progress;
  task.completedAt = record.completedAt || null;
  task.completedDate = record.completedAt ? (record.advanced ? record.key : actualCompletionDate(record.completedAt)) : null;
  return task;
}
function actualCompletionDate(timestamp: string): string {
  const date = new Date(timestamp);
  return `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, '0')}-${String(date.getDate()).padStart(2, '0')}`;
}
function ensureRecordTask(data: AppData, record: CheckInRecord): void {
  const today = actualDate(data);
  if (record.status !== 'ready' || record.taskDetached || record.key > today) return;
  if (record.key === today && data.checkIns.some((item: CheckInItem): boolean => item.id === record.itemId && item.paused)) return;
  if (allTasks(data).some((task: Task): boolean => task.checkInId === record.itemId && task.checkInKey === record.key)) return;
  data.todayTasks.push(taskFor(data, record));
}
function advanceCurrentName(item: CheckInItem, record: CheckInRecord): void {
  item.name = record.name; item.nameVersion = 1;
  item.useRange = record.useRange; item.rangeStart = record.rangeStart; item.rangeEnd = record.rangeEnd;
  item.rangeUpdatedFor = record.key; item.nameAnchorDate = record.key;
}
function generate(data: AppData, item: CheckInItem, record: CheckInRecord, action: AppAction): void {
  if (action.text.length > 0) nameSnapshot(record, action.text.trim());
  record.status = 'ready'; record.generatedAt = new Date().toISOString(); record.taskDetached = false;
  if (record.key === actualDate(data) && (!item.rangeUpdatedFor || record.key >= item.rangeUpdatedFor)) advanceCurrentName(item, record);
  ensureRecordTask(data, record);
}

// 已确认的未来周期到期才接入日程；完成项错过到期日归档，撤销项保留为延期未完成。
function materializeConfirmed(data: AppData): void {
  const today = actualDate(data);
  data.checkInRecords.forEach((record: CheckInRecord): void => {
    if (record.key > today || record.taskId || record.taskDetached) return;
    const ready = record.status === 'ready';
    if (!ready && (!record.advanced || record.status !== 'completed')) return;
    const item = data.checkIns.find((value: CheckInItem): boolean => value.id === record.itemId);
    if (!item || (ready && (item.paused || !isCheckInDate(item, record.key)))) return;
    if (record.key === today && (!item.rangeUpdatedFor || item.rangeUpdatedFor < today) && !item.paused && isCheckInDate(item, today)) {
      // 已确认的未来快照不随编辑变化；当前进度仍按编辑后的规则推进，不倒退到旧内容。
      const current = createRecord(item, today, data.checkInRecords);
      if (current.name) advanceCurrentName(item, current);
    }
    if (ready) { ensureRecordTask(data, record); return; }
    const task = taskFor(data, record);
    if (record.key === today) data.todayTasks.push(task);
    else {
      let entry = data.history.find((value: HistoryEntry): boolean => value.date === record.key);
      if (!entry) { entry = new HistoryEntry(); entry.date = record.key; data.history.push(entry); }
      task.plannedDate = record.key; task.archivedAt = new Date().toISOString(); entry.tasks.push(task);
    }
  });
}

// 启动/回前台和真实日期推进共用，遗漏日期不伪造已生成记录，名称按实际有效周期对齐。
export function syncCheckIns(data: AppData, key: string = actualDate(data)): void {
  if (!validDate(key) || key !== actualDate(data)) return;
  materializeConfirmed(data);
  data.checkIns.forEach((item: CheckInItem): void => {
    // 配额计划没有固定日期，不生成每日记录 / 任务；由打卡页按配额窗口实时派生。
    if (item.quota > 0) return;
    if (item.paused || item.deleted || !isCheckInDate(item, key)) return;
    let record = recordFor(data, item.id, key);
    if (!record) { record = createRecord(item, key, data.checkInRecords); data.checkInRecords.push(record); }
    if (record.status !== 'pending') return;
    if (record.name && (!item.autoIncrement || !validateCheckInName(record.name))) generate(data, item, record, new AppAction('CHECKIN_GENERATE'));
  });
}

function scheduleSnapshot(item: CheckInItem, effectiveFrom: string): CheckInSchedule {
  const schedule = new CheckInSchedule(); schedule.effectiveFrom = effectiveFrom;
  schedule.startDate = item.startDate; schedule.frequency = item.frequency;
  schedule.weekdays = item.weekdays.slice(); schedule.monthDays = item.monthDays.slice();
  schedule.quota = item.quota; schedule.carryOver = item.carryOver;
  return schedule;
}
export function saveItem(data: AppData, source: CheckInItem): CheckInItem {
  const item = CheckInItem.copy(source); const today = actualDate(data);
  item.name = item.name.trim(); item.nameVersion = 1;
  item.group = item.group.trim();
  if (item.group && !data.groups.includes(item.group)) data.groups.push(item.group);
  const pattern = parseCheckInName(item.name); item.useRange = pattern.valid;
  item.rangeStart = pattern.valid ? pattern.start : 0; item.rangeEnd = pattern.valid ? pattern.end : 0;
  item.incrementMode = 'segment'; item.count = item.step;
  const old = data.checkIns.find((value: CheckInItem): boolean => value.id === item.id);
  if (!old) {
    item.id = item.id || `${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 10)}`;
    item.createdAt = new Date().toISOString(); item.deleted = false; item.deletedDate = '';
    item.rangeUpdatedFor = ''; item.nameAnchorDate = item.startDate > today ? item.startDate : today;
    item.pauses = []; item.schedules = [scheduleSnapshot(item, item.startDate)];
    if (item.paused) { const pause = new CheckInPause(); pause.from = today; item.pauses.push(pause); }
    data.checkIns.push(item); return item;
  }
  // 编辑不能经表单绕过暂停/结束/删除动作，也不能重写历史停用区间。
  item.paused = old.paused; item.deleted = old.deleted; item.createdAt = old.createdAt; item.deletedDate = old.deletedDate;
  item.endedDate = old.endedDate;
  item.pauses = old.pauses.map((pause: CheckInPause): CheckInPause => CheckInPause.copy(pause));
  item.schedules = old.schedules.map((schedule: CheckInSchedule): CheckInSchedule => CheckInSchedule.copy(schedule));
  if (item.schedules.length === 0) item.schedules.push(scheduleSnapshot(old, old.startDate));
  if (item.quota > 0) {
    // 配额模式不生成固定周期；切换时清掉今天 / 未来未完成的固定记录与日程，已完成快照保留。
    const switching = old.quota === 0;
    if (switching && item.autoIncrement && item.name === old.name) {
      const fixedToday = recordFor(data, item.id, today);
      const consumed = fixedToday?.status === 'completed' ||
        (!fixedToday && validDate(old.rangeUpdatedFor) && old.rangeUpdatedFor < today);
      if (consumed) {
        const next = nextCheckInName(item);
        if (next) {
          item.name = next; const nextPattern = parseCheckInName(next);
          item.useRange = nextPattern.valid && nextPattern.mode === 'range';
          if (nextPattern.valid) { item.rangeStart = nextPattern.start; item.rangeEnd = nextPattern.end; }
        }
      }
    }
    item.rangeUpdatedFor = old.rangeUpdatedFor; item.nameAnchorDate = old.nameAnchorDate || today;
    const quotaChanged = old.quota !== item.quota || old.carryOver !== item.carryOver ||
      old.frequency !== item.frequency || old.startDate !== item.startDate;
    if (quotaChanged) {
      item.schedules = item.schedules.filter((schedule: CheckInSchedule): boolean => schedule.effectiveFrom < today);
      item.schedules.push(scheduleSnapshot(item, today));
    }
    data.checkIns = data.checkIns.map((value: CheckInItem): CheckInItem => value.id === item.id ? item : value);
    if (switching) {
      data.checkInRecords = data.checkInRecords.filter((record: CheckInRecord): boolean =>
        record.itemId !== item.id || record.key < today || record.status === 'completed');
      data.todayTasks = data.todayTasks.filter((task: Task): boolean => task.checkInId !== item.id || task.completed);
      data.futureTasks = data.futureTasks.filter((task: Task): boolean => task.checkInId !== item.id);
    }
    if (old.group !== item.group) {
      data.checkInRecords.forEach((record: CheckInRecord): void => { if (record.itemId === item.id) record.group = item.group; });
      data.todayTasks.concat(data.futureTasks).forEach((task: Task): void => { if (task.checkInId === item.id) task.group = item.group || null; });
    }
    return item;
  }
  const scheduleChanged = old.startDate !== item.startDate || old.frequency !== item.frequency ||
    old.quota !== item.quota || old.carryOver !== item.carryOver ||
    old.weekdays.join(',') !== item.weekdays.join(',') || old.monthDays.join(',') !== item.monthDays.join(',');
  if (scheduleChanged) {
    // 同一天的再次编辑替换当日版本；旧的未来生效版本不能在到期时覆盖新设置。
    item.schedules = item.schedules.filter((schedule: CheckInSchedule): boolean => schedule.effectiveFrom < today);
    item.schedules.push(scheduleSnapshot(item, today));
  }
  item.rangeUpdatedFor = old.rangeUpdatedFor; item.nameAnchorDate = old.nameAnchorDate || today;
  const oldPattern = parseCheckInName(old.name);
  const numberChanged = oldPattern.valid !== pattern.valid || oldPattern.mode !== pattern.mode ||
    oldPattern.start !== pattern.start || oldPattern.end !== pattern.end;
  const todayRecord = recordFor(data, item.id, today);
  const completedPeriodStillDue = todayRecord?.status === 'completed' && countSchedule(scheduleOf(item, today), today, today) > 0;
  if (numberChanged || (scheduleChanged && !completedPeriodStillDue)) {
    // 自动生成但尚未完成的今日周期可编辑。只有真实完成的快照才占用今日的原编号。
    const firstEditable = todayRecord?.status === 'completed' ? nextDay(today) : today;
    const anchorDate = item.startDate > firstEditable ? item.startDate : firstEditable;
    // 只改节律（不重新定义数字）时，若当前名称已被更早的有效周期占用，新锚点必须从下一期名称开始。
    // 否则「昨天已打卡 359-368，今天改频率」会把 359-368 再分配给今天，时间线出现两期同名内容。
    if (!numberChanged && item.autoIncrement && item.name.length > 0) {
      const todayCompleted = todayRecord?.status === 'completed';
      // 今日已完成的快照占用了当前名称；今日没有快照且上次生成在昨天及以前时，名称同样已被历史周期占用。
      // 今日存在未完成快照时，名称仍属于今天这个可编辑周期，不能提前递增。
      const consumed = !!todayCompleted ||
        (!todayRecord && validDate(old.rangeUpdatedFor) && old.rangeUpdatedFor < today);
      if (consumed) {
        const marker = todayCompleted || !validDate(old.rangeUpdatedFor) ? today : old.rangeUpdatedFor;
        const advanced = rangeAfterPeriods(item, countPeriods(item, nextDay(marker), anchorDate));
        const currentPattern = parseCheckInName(item.name);
        if (currentPattern.valid && advanced.start >= 0 && advanced.end >= advanced.start) {
          const advancedName = formatCheckInName(currentPattern, advanced.start, advanced.end);
          if (advancedName.length > 0) {
            item.name = advancedName;
            item.useRange = true; item.rangeStart = advanced.start; item.rangeEnd = advanced.end;
          }
        }
      }
    }
    item.rangeUpdatedFor = ''; item.nameAnchorDate = anchorDate;
  }
  data.checkIns = data.checkIns.map((value: CheckInItem): CheckInItem => value.id === item.id ? item : value);
  if (old.group !== item.group) {
    // 归属变更同步仍在日程中的周期和未来周期；已归档内容保持历史分组。
    const activeKeys: string[] = [];
    data.todayTasks.concat(data.futureTasks).forEach((task: Task): void => {
      if (task.checkInId !== item.id) return;
      task.group = item.group || null; activeKeys.push(task.checkInKey);
    });
    data.checkInRecords.forEach((record: CheckInRecord): void => {
      if (record.itemId === item.id && (record.key >= today || activeKeys.includes(record.key))) record.group = item.group;
    });
  }
  const contentChanged = scheduleChanged || old.name !== item.name || old.autoIncrement !== item.autoIncrement || old.step !== item.step;
  if (contentChanged) {
    // 过去内容与已完成快照不可回写；今日、未来尚未完成的周期跟随新计划同步刷新。
    data.checkInRecords = data.checkInRecords.filter((record: CheckInRecord): boolean => {
      if (record.itemId !== item.id || record.key < today || record.status === 'completed') return true;
      if (countSchedule(scheduleOf(item, record.key), record.key, record.key) === 0) {
        removeLinkedTask(data, record); return false;
      }
      const next = createRecord(item, record.key, data.checkInRecords);
      nameSnapshot(record, next.name); record.status = next.name ? 'ready' : 'pending';
      if (!next.name) { removeLinkedTask(data, record); record.taskId = ''; return true; }
      allTasks(data).forEach((task: Task): void => {
        if (task.checkInId === item.id && task.checkInKey === record.key) task.text = record.name;
      });
      return true;
    });
    const current = recordFor(data, item.id, today);
    if (current?.status === 'ready' && !item.paused && isCheckInDate(item, today)) {
      advanceCurrentName(item, current); ensureRecordTask(data, current);
    }
  }
  return item;
}

// 编辑进度只定位今天或新节律的首个有效周期，不把旧日期的百分比当作计划默认值。
export function checkInEditableRecord(data: AppData, source: CheckInItem): CheckInRecord | undefined {
  if (source.quota > 0) return undefined;
  const today = actualDate(data); const item = CheckInItem.copy(source);
  if (!validDate(today) || !validDate(item.startDate)) return undefined;
  const schedule = scheduleSnapshot(item, today);
  const from = item.startDate > today ? item.startDate : today;
  const key = scheduledOnOrAfter(schedule, from);
  if (!validDate(key) || (item.paused && key !== today)) return undefined;
  const existing = recordFor(data, item.id, key);
  if (existing) return CheckInRecord.copy(existing);
  if (item.paused) return undefined;
  item.schedules = item.schedules.filter((value: CheckInSchedule): boolean => value.effectiveFrom < today);
  item.schedules.push(schedule);
  const record = createRecord(item, key, data.checkInRecords);
  record.status = record.name ? 'ready' : 'pending'; return record;
}

// 编辑进度默认定位今天或新节律的首个有效周期；从某条历史日程进入时可由 progressKey 指定该期。
// 只写已有周期快照，不为过去日期伪造新记录；不把旧日期的百分比当作计划默认值。
function saveProgress(data: AppData, item: CheckInItem, progress: number | null | undefined, progressKey: string = ''): void {
  if (progress === undefined || item.quota > 0) return;
  let record: CheckInRecord | undefined;
  if (progressKey) {
    if (!validDate(progressKey) || progressKey > actualDate(data)) return;
    record = recordFor(data, item.id, progressKey);
    if (!record || record.status === 'pending') return;
  } else {
    const target = checkInEditableRecord(data, item);
    if (!target || target.status === 'pending') return;
    record = recordFor(data, item.id, target.key);
    if (!record) {
      if (progress === null) return;
      record = target; record.generatedAt = new Date().toISOString(); data.checkInRecords.push(record);
    }
  }
  if (!record) return;
  record.progress = progress === null ? null : Math.round(progress);
  if (record.progress !== null) {
    const completed = record.progress >= 100;
    const wasCompleted = record.status === 'completed';
    if (completed && !wasCompleted) record.completedAt = new Date().toISOString();
    if (!completed) record.completedAt = '';
    record.status = completed ? 'completed' : 'ready';
    record.advanced = completed && (wasCompleted ? record.advanced : record.key > actualDate(data));
    record.taskDetached = false;
  }
  if (record.key > actualDate(data)) { record.taskId = ''; return; }
  const recordKey = record.key;
  const linked = allTasks(data).find((task: Task): boolean => task.checkInId === item.id && task.checkInKey === recordKey);
  if (linked) {
    linked.progress = record.progress; linked.completed = record.status === 'completed';
    linked.completedAt = record.completedAt || null;
    linked.completedDate = record.completedAt ? (record.advanced ? record.key : actualCompletionDate(record.completedAt)) : null;
  } else if (!item.paused && !record.taskDetached && record.key === actualDate(data)) {
    // 指定历史期数只更新已有快照 / 日程；没有关联日程时不为过去日期重新造一条今日任务。
    data.todayTasks.push(taskFor(data, record));
  }
}

export function applyCheckInAction(data: AppData, action: AppAction): void {
  if (validateCheckInAction(data, action)) return;
  if (action.type === 'CHECKIN_SYNC') { syncCheckIns(data); return; }
  if (action.type === 'CHECKIN_CLEAR_ARCHIVE') { purgeEndedCheckIns(data); return; }
  if (action.type === 'CHECKIN_SAVE' && action.checkIn) {
    const saved = saveItem(data, action.checkIn); syncCheckIns(data); saveProgress(data, saved, action.progress, action.key); return;
  }
  const item = data.checkIns.find((value: CheckInItem): boolean => value.id === action.id);
  if (!item) return;
  // 置顶只改变展示偏好，不能经保存表单重新解析名称或重写旧计划字段。
  if (action.type === 'CHECKIN_QUOTA_PIN') { item.quotaPinned = action.quotaPinned === true; return; }
  const today = actualDate(data); const key = action.key || today;
  if (action.type === 'CHECKIN_END') { endCheckIn(data, item); return; }
  if (action.type === 'CHECKIN_RESTORE') { restoreCheckIn(data, item); return; }
  if (action.type === 'CHECKIN_PAUSE') {
    item.paused = true;
    const pause = new CheckInPause();
    pause.from = today;
    item.pauses.push(pause);
    // 仅回收本期未完成日程，保留周期快照、进度和原日程 ID，恢复时可原样生成。
    data.todayTasks = data.todayTasks.filter((task: Task): boolean => {
      if (task.checkInId !== item.id || task.checkInKey !== today || task.completed) return true;
      if (task.id === data.todayAnchorId) data.todayAnchorId = null;
      return false;
    });
    return;
  }
  if (action.type === 'CHECKIN_RESUME') {
    const open = item.pauses.find(p => !p.to);
    item.paused = false;
    item.pauses.forEach((pause: CheckInPause): void => {
      if (!pause.to) { pause.to = today; pause.resumeNumberChecked = true; }
    });
    if (open) resumeNumbering(data, item, open.from, today);
    syncCheckIns(data);
    if (item.quota === 0 && isCheckInDate(item, today)) {
      const currentRecord = recordFor(data, item.id, today);
      if (currentRecord) ensureRecordTask(data, currentRecord);
    }
    return;
  }
  if (action.type === 'CHECKIN_DELETE') { purgeCheckIn(data, item.id); return; }
  if (item.quota > 0) {
    if (action.type === 'CHECKIN_QUOTA_ADD') { addQuotaCompletion(data, item, key); return; }
    if (action.type === 'CHECKIN_QUOTA_REMOVE') { removeQuotaCompletion(data, item, key); return; }
    return;
  }
  let record = recordFor(data, item.id, key);
  if (action.type === 'CHECKIN_ADVANCE') {
    const preview = previewCheckInRecord(data, item.id, key); if (!preview) return;
    if (!record) { record = preview; data.checkInRecords.push(record); }
    record.status = 'completed'; record.advanced = true; record.backfilled = false;
    if (record.progress !== null) record.progress = 100;
    record.completedAt = new Date().toISOString(); record.generatedAt = record.completedAt; record.taskId = ''; return;
  }
  if (!record) { record = createRecord(item, key, data.checkInRecords); data.checkInRecords.push(record); }
  if (action.type === 'CHECKIN_GENERATE') { generate(data, item, record, action); return; }
  if (action.type === 'CHECKIN_UNDO') {
    record.status = 'ready'; record.completedAt = ''; record.advanced = false; record.taskDetached = false;
    if (record.progress !== null && record.progress >= 100) record.progress = 0;
    removeLinkedTask(data, record);
    if (key > today) { record.taskId = ''; record.backfilled = false; return; }
    ensureRecordTask(data, record); return;
  }
  if (action.type === 'CHECKIN_BACKFILL' || action.type === 'CHECKIN_COMPLETE') {
    if (action.type === 'CHECKIN_BACKFILL') {
      record.backfilled = true;
      if (action.text.length > 0) nameSnapshot(record, action.text.trim());
    }
    record.status = 'completed'; record.completedAt = new Date().toISOString(); record.advanced = false;
    if (record.progress !== null) record.progress = 100;
    if (action.notes !== undefined) record.notes = action.notes.trim();
    const task = allTasks(data).find((value: Task): boolean => value.checkInId === item.id && value.checkInKey === key);
    if (task) { task.text = checkInTaskText(record); task.completed = true; task.completedAt = record.completedAt; task.completedDate = today; if (task.progress !== null) task.progress = 100; }
    // 补卡只落独立历史快照；从未生成的过去周期不会因此产生当日日程。
  }
}

// 普通日程及桌面卡片的完成入口仍共享 reducer，完成时间和备注不会被反向丢失。
export function syncCheckInCompletion(data: AppData): void {
  allTasks(data).forEach((task: Task): void => {
    if (!task.checkInId || !task.checkInKey || task.checkInKey > actualDate(data)) return;
    const record = recordFor(data, task.checkInId, task.checkInKey);
    if (!record || record.status === 'pending') return;
    record.group = task.group || '';
    // 普通日程/卡片修改进度同样写回周期，重启和撤销后不丢失百分比。
    record.progress = task.progress;
    if (task.completed && record.progress !== null) { record.progress = 100; task.progress = 100; }
    else if (!task.completed && record.progress !== null && record.progress >= 100) { record.progress = 0; task.progress = 0; }
    if (task.completed && record.status !== 'completed') { record.status = 'completed'; record.completedAt = task.completedAt || new Date().toISOString(); }
    else if (!task.completed && record.status === 'completed') { record.status = 'ready'; record.completedAt = ''; record.advanced = false; }
  });
}

export function skipCheckInTask(data: AppData, task: Task): void {
  if (data.checkIns.some((item: CheckInItem): boolean => item.id === task.checkInId && item.deleted)) return;
  const record = recordFor(data, task.checkInId, task.checkInKey);
  if (record) { record.status = 'ready'; record.completedAt = ''; record.advanced = false; record.taskDetached = true; }
}

// 结束打卡：停止生成新周期并收入历史打卡，保留全部周期快照和已归档日程。
// 已完成的当日日程保留；未完成的从当日 / 未来列表移除，不写回历史。
function endCheckIn(data: AppData, item: CheckInItem): void {
  const today = actualDate(data);
  item.endedDate = today;
  item.paused = true;
  // 暂停区间同时承担“结束到恢复之间不占周期”的作用，编号不会按日历天跳号。
  if (!item.pauses.some((pause: CheckInPause): boolean => !pause.to)) {
    const pause = new CheckInPause(); pause.from = today; item.pauses.push(pause);
  }
  const removedIds = data.todayTasks.filter((task: Task): boolean => task.checkInId === item.id && !task.completed)
    .map((task: Task): string => task.id);
  data.todayTasks = data.todayTasks.filter((task: Task): boolean => task.checkInId !== item.id || task.completed);
  data.futureTasks = data.futureTasks.filter((task: Task): boolean => task.checkInId !== item.id);
  if (data.todayAnchorId && removedIds.includes(data.todayAnchorId)) data.todayAnchorId = null;
}

// 已收回的暂停首日不占编号。同日恢复仍沿用原快照；跨日恢复从首个有效日重新分配。
function resumeNumbering(data: AppData, item: CheckInItem, from: string, today: string): void {
  if (!item.autoIncrement || item.quota || from >= today) return;
  const held = recordFor(data, item.id, from);
  if (item.rangeUpdatedFor === from && held?.status === 'ready' && held.name === item.name) {
    item.rangeUpdatedFor = '';
    item.nameAnchorDate = today;
  }
  // 暂停期间已实际完成的提前快照仍占用其编号。
  const pattern = parseCheckInName(item.name);
  const completed = data.checkInRecords.filter(r => r.itemId === item.id && r.status === 'completed' &&
    r.key >= from && r.key < today).sort((a, b) => b.key.localeCompare(a.key));
  for (const record of completed) {
    const saved = parseCheckInName(record.name);
    if (saved.valid && saved.mode === pattern.mode && saved.prefix === pattern.prefix &&
      saved.suffix === pattern.suffix && saved.end >= pattern.end && record.key >= item.rangeUpdatedFor) {
      advanceCurrentName(item, record);
      break;
    }
  }
  refreshResumeProjections(data, item, today);
}

function refreshResumeProjections(data: AppData, item: CheckInItem, today: string): void {
  for (const record of data.checkInRecords) {
    if (record.itemId !== item.id || record.key < today || record.status === 'completed' ||
      !isCheckInDate(item, record.key)) continue;
    const next = createRecord(item, record.key, data.checkInRecords);
    nameSnapshot(record, next.name);
    record.status = next.name ? 'ready' : 'pending';
  }
}

// 旧版可能已经写入多推进一期的待办。仅修正可从暂停首日快照精确重现的当前期。
function repairResumeNumbering(data: AppData, item: CheckInItem): void {
  const pause = item.pauses.filter(p => !!p.to).sort((a, b) => b.to.localeCompare(a.to))[0];
  if (!pause || pause.resumeNumberChecked) return;
  pause.resumeNumberChecked = true;
  const today = actualDate(data);
  if (item.paused || item.endedDate || item.quota || !item.autoIncrement || pause.from >= pause.to ||
    item.rangeUpdatedFor !== today || !isCheckInDate(item, today) || countPeriods(item, pause.to, today) !== 1) return;
  const held = recordFor(data, item.id, pause.from);
  const current = recordFor(data, item.id, today);
  if (held?.status !== 'ready' || current?.status !== 'ready' || !current.generatedAt || current.name !== item.name ||
    item.schedules.some(s => s.effectiveFrom > pause.from && s.effectiveFrom <= today) ||
    data.checkInRecords.some(r => r.itemId === item.id && r.key >= pause.from && r.key <= today && r.status === 'completed')) return;
  const previous = CheckInItem.copy(item);
  advanceCurrentName(previous, held);
  if (nextCheckInName(previous) !== current.name) return;
  nameSnapshot(current, held.name);
  advanceCurrentName(item, current);
  refreshResumeProjections(data, item, today);
}

// 恢复打卡：从今天（或今天之后的第一个有效周期）继续，闭合暂停区间后重新参与生成。
function restoreCheckIn(data: AppData, item: CheckInItem): void {
  const today = actualDate(data);
  item.endedDate = '';
  item.paused = false;
  item.pauses.forEach((pause: CheckInPause): void => { if (!pause.to) { pause.to = today; pause.resumeNumberChecked = true; } });
  syncCheckIns(data);
  const record = recordFor(data, item.id, today);
  if (record && record.status === 'ready') { record.taskDetached = false; ensureRecordTask(data, record); }
}

function restoredCheckIn(source: CheckInItem, today: string): CheckInItem {
  const item = CheckInItem.copy(source);
  item.endedDate = '';
  item.paused = false;
  item.pauses.forEach((pause: CheckInPause): void => { if (!pause.to) { pause.to = today; pause.resumeNumberChecked = true; } });
  return item;
}

// 历史打卡的恢复提示与实际恢复共用同一套推算，避免界面预览和保存结果不一致。
export function previewCheckInRestore(data: AppData, itemId: string): CheckInRecord | undefined {
  const source = data.checkIns.find((value: CheckInItem): boolean => value.id === itemId);
  if (!source || !source.endedDate) return undefined;
  return checkInEditableRecord(data, restoredCheckIn(source, actualDate(data)));
}

function purgeEndedCheckIns(data: AppData): void {
  const ids = data.checkIns.filter((item: CheckInItem): boolean => !!item.endedDate)
    .map((item: CheckInItem): string => item.id);
  ids.forEach((id: string): void => purgeCheckIn(data, id));
}

// 永久删除仅按关联标识清理，同名的普通日程和其他计划不受影响。
function purgeCheckIn(data: AppData, id: string): void {
  const removedAnchor = data.todayTasks.some((task: Task): boolean => task.checkInId === id && task.id === data.todayAnchorId);
  data.checkIns = data.checkIns.filter((item: CheckInItem): boolean => item.id !== id);
  data.checkInRecords = data.checkInRecords.filter((record: CheckInRecord): boolean => record.itemId !== id);
  data.todayTasks = data.todayTasks.filter((task: Task): boolean => task.checkInId !== id);
  data.futureTasks = data.futureTasks.filter((task: Task): boolean => task.checkInId !== id);
  data.history.forEach((entry: HistoryEntry): void => { entry.tasks = entry.tasks.filter((task: Task): boolean => task.checkInId !== id); });
  data.history = data.history.filter((entry: HistoryEntry): boolean => entry.tasks.length > 0);
  if (removedAnchor) data.todayAnchorId = null;
}

// 旧版独立范围并入名称一次。已有可识别数字时保留原名，避免重复范围。
function migrateLegacyName(name: string, useRange: boolean, start: number, end: number): string {
  if (!useRange || parseCheckInName(name).valid || validateCheckInRange(start, end)) return name;
  return name.trim() + ' ' + start.toString() + '-' + end.toString();
}

export function normalizeCheckIns(data: AppData, raw: AppData): void {
  const ids: string[] = []; const keys: string[] = []; const deletedIds: string[] = [];
  data.checkIns = [];
  if (Array.isArray(raw.checkIns)) raw.checkIns.forEach((value: CheckInItem): void => {
    if (!value) return;
    if (value.deleted === true && typeof value.id === 'string') { deletedIds.push(value.id); return; }
    const item = CheckInItem.copy(value);
    if (item.nameVersion < 1) {
      item.name = migrateLegacyName(item.name, item.useRange, item.rangeStart, item.rangeEnd);
      const pattern = parseCheckInName(item.name);
      item.step = pattern.mode === 'range' ? (Number.isSafeInteger(item.count) && item.count > 0 ? item.count : pattern.step) : item.step;
      item.nameVersion = 1; item.incrementMode = 'segment';
      item.useRange = pattern.valid;
      if (pattern.valid) { item.rangeStart = pattern.start; item.rangeEnd = pattern.end; }
      // 无法唯一识别的旧计划保留手动运行，不擅自选其中一个数字递增。
      if (!pattern.valid || !Number.isSafeInteger(item.step) || item.step < 1) item.autoIncrement = false;
    }
    if (!validDate(item.nameAnchorDate)) item.nameAnchorDate = validDate(item.rangeUpdatedFor) ? item.rangeUpdatedFor : (item.startDate > actualDate(data) ? item.startDate : actualDate(data));
    // 已结束计划必为暂停，且必须有开放暂停区间；旧数据缺字段时按进行中读取。
    if (!validDate(item.endedDate)) item.endedDate = '';
    if (item.endedDate) {
      item.paused = true;
      if (!item.pauses.some((pause: CheckInPause): boolean => !pause.to)) {
        const pause = new CheckInPause(); pause.from = item.endedDate; item.pauses.push(pause);
      }
    }
    if (!item.id || ids.includes(item.id) || validateCheckIn(item)) return;
    ids.push(item.id); data.checkIns.push(item);
  });
  data.checkInRecords = [];
  if (Array.isArray(raw.checkInRecords)) raw.checkInRecords.forEach((value: CheckInRecord): void => {
    if (!value) return;
    const record = CheckInRecord.copy(value); const key = record.itemId + '\u0000' + record.key;
    if (!record.itemId || !validDate(record.key) || keys.includes(key)) return;
    if (record.nameVersion < 1) {
      record.name = migrateLegacyName(record.name, record.useRange, record.rangeStart, record.rangeEnd);
      record.nameVersion = 1;
    }
    keys.push(key); data.checkInRecords.push(record);
  });
  deletedIds.forEach((id: string): void => purgeCheckIn(data, id));
  data.checkIns.forEach(item => repairResumeNumbering(data, item));
  // 关联日程按其自己的记录快照迁移文字，绝不套用已编辑的计划名称。
  const snapshots = new Map<string, CheckInRecord>();
  data.checkInRecords.forEach((record: CheckInRecord): void => { snapshots.set(record.itemId + '\u0000' + record.key, record); });
  const taskKeys: string[] = [];
  const unique = (task: Task): boolean => {
    if (!task.checkInId || !task.checkInKey) return true;
    if (task.checkInKey > actualDate(data)) return false;
    const key = task.checkInId + '\u0000' + task.checkInKey;
    if (taskKeys.includes(key)) return false;
    taskKeys.push(key); task.dueDate = null; task.startDate = null; task.scheduledDate = task.checkInKey;
    const record = snapshots.get(key); if (record) task.text = record.name;
    return true;
  };
  data.todayTasks = data.todayTasks.filter(unique);
  data.history.forEach((entry: HistoryEntry): void => { entry.tasks = entry.tasks.filter(unique); });
  data.history = data.history.filter((entry: HistoryEntry): boolean => entry.tasks.length > 0);
  const misplaced = data.futureTasks.filter((task: Task): boolean => !!task.checkInId && !!task.checkInKey).filter(unique);
  data.futureTasks = data.futureTasks.filter((task: Task): boolean => !task.checkInId || !task.checkInKey);
  data.todayTasks = data.todayTasks.concat(misplaced);
  syncCheckInCompletion(data);
}
// 暂停时保留未完成快照供同日恢复；时间线和日历只展示暂停区间内已完成的快照。
function visibleRecord(item: CheckInItem, record: CheckInRecord): boolean {
  return record.status === 'completed' || !pausedOn(item, record.key);
}

// 时间线补齐未打开应用时错过的有效周期，合成项只读且不产生日程。
export function checkInTimeline(data: AppData, itemId: string, limit: number = 180): CheckInRecord[] {
  const item = data.checkIns.find((value: CheckInItem): boolean => value.id === itemId);
  // 配额模式按窗口展示，不生成每日时间线。
  if (item && item.quota > 0) return [];
  const records = data.checkInRecords.filter((record: CheckInRecord): boolean => record.itemId === itemId && record.key <= actualDate(data));
  if (!item) return records.map((record: CheckInRecord): CheckInRecord => CheckInRecord.copy(record)).sort((left: CheckInRecord, right: CheckInRecord): number => right.key.localeCompare(left.key)).slice(0, limit);
  const dates: string[] = [item.startDate].concat(records.map((record: CheckInRecord): string => record.key));
  item.schedules.forEach((schedule: CheckInSchedule): void => { dates.push(schedule.startDate); });
  const earliest = dates.filter((key: string): boolean => validDate(key)).sort()[0];
  const byDate = new Map<string, CheckInRecord>(); records.forEach((record: CheckInRecord): void => { byDate.set(record.key, record); });
  const result: CheckInRecord[] = [];
  let key = actualDate(data);
  while (earliest && key >= earliest && result.length < Math.max(0, limit)) {
    const existing = byDate.get(key);
    if (existing) {
      if (visibleRecord(item, existing)) result.push(CheckInRecord.copy(existing));
    }
    else if (isCheckInDate(item, key)) {
      const record = new CheckInRecord(); record.itemId = item.id; record.key = key; record.status = 'ready'; result.push(record);
    }
    const date = dateValue(key); date.setDate(date.getDate() - 1);
    key = `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, '0')}-${String(date.getDate()).padStart(2, '0')}`;
  }
  return result;
}

// 所有日期预览都是副本；不存在的过去快照不套用今天名称。
export function previewCheckInRecord(data: AppData, itemId: string, key: string): CheckInRecord | undefined {
  if (!validDate(key)) return undefined;
  const item = data.checkIns.find((value: CheckInItem): boolean => value.id === itemId);
  // 配额计划没有固定日期，也没有未来预览。
  if (item && item.quota > 0) {
    const quotaRecord = recordFor(data, itemId, key);
    return quotaRecord ? CheckInRecord.copy(quotaRecord) : undefined;
  }
  const existing = recordFor(data, itemId, key);
  if (existing) return !item || visibleRecord(item, existing) ? CheckInRecord.copy(existing) : undefined;
  if (!item || item.deleted || !isCheckInDate(item, key)) return undefined;
  if (key < actualDate(data)) {
    const record = new CheckInRecord(); record.itemId = itemId; record.key = key; record.status = 'ready'; return record;
  }
  if (item.paused) return undefined;
  const record = createRecord(item, key, data.checkInRecords);
  record.status = record.name ? 'ready' : 'pending'; return record;
}

function scheduledOnOrAfter(schedule: CheckInSchedule, key: string): string {
  if (schedule.frequency === 'daily') return key;
  const date = dateValue(key);
  if (schedule.frequency === 'weekly') {
    const offsets = schedule.weekdays.filter((day: number): boolean => day >= 0 && day <= 6)
      .map((day: number): number => (day - date.getDay() + 7) % 7).sort((a: number, b: number): number => a - b);
    if (offsets.length === 0) return '';
    date.setDate(date.getDate() + offsets[0]);
    return String(date.getFullYear()).padStart(4, '0') + '-' + String(date.getMonth() + 1).padStart(2, '0') + '-' + String(date.getDate()).padStart(2, '0');
  }
  const days = schedule.monthDays.filter((day: number): boolean => day >= 1 && day <= 31).slice().sort((a: number, b: number): number => a - b);
  if (days.length === 0) return '';
  let month = date.getFullYear() * 12 + date.getMonth(); let lower = date.getDate();
  while (month < 10000 * 12) {
    const year = Math.floor(month / 12); const index = month % 12;
    const last = new Date(year, index + 1, 0, 12).getDate();
    const day = days.find((value: number): boolean => value >= lower && value <= last);
    if (day !== undefined) return String(year).padStart(4, '0') + '-' + String(index + 1).padStart(2, '0') + '-' + String(day).padStart(2, '0');
    month++; lower = 1;
  }
  return '';
}

// limit 表示需要展示的周期数；扩大 limit 可继续读取，休息日不占行。
export function checkInFutureTimeline(data: AppData, itemId: string, limit: number = 30): CheckInRecord[] {
  const count = Number.isFinite(limit) ? Math.max(0, Math.floor(limit)) : 30;
  if (count === 0) return [];
  const futureItem = data.checkIns.find((value: CheckInItem): boolean => value.id === itemId);
  // 配额计划没有具体未来日期，不生成未来条目。
  if (futureItem && futureItem.quota > 0) return [];
  const today = actualDate(data); const byDate = new Map<string, CheckInRecord>();
  data.checkInRecords.filter((record: CheckInRecord): boolean => record.itemId === itemId && record.key > today && (!futureItem || visibleRecord(futureItem, record)))
    .forEach((record: CheckInRecord): void => { byDate.set(record.key, CheckInRecord.copy(record)); });
  const item = data.checkIns.find((value: CheckInItem): boolean => value.id === itemId);
  if (item && !item.paused && !item.deleted && !validateCheckIn(item)) {
    let generated = 0; let periods = -1; let key = nextDay(today);
    while (validDate(key) && generated < count) {
      if (item.deletedDate && key >= item.deletedDate) break;
      const pause = item.pauses.find((value: CheckInPause): boolean => value.from <= key && (!value.to || key < value.to));
      if (pause) { if (!pause.to || !validDate(pause.to)) break; key = pause.to; continue; }
      const schedule = scheduleOf(item, key);
      if (!validDate(schedule.startDate)) break;
      if (schedule.startDate > key) {
        // 若节律在开始日期之前有新的版本，先跳到版本边界再重新判断。
        const changes = item.schedules.filter((value: CheckInSchedule): boolean => value.effectiveFrom > key && value.effectiveFrom < schedule.startDate)
          .map((value: CheckInSchedule): string => value.effectiveFrom).sort();
        key = changes[0] || schedule.startDate; continue;
      }
      const due = scheduledOnOrAfter(schedule, key);
      if (!validDate(due)) break;
      if (due > key) {
        const boundaries = item.schedules.map((value: CheckInSchedule): string => value.effectiveFrom)
          .concat(item.pauses.map((value: CheckInPause): string => value.from))
          .filter((date: string): boolean => date > key && date < due).sort();
        key = boundaries[0] || due; continue;
      }
      if (isCheckInDate(item, key)) {
        periods = periods < 0 ? projectedPeriods(item, key) : periods + 1;
        const existing = recordFor(data, itemId, key);
        const record = existing ? CheckInRecord.copy(existing) : createRecord(item, key, data.checkInRecords, periods);
        if (!existing) record.status = record.name ? 'ready' : 'pending';
        byDate.set(key, record); generated++;
      }
      key = nextDay(key);
    }
  }
  return Array.from(byDate.values()).sort((left: CheckInRecord, right: CheckInRecord): number => left.key.localeCompare(right.key)).slice(0, count);
}

// 连续值按应打卡日计算，休息日与暂停日不打断；整体某日所有应打项目完成才计为完成日。
// 已结束计划不再计入整体统计；按 itemId 查询时仍返回该计划自己的历史统计。
export function checkInStats(data: AppData, itemId: string = '', through: string = actualDate(data)): CheckInStats {
  const stats = new CheckInStats(); const end = through > actualDate(data) ? actualDate(data) : through;
  const target = itemId ? data.checkIns.find((item: CheckInItem): boolean => item.id === itemId) : undefined;
  if (target && target.quota > 0) return checkInQuotaStats(data, itemId, through);
  const endedIds: string[] = itemId ? [] : data.checkIns.filter((item: CheckInItem): boolean => !!item.endedDate)
    .map((item: CheckInItem): string => item.id);
  const items = data.checkIns.filter((item: CheckInItem): boolean => itemId ? item.id === itemId : !item.endedDate);
  const quotaItems = items.filter((item: CheckInItem): boolean => item.quota > 0);
  const fixedItems = items.filter((item: CheckInItem): boolean => item.quota === 0);
  const quotaIds = quotaItems.map((item: CheckInItem): string => item.id);
  const records = data.checkInRecords.filter((record: CheckInRecord): boolean =>
    (itemId ? record.itemId === itemId : !endedIds.includes(record.itemId)) && !quotaIds.includes(record.itemId) && record.key <= end);
  const dates: string[] = fixedItems.map((item: CheckInItem): string => item.startDate).concat(records.map((record: CheckInRecord): string => record.key)).filter((key: string): boolean => validDate(key));
  fixedItems.forEach((item: CheckInItem): void => item.schedules.forEach((schedule: CheckInSchedule): void => { if (validDate(schedule.startDate)) dates.push(schedule.startDate); }));
  if (!validDate(end)) return stats;
  // 先索引周期，避免多年历史的每一天都扫描全部记录。
  const byPeriod = new Map<string, CheckInRecord>(); const orphanByDate = new Map<string, CheckInRecord[]>();
  const itemIds: string[] = fixedItems.map((item: CheckInItem): string => item.id);
  records.forEach((record: CheckInRecord): void => {
    byPeriod.set(record.itemId + '\u0000' + record.key, record);
    if (!itemIds.includes(record.itemId)) {
      const list = orphanByDate.get(record.key) || []; list.push(record); orphanByDate.set(record.key, list);
    }
  });
  let streak = 0; let lastComplete = 0;
  if (dates.length > 0) {
    dates.sort();
    for (let key = dates[0]; key <= end; key = nextDay(key)) {
      let expected = 0; let completed = 0;
      fixedItems.forEach((item: CheckInItem): void => {
        const record = byPeriod.get(item.id + '\u0000' + key);
        if ((record && visibleRecord(item, record)) || isCheckInDate(item, key)) { expected++; if (record?.status === 'completed') completed++; }
      });
      (orphanByDate.get(key) || []).forEach((record: CheckInRecord): void => { expected++; if (record.status === 'completed') completed++; });
      stats.total += expected; stats.completed += completed;
      if (expected === 0) continue;
      if (completed === expected) { streak++; lastComplete = streak; stats.longestStreak = Math.max(stats.longestStreak, streak); }
      else if (key !== actualDate(data)) { streak = 0; lastComplete = 0; }
    }
  }
  quotaItems.forEach((item: CheckInItem): void => {
    const quota = checkInQuotaStats(data, item.id, end);
    stats.total += quota.total; stats.completed += quota.completed;
  });
  stats.currentStreak = lastComplete;
  stats.rate = stats.total > 0 ? Math.min(100, Math.round(stats.completed * 1000 / stats.total) / 10) : 0;
  return stats;
}