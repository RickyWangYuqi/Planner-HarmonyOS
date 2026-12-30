import { RectShape } from '@kit.ArkUI';
import { SheetScrollFrame } from './SheetScrollFrame';
import { AppAction, AppData } from '../model/PlanerModel';
import { CheckInItem, CheckInRecord, CheckInEntry, CheckInQuotaStatus, CheckInQuotaWindow } from '../model/CheckInModel';
import { isCheckInDate, previewCheckInRecord, withdrawnCheckIn, quotaStatus, quotaTodayCount, checkInQuotaTimeline } from '../model/CheckInEngine';
import { realDateOf, fromKey, todayKey } from '../model/PlanerEngine';
import { DraftGuard } from './DraftGuard';
import { Palette } from '../theme/Theme';
import { Materials, Motion, ButtonFeedback } from '../theme/Appearance';
import { HistoryBackButton } from './HistoryBackButton';
import { IconButton } from './IconButton';
import { MaterialSection, EditorMaterialRefresh } from './MaterialSection';
import { CheckInAction, CheckInInk } from './CheckInAction';
import { ToggleGuard } from './ToggleGuard';
import { PlanerIcon } from './PlanerIcon';

// 在原补卡日历上统一显示历史、今天、未来和次数记录，不再叠加第二个补卡页面。
@Component
export struct CheckInBackfill {
  @Prop @Watch('dataChanged') data: AppData = new AppData();
  @Prop @Watch('identityChanged') itemId: string = '';
  @Prop @Watch('identityChanged') initialDate: string = '';
  @Prop nextDate: string = '';
  @Prop palette: Palette = new Palette();
  @Prop missedDates: string[] = [];
  @Prop saveError: string = '';
  onRetrySave: () => void = () => {};
  onClose: () => void = () => {};
  onRecord: (action: AppAction, message: string) => string = (_action: AppAction, _message: string): string => '';
  private visible: boolean = false;
  private recordGuard: ToggleGuard = new ToggleGuard();
  private selectionRevision: number = 0;
  @State private editing: boolean = false;
  @State private quota: CheckInQuotaStatus = new CheckInQuotaStatus();
  @State private windows: CheckInQuotaWindow[] = [];
  scroller: Scroller = new Scroller();
  draftGuard: DraftGuard | undefined = undefined;
  private stopWatching: (() => void) | undefined = undefined;
  private drafts: Map<string, string> = new Map<string, string>();
  onBack: () => void = (): void => {};
  onTimelineReturn: (restore: (() => void) | undefined) => void = () => {};
  @State private previewingNext: boolean = false;
  @State private agendaKey: string = '';
  @State private returnedKey: string = '';
  @State private agendaLift: number = 0;
  private highlightTimer: number = -1;
  onComplete: (key: string, name: string) => string = (_key: string, _name: string): string => '';
  onAdvance: (key: string) => string = (_key: string): string => '';
  onInputFocus: (id: string) => void = (_id: string): void => {};
  onInputBlur: (id: string) => void = (_id: string): void => {};
  onViewportChange: () => void = (): void => {};
  @State private year: number = new Date().getFullYear();
  @State private month: number = new Date().getMonth();
  @State private selectedDate: string = '';
  @State private draftName: string = '';
  @State private error: string = '';
  @State private submitting: boolean = false;
  @State private pressedButton: string = '';
  @State private monthRecords: CheckInRecord[] = [];
  @State private hasMonthDates: boolean = false;
  @State private selectedProjection: CheckInRecord | undefined = undefined;
  private readonly week: string[] = ['一', '二', '三', '四', '五', '六', '日'];
  private readonly rows: number[] = [0, 1, 2, 3, 4, 5];
  private readonly columns: number[] = [0, 1, 2, 3, 4, 5, 6];

  aboutToAppear(): void {
    this.visible = true;
    this.identityChanged();
    this.stopWatching = this.draftGuard?.watch((): boolean => {
      this.rememberDraft();
      return this.drafts.size > 0;
    });
  }
  aboutToDisappear(): void {
    this.visible = false; this.selectionRevision++;
    this.clearTimelineReturn();
    this.clearHighlight();
    this.stopWatching?.(); this.drafts.clear(); this.pressedButton = '';
  }

  private today(): string { return realDateOf(this.data) || todayKey(); }
  private item(): CheckInItem | undefined {
    return this.data.checkIns.find((item: CheckInItem): boolean => item.id === this.itemId);
  }
  private validDate(key: string): boolean {
    if (!/^\d{4}-\d{2}-\d{2}$/.test(key)) return false;
    const date = fromKey(key);
    return Number.isFinite(date.getTime()) && date.getFullYear().toString().padStart(4, '0') + '-' +
      (date.getMonth() + 1).toString().padStart(2, '0') + '-' + date.getDate().toString().padStart(2, '0') === key;
  }
  private monthKey(): string { return this.year.toString().padStart(4, '0') + '-' + (this.month + 1).toString().padStart(2, '0'); }
  private monthTitle(): string { return this.year + '年' + (this.month + 1) + '月'; }
  private canReturnToday(): boolean { return !!this.selectedDate && this.selectedDate !== this.today(); }

  private identityChanged(): void {
    this.selectionRevision++;
    this.clearTimelineReturn();
    this.clearHighlight();
    this.agendaLift = 0;
    this.drafts.clear();
    const key = this.validDate(this.initialDate) ? this.initialDate : this.today();
    const date = fromKey(key);
    this.year = date.getFullYear(); this.month = date.getMonth();
    this.selectedDate = ''; this.draftName = ''; this.error = ''; this.editing = false;
    this.dataChanged();
    this.selectDate(key, false);
  }

  private dataChanged(): void {
    const plan = this.item();
    this.quota = plan?.quota ? quotaStatus(this.data, plan) : new CheckInQuotaStatus();
    this.windows = plan?.quota ? checkInQuotaTimeline(this.data, plan.id, Number.MAX_SAFE_INTEGER) : [];
    this.refreshMonth();
  }

  private refreshMonth(): void {
    const wasComplete = this.monthRecords.some(r => r.key === this.selectedDate && r.status === 'completed');
    const prefix = this.monthKey() + '-';
    this.monthRecords = this.data.checkInRecords.filter((record: CheckInRecord): boolean =>
      record.itemId === this.itemId && record.key.startsWith(prefix));
    const count = new Date(this.year, this.month + 1, 0).getDate();
    let available = false;
    for (let day = 1; day <= count; day++) {
      const state = this.dateState(prefix + day.toString().padStart(2, '0'));
      if (state === 'unfinished' || state === 'future') { available = true; break; }
    }
    this.hasMonthDates = available;
    this.refreshProjection();
    if (wasComplete && !this.editing && this.canEditSelected() && !this.drafts.has(this.selectedDate)) {
      this.draftName = this.recordFor(this.selectedDate)?.name || '';
    }
  }

  private refreshProjection(): void {
    this.selectedProjection = !this.isQuota() && this.selectedDate > this.today() ?
      previewCheckInRecord(this.data, this.itemId, this.selectedDate) : undefined;
  }

  private projectionFor(key: string): CheckInRecord | undefined {
    return key === this.selectedDate ? this.selectedProjection : previewCheckInRecord(this.data, this.itemId, key);
  }

  private recordFor(key: string): CheckInRecord | undefined {
    const record = key.startsWith(this.monthKey() + '-') ?
      this.monthRecords.find((value: CheckInRecord): boolean => value.key === key) :
      this.data.checkInRecords.find((value: CheckInRecord): boolean => value.itemId === this.itemId && value.key === key);
    const item = this.item();
    return record && item && withdrawnCheckIn(item, record) ? undefined : record;
  }

  private day(index: number, calendarMonth: string): number {
    const first = fromKey(calendarMonth + '-01');
    const offset = (first.getDay() + 6) % 7;
    const day = index - offset + 1;
    const count = new Date(first.getFullYear(), first.getMonth() + 1, 0).getDate();
    return day > 0 && day <= count ? day : 0;
  }
  private dateKey(index: number, calendarMonth: string): string {
    return calendarMonth + '-' + this.day(index, calendarMonth).toString().padStart(2, '0');
  }
  private visibleRows(calendarMonth: string): number[] {
    const first = fromKey(calendarMonth + '-01');
    const offset = (first.getDay() + 6) % 7;
    const count = new Date(first.getFullYear(), first.getMonth() + 1, 0).getDate();
    return this.rows.slice(0, Math.ceil((offset + count) / 7));
  }

  // 日历按选中的日期显示内容。计划暂停和恢复只在详情页操作。
  private isQuota(): boolean { return (this.item()?.quota || 0) > 0; }

  private isPaused(key: string): boolean {
    const item = this.item();
    return !!item && ((item.paused && key >= this.today()) ||
      item.pauses.some(p => p.from <= key && (!p.to || key < p.to)));
  }

  private historicalCount(key: string): boolean {
    const r = this.recordFor(key);
    return !!r && r.count > 0 && !r.fixedSnapshot;
  }

  private dateState(key: string): string {
    const record = this.recordFor(key);
    if (record?.count && (this.isQuota() || !record.fixedSnapshot)) return 'count';
    if (record?.status === 'completed') return record.advanced ? 'advanced' : (record.backfilled ? 'backfilled' : 'completed');
    const item = this.item();
    if (!item) return 'off';
    if (this.isPaused(key) && !record?.reopened) return 'paused';
    if (item.quota) return key === this.today() && this.quota.active ? 'quota' : 'off';
    if (!record && !isCheckInDate(item, key)) return 'off';
    if (key > this.today()) return 'future';
    if (key === this.today()) return 'today';
    return 'unfinished';
  }

  private statusText(key: string): string {
    const state = this.dateState(key);
    if (state === 'count') return this.dayTotal(this.recordFor(key)) + ' 次';
    if (state === 'quota') return this.quota.met ? '已达标' : '今日可记录';
    if (state === 'paused') return '已暂停';
    if (state === 'advanced') return '已提前打卡';
    if (state === 'completed') return '已完成';
    if (state === 'backfilled') return '已补卡';
    if (state === 'unfinished') return '可补卡';
    if (state === 'today') return this.recordFor(key)?.status === 'pending' ? '待确认内容' : '待打卡';
    if (state === 'future') return '可提前';
    if (key < (this.item()?.startDate || '')) return '尚未开始';
    return this.isQuota() ? '无记录' : '休息日';
  }

  private statusColor(key: string): string {
    const state = this.dateState(key);
    if (state === 'completed' || state === 'advanced' || state === 'backfilled' || state === 'count') return CheckInInk.completed(this.palette);
    if (state === 'unfinished') return CheckInInk.missed(this.palette);
    if (state === 'today' || state === 'future' || state === 'quota') return this.palette.accentStrong;
    return this.palette.textSoft;
  }

  private mark(key: string): string {
    const state = this.dateState(key);
    if (state === 'completed' || state === 'advanced' || state === 'backfilled') return 'done';
    if (state === 'unfinished') return 'miss';
    if (state === 'today' || state === 'future' || state === 'quota') return 'planned';
    if (state === 'paused' && key === this.today()) return 'paused';
    return state === 'count' ? 'count' : '';
  }

  private completedRows(): CheckInRecord[] {
    const today = this.today();
    return this.monthRecords.filter(record => record.key <= today &&
      (record.status === 'completed' || record.count > 0)).sort((a, b) => b.key.localeCompare(a.key));
  }

  private hasFixedCompletion(record: CheckInRecord | undefined): boolean {
    // 纯次数记录的 completed 描述当天已打卡，不额外计一次。
    return !!record && record.status === 'completed' && (!record.count || record.fixedSnapshot);
  }

  private dayTotal(record: CheckInRecord | undefined): number {
    return (record?.count || 0) + (this.hasFixedCompletion(record) ? 1 : 0);
  }

  private monthTotal(): number {
    return this.completedRows().reduce((sum: number, record: CheckInRecord): number => sum + this.dayTotal(record), 0);
  }

  private agendaTitle(): string {
    const month = this.monthKey().slice(0, 4) === this.today().slice(0, 4) ? (this.month + 1) + '月' : this.monthTitle();
    const total = this.monthTotal();
    return month + (total ? '已打卡 ' + total + ' 次' : '暂无打卡记录');
  }

  private nextMissed(): string {
    const all = this.missedDates;
    const at = all.indexOf(this.selectedDate);
    if (at === 0 && all.length === 1) return '';
    return all[at > 0 ? at - 1 : all.length - 1] || '';
  }

  private changeMonth(year: number, month: number): void {
    if (year < 100 || year > 9999 || (year === this.year && month === this.month)) return;
    this.clearTimelineReturn();
    this.agendaLift = 0;
    this.rememberDraft();
    this.onInputBlur('checkin-timeline-name');
    this.animateLayout((): void => {
      this.selectedDate = ''; this.draftName = ''; this.error = ''; this.editing = false;
      this.year = year; this.month = month;
      this.refreshMonth();
      const prefix = this.monthKey() + '-';
      // 翻月仅预览。优先今天、首个有内容的日期或月初，绝不将另一日期的草稿作为提交目标。
      if (this.today().startsWith(prefix)) this.selectDate(this.today(), false);
      else {
        const count = new Date(this.year, this.month + 1, 0).getDate();
        let key = prefix + '01';
        for (let i = 1; i <= count; i++) {
          const candidate = prefix + i.toString().padStart(2, '0');
          if (this.mark(candidate)) { key = candidate; break; }
        }
        this.selectDate(key, false);
      }
    });
  }

  private chooseMonth(): void {
    this.getUIContext().showDatePickerDialog({
      mode: DatePickerMode.YEAR_AND_MONTH, selected: new Date(this.year, this.month, 1, 12),
      start: new Date(1900, 0, 1), end: new Date(2100, 11, 31),
      onDateAccept: (date: Date) => {
        if (this.visible) this.changeMonth(date.getFullYear(), date.getMonth());
      }
    });
  }

  private jumpTo(key: string, returnOffset: number = -1): void {
    if (!this.validDate(key)) return;
    this.clearTimelineReturn();
    if (key.startsWith(this.monthKey() + '-')) { this.selectDate(key); return; }
    this.agendaLift = 0;
    this.rememberDraft();
    const date = fromKey(key);
    this.animateLayout(() => {
      this.selectedDate = '';
      this.year = date.getFullYear(); this.month = date.getMonth();
      this.refreshMonth();
      this.selectDate(key, false);
    }, returnOffset);
  }

  private focusSelection(): void {
    if (!this.visible) return;
    const ui = this.getUIContext();
    const viewport = ui.getFrameNodeById('checkin-timeline-list');
    const header = ui.getFrameNodeById('checkin-timeline-list-header');
    const section = ui.getFrameNodeById('checkin-date-result');
    if (!section?.isAttached() || !viewport?.isAttached()) return;
    const top = viewport.getPositionToWindowWithTransform().y;
    const start = header?.isAttached() ? header.getPositionToWindowWithTransform().y + ui.px2vp(header.getMeasuredSize().height) + 8 : top + 8;
    const end = top + ui.px2vp(viewport.getMeasuredSize().height) - 12;
    const y = section.getPositionToWindowWithTransform().y;
    const h = ui.px2vp(section.getMeasuredSize().height);
    if (h <= 0 || end <= start) return;
    // 从记录回看时尽量同时露出日历和日期卡片。超长的次数明细从顶部开始读。
    const delta = this.agendaKey && h <= end - start ? y + h - end :
      (y < start || h > end - start ? y - start : Math.max(0, y + h - end));
    const offset = this.scroller.offset();
    if (offset && Number.isFinite(offset.yOffset) && Math.abs(delta) > 1) {
      this.scroller.scrollTo({ xOffset: 0, yOffset: Math.max(0, offset.yOffset + delta),
        animation: { duration: 230, curve: Curve.EaseOut } });
    }
  }

  private selectionError(key: string): string {
    if (!this.validDate(key)) return '请选择一个有效日期';
    if (!this.item()) return '这个打卡计划已不存在';
    const record = this.recordFor(key);
    if (this.isQuota() || (record?.count && !record.fixedSnapshot)) return '次数记录无法补卡或提前打卡';
    if (record?.status === 'completed') {
      if (record.advanced) return '这一天已提前打卡，无需重复打卡';
      return record.backfilled ? '这一天已补卡，无需重复补卡' : '这一天已完成，无需重复补卡';
    }
    if (!record && !isCheckInDate(this.item() as CheckInItem, key)) return '这一天不在打卡周期内，暂停期间也无需补卡';
    if (key > this.today()) {
      const projection = this.projectionFor(key);
      if (!projection || projection.status !== 'ready' || !projection.name.trim()) return '无法生成当日内容，请调整计划后再提前打卡';
      return '';
    }
    if (key === this.today()) return '今天的记录无需补卡';
    return '';
  }

  private animateLayout(change: () => void, returnOffset: number = -1, rowKey: string = '', rowGap?: number): void {
    const animation = Motion.quick();
    const revision = ++this.selectionRevision;
    animation.onFinish = (): void => {
      if (!this.visible || revision !== this.selectionRevision) return;
      this.viewportChanged();
      if (returnOffset >= 0) {
        // 撤销、草稿和字号变化都可能改变上方卡片的高度。优先恢复原行位置，行已消失则沿用旧偏移。
        const gap = rowKey ? this.agendaRowGap(rowKey) : undefined;
        const offset = gap !== undefined && rowGap !== undefined ?
          (this.scroller.offset()?.yOffset || 0) + gap - rowGap : returnOffset;
        this.scroller.scrollTo({ xOffset: 0, yOffset: Math.max(0, offset), animation: { duration: 230, curve: Curve.EaseOut } });
        if (rowKey && this.completedRows().some(r => r.key === rowKey)) this.highlightRow(rowKey);
      } else this.focusSelection();
    };
    this.getUIContext().animateTo(animation, change);
    EditorMaterialRefresh.request(this.getUIContext());
  }

  private viewportChanged(): void {
    this.onViewportChange();
    this.syncAgendaHeader();
    EditorMaterialRefresh.request(this.getUIContext());
  }

  private syncAgendaHeader(): void {
    if (!this.visible) return;
    const ui = this.getUIContext();
    const list = ui.getFrameNodeById('checkin-agenda');
    const header = ui.getFrameNodeById('checkin-timeline-list-header');
    const title = ui.getFrameNodeById('checkin-agenda-title');
    if (!list?.isAttached() || !header?.isAttached() || !title?.isAttached()) return;
    // 只平移这一份标题。以未平移的卡片量位置，不增加嵌套滚动或重复的读屏节点。
    const top = header.getPositionToWindowWithTransform().y + ui.px2vp(header.getMeasuredSize().height);
    const max = ui.px2vp(list.getMeasuredSize().height - title.getMeasuredSize().height);
    const lift = Math.max(0, Math.min(max, top - list.getPositionToWindowWithTransform().y));
    if (Math.abs(this.agendaLift - lift) > 0.25) this.agendaLift = lift;
  }

  private agendaRowGap(key: string): number | undefined {
    const ui = this.getUIContext();
    const row = ui.getFrameNodeById('checkin-agenda-' + key);
    const header = ui.getFrameNodeById('checkin-timeline-list-header');
    if (!row?.isAttached() || !header?.isAttached()) return undefined;
    return row.getPositionToWindowWithTransform().y - header.getPositionToWindowWithTransform().y -
      ui.px2vp(header.getMeasuredSize().height);
  }

  private clearHighlight(): void {
    if (this.highlightTimer !== -1) clearTimeout(this.highlightTimer);
    this.highlightTimer = -1;
    this.returnedKey = '';
  }

  private highlightRow(key: string): void {
    this.clearHighlight();
    this.returnedKey = key;
    this.highlightTimer = setTimeout((): void => {
      this.highlightTimer = -1;
      if (this.visible && this.returnedKey === key) {
        this.getUIContext().animateTo(Motion.quick(), () => { this.returnedKey = ''; });
      }
    }, 1500);
  }

  private moveMonth(offset: number): void {
    const date = new Date(this.year, this.month + offset, 1, 12);
    this.changeMonth(date.getFullYear(), date.getMonth());
  }

  private canShowNextDate(): boolean {
    return !this.isQuota() && !this.hasMonthDates && !this.item()?.paused && this.validDate(this.nextDate) &&
      this.nextDate > this.today() && !this.nextDate.startsWith(this.monthKey() + '-') && !this.selectionError(this.nextDate);
  }

  private clearTimelineReturn(): void {
    if (!this.previewingNext && !this.agendaKey) return;
    this.previewingNext = false;
    this.agendaKey = '';
    this.onTimelineReturn(undefined);
  }

  private showAgendaRecord(key: string): void {
    if (!this.visible || !this.validDate(key) || !this.completedRows().some(r => r.key === key)) return;
    const origin = this.selectedDate;
    const offset = Math.max(0, this.scroller.offset()?.yOffset || 0);
    const gap = this.agendaRowGap(key);
    this.clearTimelineReturn();
    this.animateLayout(() => {
      this.agendaKey = key;
      this.selectDate(key, false);
    });
    this.onTimelineReturn((): void => {
      if (!this.visible || this.agendaKey !== key) return;
      this.clearTimelineReturn();
      this.animateLayout(() => { this.selectDate(origin, false); }, offset, key, gap);
    });
  }

  private showNextDate(): void {
    this.pressedButton = '';
    if (!this.canShowNextDate()) return;
    // 与月记录共用单个返回点，普通翻月、选日不累积返回层级。
    const origin = this.selectedDate;
    const offset = this.scroller.offset()?.yOffset || 0;
    this.jumpTo(this.nextDate);
    this.previewingNext = true;
    this.onTimelineReturn((): void => {
      if (this.visible && this.previewingNext) this.jumpTo(origin, Math.max(0, offset));
    });
  }

  private needsConfirmation(): boolean {
    return !this.isQuota() && !this.item()?.paused && this.selectedDate === this.today() &&
      this.recordFor(this.selectedDate)?.status === 'pending';
  }

  // 同一张日历可来回查看多个日期，分别保留尚未提交的内容。
  private rememberDraft(): void {
    if (!this.canEditSelected() && !this.needsConfirmation()) return;
    const original = this.recordFor(this.selectedDate)?.name || '';
    if (this.draftName.trim() === original.trim()) this.drafts.delete(this.selectedDate);
    else this.drafts.set(this.selectedDate, this.draftName);
  }

  private selectDate(key: string, animated: boolean = true): void {
    if (!this.validDate(key)) return;
    if (animated) this.clearTimelineReturn();
    this.clearHighlight();
    this.rememberDraft();
    const select = (): void => {
      this.selectedDate = key; this.refreshProjection();
      this.error = ''; this.editing = false;
      const record = this.recordFor(key);
      this.draftName = this.canEditSelected() || this.needsConfirmation() ?
        (this.drafts.get(key) ?? record?.name ?? '') : '';
      this.editing = this.drafts.has(key);
      if (this.dateState(key) === 'future') this.error = this.selectionError(key);
    };
    if (animated) this.animateLayout(select); else select();
    this.onInputBlur('checkin-timeline-name');
  }

  private selectedName(): string {
    const key = this.selectedDate;
    if (!key) return '选择日期查看打卡记录';
    const record = this.recordFor(key);
    if (record) return record.name || '未填写打卡内容';
    if (this.isPaused(key)) return key === this.today() ? '暂停中，今天无需打卡' : '暂停期间无需打卡';
    if (key < (this.item()?.startDate || '')) return '计划将于 ' + this.item()?.startDate + ' 开始';
    if (this.isQuota()) return key > this.today() ? '按次数打卡，不指定日期' : '这一天没有打卡记录';
    if (this.dateState(key) === 'off') return '这一天没有安排打卡';
    if (key > this.today()) return this.selectedProjection?.name || '当日内容无法生成';
    return '尚未生成打卡项';
  }

  private canEditSelected(): boolean {
    return !!this.selectedDate && this.selectedDate < this.today() && !this.isQuota() && !this.selectionError(this.selectedDate);
  }

  private showInput(): boolean {
    return this.needsConfirmation() || (this.canEditSelected() && (this.editing || !this.recordFor(this.selectedDate)?.name));
  }

  private submitLabel(): string {
    if (this.selectedDate > this.today()) return '提前打卡';
    return this.showInput() ? '确认补卡' : '补卡';
  }

  private canSubmitSelected(): boolean {
    if (this.submitting || this.isQuota() || !this.selectedDate || this.selectionError(this.selectedDate)) return false;
    return this.selectedDate > this.today() || (this.canEditSelected() && this.draftName.trim().length > 0);
  }

  private submit(): void {
    if (this.submitting || this.isQuota()) return;
    const key = this.selectedDate;
    this.error = this.selectionError(key);
    if (this.error) return;
    const advance = key > this.today();
    const name = this.draftName.trim();
    if (!advance && !name) { this.error = '请输入当日实际完成的内容'; return; }
    this.submitting = true;
    try {
      const message = advance ? this.onAdvance(key) : this.onComplete(key, name);
      if (message) { this.error = message; return; }
      this.clearSubmittedDraft(key);
    } catch (_) {
      this.error = advance ? '提前打卡未完成，请重试' : '补卡未完成，请重试';
    } finally {
      this.submitting = false;
    }
  }

  private clearSubmittedDraft(key: string): void {
    this.drafts.delete(key);
    this.draftName = ''; this.editing = false; this.error = '';
    this.onInputBlur('checkin-timeline-name');
    this.dataChanged();
  }

  private canUndo(): boolean {
    const record = this.recordFor(this.selectedDate);
    if (this.isQuota() || record?.status !== 'completed' || this.historicalCount(this.selectedDate)) return false;
    return this.selectedDate <= this.today() || record.advanced;
  }

  private canComplete(): boolean {
    return !this.isQuota() && !this.item()?.paused && this.selectedDate === this.today() &&
      this.dateState(this.selectedDate) === 'today' && this.recordFor(this.selectedDate)?.status === 'ready';
  }

  private quotaAllowed(remove: boolean): boolean {
    const plan = this.item();
    if (!plan || !plan.quota || plan.paused || plan.endedDate || plan.deleted || this.selectedDate !== this.today()) return false;
    return remove ? quotaTodayCount(this.data, plan, this.today()) > 0 :
      this.quota.active && !this.quota.paused && this.quota.remaining > 0;
  }

  // 每个回调验证原本的动作。数据已刷新或跨日时不能把一次过期的点击解释成相反操作。
  private changeRecord(type: string): void {
    if (this.submitting || !this.item() || !this.selectedDate) return;
    const action = new AppAction(type);
    action.key = this.selectedDate; action.id = this.itemId;
    let message = '';
    if (type === 'CHECKIN_UNDO' && this.canUndo()) message = '已撤销本次打卡';
    else if (type === 'CHECKIN_COMPLETE' && this.canComplete()) message = '已完成本次打卡';
    else if (type === 'CHECKIN_QUOTA_ADD' && this.quotaAllowed(false)) message = '';
    else if (type === 'CHECKIN_QUOTA_REMOVE' && this.quotaAllowed(true)) message = '已撤销今天最近一次打卡';
    else if (type === 'CHECKIN_GENERATE' && this.needsConfirmation()) {
      action.text = this.draftName.trim();
      if (!action.text) { this.error = '请输入本期名称'; return; }
      message = '已确认内容并生成本期日程';
    } else return;
    this.submitting = true;
    try {
      this.error = this.onRecord(action, message);
      if (this.error) return;
      this.clearSubmittedDraft(action.key);
      // 同步回传时记录已变为可补卡；异步回传由 refreshMonth 在完成态消失时回填。
      // 这里重新选日会把刚清空的输入误记为用户主动删除历史名称。
      if (type === 'CHECKIN_UNDO' && this.canEditSelected()) this.draftName = this.recordFor(action.key)?.name || '';
    } catch (_) {
      this.error = '未能更新这一天的记录，请重试';
    } finally {
      this.submitting = false;
    }
  }

  private selectedWindow(): CheckInQuotaWindow | undefined {
    return this.windows.find(w => w.start <= this.selectedDate && w.end >= this.selectedDate);
  }

  private windowDescription(): string {
    const plan = this.item();
    if (!plan || !plan.quota) return '';
    const w = this.selectedWindow();
    if (w) {
      const title = plan.frequency === 'weekly' ? w.start.slice(5) + ' 至 ' + w.end.slice(5) : Number(w.start.slice(5, 7)) + ' 月';
      const status = w.met ? '已达标' : (w.end < this.today() ? '未达标' : '进行中');
      return title + ' · ' + w.completed + ' / ' + w.target + ' 次' + (w.debtIn ? '（含顺延 ' + w.debtIn + ' 次）' : '') +
        ' · ' + (w.paused || (plan.paused && w.end >= this.today()) ? '已暂停' : status);
    }
    return this.selectedDate >= plan.startDate && this.selectedDate > this.today() && !plan.paused ?
      (plan.frequency === 'weekly' ? '每周' : '每月') + '基础目标 ' + plan.quota + ' 次' : '';
  }

  private dateTitle(key: string, compact: boolean = false): string {
    if (!key) return '';
    return (compact ? '' : Number(key.slice(5, 7)) + '月') + Number(key.slice(8)) + '日  ' +
      (key === this.today() ? '今天' : '周' + '日一二三四五六'.charAt(fromKey(key).getDay()));
  }

  private stamp(iso: string, key: string): string {
    if (!iso) return '';
    const date = new Date(iso);
    if (!Number.isFinite(date.getTime())) return '';
    const month = (date.getMonth() + 1).toString().padStart(2, '0');
    const day = date.getDate().toString().padStart(2, '0');
    const actual = date.getFullYear() + '-' + month + '-' + day;
    return (actual !== key ? actual + ' ' : '') + date.getHours().toString().padStart(2, '0') + ':' +
      date.getMinutes().toString().padStart(2, '0');
  }

  private agendaStatus(record: CheckInRecord): string {
    if (record.count) return this.dayTotal(record) + ' 次';
    return record.advanced ? '提前打卡' : (record.backfilled ? '补卡' : '完成');
  }

  private agendaSubtitle(record: CheckInRecord): string {
    // 同日切换到按次数后，旧名称只属于原固定打卡，不能代表整行。
    if (record.count && this.hasFixedCompletion(record)) return '含原固定打卡 1 次';
    const plan = this.item();
    return record.name !== plan?.name || plan?.autoIncrement ? record.name : '';
  }

  private actualDay(stamp: string, key: string): string {
    if (stamp.length <= 5) return '';
    const year = stamp.slice(0, 4) === key.slice(0, 4) ? '' : stamp.slice(0, 4) + '年';
    return year + Number(stamp.slice(5, 7)) + '月' + Number(stamp.slice(8, 10)) + '日';
  }

  private agendaDescription(record: CheckInRecord): string {
    const time = record.count ? '' : this.stamp(record.completedAt, record.key);
    const status = this.agendaStatus(record);
    const summary = record.count && this.hasFixedCompletion(record) ? status + '，' + this.agendaSubtitle(record) :
      (record.name ? record.name + '，' : '') + status;
    return record.key + '，' + summary +
      (time ? '，完成时间 ' + time : '') + (this.selectedDate === record.key ? '，已选中' : '') + '，查看当天记录';
  }

  private agendaBackLabel(): string {
    return this.completedRows().some(r => r.key === this.agendaKey) ? '返回原记录' : '返回月度记录';
  }

  @Builder private cellMark(key: string) {
    Stack() {
      if (this.mark(key) === 'done') {
        PlanerIcon({ icon: 'check', iconSize: 10, color: CheckInInk.completed(this.palette) })
      } else if (this.mark(key) === 'miss') {
        SymbolGlyph($r('sys.symbol.clock')).fontSize(13).fontColor([CheckInInk.missed(this.palette)])
      } else if (this.mark(key) === 'planned') {
        Row().width(6).height(6).borderRadius(3).backgroundColor(this.palette.accent)
      } else if (this.mark(key) === 'paused') {
        PlanerIcon({ icon: 'pause', iconSize: 11, color: this.palette.textSoft })
      } else if (this.mark(key) === 'count') {
        Text(this.dayTotal(this.recordFor(key)).toString()).fontSize(10).maxLines(1).fontColor(CheckInInk.completed(this.palette))
      }
    }.height(15).constraintSize({ minWidth: 15 }).borderRadius(8)
      .backgroundColor(this.mark(key) === 'done' || this.mark(key) === 'count' ? this.palette.successSoft : Color.Transparent)
      .accessibilityLevel('no')
  }

  @Builder private dateCell(index: number, calendarMonth: string) {
    if (this.day(index, calendarMonth) > 0) {
      Button({ type: ButtonType.Normal, stateEffect: false }) {
        Column({ space: 2 }) {
          Text(this.day(index, calendarMonth).toString()).fontSize(15).minFontSize(11).maxFontSize(15).maxLines(1)
            .fontWeight(this.dateKey(index, calendarMonth) === this.today() || this.dateKey(index, calendarMonth) === this.selectedDate ?
              FontWeight.Bold : FontWeight.Medium)
            .fontColor(this.dateKey(index, calendarMonth) === this.selectedDate || this.dateKey(index, calendarMonth) === this.today() ?
              this.palette.accentStrong : (this.mark(this.dateKey(index, calendarMonth)) ? this.palette.text : this.palette.textSoft))
          this.cellMark(this.dateKey(index, calendarMonth))
        }.width('100%').justifyContent(FlexAlign.Center)
      }.layoutWeight(1).height(46).padding(0).borderRadius(11)
        .backgroundColor(this.dateKey(index, calendarMonth) === this.selectedDate ? Materials.choiceFill(this.palette) : Color.Transparent)
        .borderWidth(1).borderColor(this.dateKey(index, calendarMonth) === this.selectedDate ? Materials.choiceBorder(this.palette) : Color.Transparent)
        .id('checkin-day-' + this.dateKey(index, calendarMonth))
        .accessibilityText(this.dateKey(index, calendarMonth) + '，' + this.statusText(this.dateKey(index, calendarMonth)) +
          (this.dateKey(index, calendarMonth) === this.selectedDate ? '，已选中' : '') +
          (this.dateKey(index, calendarMonth) === this.today() ? '，今天' : ''))
        .scale({ x: ButtonFeedback.scale(this.pressedButton, this.dateKey(index, calendarMonth)), y: ButtonFeedback.scale(this.pressedButton, this.dateKey(index, calendarMonth)) }).animation(Motion.quick())
        .onTouch((event: TouchEvent) => { this.pressedButton = ButtonFeedback.next(this.pressedButton, this.dateKey(index, calendarMonth), event.type); })
        .onDisAppear(() => { this.pressedButton = ''; })
        .onClick(() => { this.pressedButton = ''; this.selectDate(this.dateKey(index, calendarMonth)); })
    } else {
      Blank().layoutWeight(1).height(46)
    }
  }

  @Builder private monthStep(step: number) {
    Button({ type: ButtonType.Normal }) {
      PlanerIcon({ icon: step < 0 ? 'left' : 'right', iconSize: 17, color: this.palette.textSoft })
    }.id(step < 0 ? 'checkin-month-prev' : 'checkin-month-next').width(44).height(44).padding(0)
      .backgroundColor(Color.Transparent).borderRadius(12).accessibilityText(step < 0 ? '上个月' : '下个月')
      .onClick(() => this.moveMonth(step))
  }

  @Builder private calendarSection() {
    Column({ space: 5 }) {
      Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween, alignItems: ItemAlign.Center }) {
        Button({ type: ButtonType.Normal }) {
          Row({ space: 5 }) {
            PlanerIcon({ icon: 'calendar', iconSize: 16, color: this.palette.textSoft })
            Text(this.monthTitle()).fontSize(16).fontWeight(FontWeight.Bold).fontColor(this.palette.text)
          }
        }.height(44).padding({ right: 2 }).borderRadius(10).backgroundColor(Color.Transparent)
          .id('checkin-timeline-month').accessibilityText(this.monthTitle() + '，选择年月')
          .onClick(() => this.chooseMonth())
        Row() {
          // 保留入口宽度，换日或跨月回到今天时翻月键不移位。
          Button('回到今天', { type: ButtonType.Normal }).height(44).fontSize(14).fontColor(this.palette.accentStrong)
            .padding({ left: 4, right: 6 }).borderRadius(10).backgroundColor(Color.Transparent)
            .id('checkin-timeline-today').visibility(this.canReturnToday() ? Visibility.Visible : Visibility.Hidden)
            .enabled(this.canReturnToday()).accessibilityText('回到今天').onClick(() => this.jumpTo(this.today()))
          this.monthStep(-1)
          this.monthStep(1)
        }
      }.width('100%')
      Row() {
        ForEach(this.week, (day: string) => {
          Text(day).layoutWeight(1).height(22).fontSize(12).fontColor(this.palette.textSoft).textAlign(TextAlign.Center)
        }, (day: string): string => day)
      }.width('100%')
      ForEach([this.monthKey()], (calendarMonth: string) => {
        Column({ space: 1 }) {
          ForEach(this.visibleRows(calendarMonth), (row: number) => {
            Row({ space: 1 }) {
              ForEach(this.columns, (column: number) => {
                this.dateCell(row * 7 + column, calendarMonth)
              }, (column: number): string => column.toString())
            }.width('100%')
          }, (row: number): string => row.toString())
        }.width('100%').transition(Motion.reveal())
      }, (calendarMonth: string): string => calendarMonth)
      if (this.isQuota()) {
        Text('日期下方的数字为当天打卡次数').fontSize(12).fontColor(this.palette.textSoft).margin({ top: 6 })
      } else {
        Row({ space: 6 }) {
          PlanerIcon({ icon: 'check', iconSize: 13, color: CheckInInk.completed(this.palette) })
          Text('已完成').fontSize(12).fontColor(this.palette.textSoft).margin({ right: 10 })
          SymbolGlyph($r('sys.symbol.clock')).fontSize(13).fontColor([CheckInInk.missed(this.palette)])
          Text('可补卡').fontSize(12).fontColor(this.palette.textSoft).margin({ right: 10 })
          Row().width(6).height(6).borderRadius(3).backgroundColor(this.palette.accent)
          Text('计划日').fontSize(12).fontColor(this.palette.textSoft)
        }.margin({ top: 6 }).justifyContent(FlexAlign.Center)
      }
    }.width('100%').padding({ left: 10, right: 10, top: 8, bottom: 16 })
  }

  @Builder private confirmButton() {
    CheckInAction({ palette: this.palette, guard: this.recordGuard, label: this.submitLabel(), dateKey: this.selectedDate,
      buttonId: 'checkin-backfill-submit', available: this.canSubmitSelected(),
      onTap: () => { this.pressedButton = ''; this.submit(); } })
  }

  @Builder private nameSection() {
    if (this.canEditSelected() && !this.showInput()) {
      Row({ space: 4 }) {
        Text(this.selectedName()).fontSize(15).fontColor(this.palette.text).layoutWeight(1)
        PlanerIcon({ icon: 'edit', iconSize: 16, color: this.palette.textSoft })
      }.constraintSize({ minHeight: 44 }).width('100%').id('checkin-edit-snapshot')
        .accessibilityGroup(true).accessibilityText('修改当日补卡内容，' + this.selectedName())
        .onClick(() => { this.animateLayout(() => { this.editing = true; }); })
    } else {
      Text(this.selectedName()).fontSize(15).fontColor(this.palette.text).width('100%')
        .id('checkin-backfill-day-name')
    }
  }

  @Builder private dayInput() {
    TextArea({ text: this.draftName, placeholder: this.needsConfirmation() ? '填写本期名称' : '填写当天实际打卡内容' })
      .id('checkin-timeline-name').width('100%').height(78).padding(12).maxLength(120).fontSize(15)
      .fontColor(this.palette.text).placeholderColor(this.palette.textSoft)
      .backgroundColor(Materials.input(this.palette)).borderRadius(12)
      .onFocus(() => this.onInputFocus('checkin-timeline-name')).onBlur(() => this.onInputBlur('checkin-timeline-name'))
      .onChange((value: string) => { this.draftName = value; this.error = ''; })
    Row() {
      Blank().layoutWeight(1)
      if (this.needsConfirmation()) {
        CheckInAction({ palette: this.palette, guard: this.recordGuard, label: '确认内容', dateKey: this.selectedDate,
          buttonId: 'checkin-day-generate', available: !!this.draftName.trim(),
          onTap: () => this.changeRecord('CHECKIN_GENERATE') })
      } else {
        this.confirmButton()
      }
    }.width('100%')
  }

  @Builder private fixedActions() {
    if (this.canUndo()) {
      CheckInAction({ palette: this.palette, guard: this.recordGuard, label: '撤销打卡', icon: 'restore', dateKey: this.selectedDate,
        buttonId: 'checkin-day-undo', quiet: true, onTap: () => this.changeRecord('CHECKIN_UNDO') })
    } else if (this.canComplete()) {
      CheckInAction({ palette: this.palette, guard: this.recordGuard, label: '打卡', dateKey: this.selectedDate,
        buttonId: 'checkin-day-complete', onTap: () => this.changeRecord('CHECKIN_COMPLETE') })
    } else if (this.canEditSelected() || (this.dateState(this.selectedDate) === 'future' && !this.selectionError(this.selectedDate))) {
      this.confirmButton()
    }
  }

  @Builder private fixedSelection() {
    if (this.showInput()) {
      this.dayInput()
    } else {
      Row({ space: 12 }) {
        Column({ space: 6 }) {
          this.nameSection()
          if (this.recordFor(this.selectedDate)?.completedAt) {
            Text('完成于 ' + this.stamp(this.recordFor(this.selectedDate)?.completedAt || '', this.selectedDate))
              .fontSize(12).fontColor(this.palette.textSoft)
          } else if (this.recordFor(this.selectedDate)?.status === 'ready' && this.recordFor(this.selectedDate)?.progress !== null) {
            Text('进度 ' + this.recordFor(this.selectedDate)?.progress + '%').fontSize(13).fontColor(this.palette.accentStrong)
          }
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        this.fixedActions()
      }.width('100%')
      if (this.selectedDate > this.today() && this.recordFor(this.selectedDate)?.advanced) {
        Text('到计划日后计入累计完成').fontSize(12).fontColor(this.palette.textSoft).width('100%')
      }
    }
  }

  @Builder private entryDetails() {
    if (this.recordFor(this.selectedDate)?.entries?.length) {
      ForEach(this.recordFor(this.selectedDate)?.entries || [], (entry: CheckInEntry, index: number) => {
        Row({ space: 8 }) {
          Text(entry.name).fontSize(14).fontColor(this.palette.text).layoutWeight(1)
          Text(this.stamp(entry.completedAt, this.selectedDate)).fontSize(13).fontColor(this.palette.textSoft)
        }.width('100%')
      }, (entry: CheckInEntry, index: number): string => this.selectedDate + ':' + index + ':' + entry.name + ':' + entry.completedAt)
    } else if (this.recordFor(this.selectedDate)?.count) {
      Text(this.selectedName()).fontSize(14).fontColor(this.palette.text).width('100%')
    }
  }

  @Builder private quotaSelection() {
    if (this.windowDescription()) {
      Text(this.windowDescription()).fontSize(13).fontColor(this.palette.textSoft).width('100%')
    }
    if (this.recordFor(this.selectedDate)?.count) {
      this.entryDetails()
    } else if (!this.quotaAllowed(false) && !this.hasFixedCompletion(this.recordFor(this.selectedDate))) {
      this.nameSection()
    }
    if (this.hasFixedCompletion(this.recordFor(this.selectedDate))) {
      Column({ space: 4 }) {
        Text('原固定打卡 1 次 · 不计入次数目标').id('checkin-original-fixed')
          .fontSize(12).fontColor(this.palette.textSoft).width('100%')
        Row({ space: 8 }) {
          Text(this.selectedName()).fontSize(14).fontColor(this.palette.text).layoutWeight(1)
          Text(this.stamp(this.recordFor(this.selectedDate)?.completedAt || '', this.selectedDate))
            .fontSize(13).fontColor(this.palette.textSoft)
        }.width('100%')
      }.width('100%')
    }
    if (this.quotaAllowed(false) || this.quotaAllowed(true)) {
      Row({ space: 8 }) {
        if (this.quotaAllowed(true)) {
          Button('撤销一次', { type: ButtonType.Normal }).id('checkin-day-quota-minus')
            .fontSize(14).fontColor(this.palette.textSoft).height(44).padding({ left: 4, right: 4 })
            .backgroundColor(Color.Transparent).borderRadius(10).accessibilityText('撤销今天最近一次打卡')
            .onClick(() => this.changeRecord('CHECKIN_QUOTA_REMOVE'))
        } else {
          Text(this.item()?.name || '').fontSize(14).fontColor(this.palette.text).layoutWeight(1)
            .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        if (this.quotaAllowed(false)) {
          CheckInAction({ palette: this.palette, guard: this.recordGuard, label: '记录一次', icon: 'plus', dateKey: this.selectedDate,
            buttonId: 'checkin-day-quota-add', repeatable: true, onTap: () => this.changeRecord('CHECKIN_QUOTA_ADD') })
        }
      }.width('100%').justifyContent(FlexAlign.SpaceBetween)
    }
  }

  @Builder private daySection() {
    Column({ space: 10 }) {
      Row({ space: 6 }) {
        Text(this.dateTitle(this.selectedDate)).fontSize(16).fontWeight(FontWeight.Bold).fontColor(this.palette.text).layoutWeight(1)
        Text(this.statusText(this.selectedDate)).fontSize(13).fontWeight(FontWeight.Medium)
          .fontColor(this.statusColor(this.selectedDate)).id('checkin-selected-status')
      }.width('100%')
      if (this.isQuota()) {
        this.quotaSelection()
      } else if (this.historicalCount(this.selectedDate)) {
        Text('原次数计划记录').fontSize(12).fontColor(this.palette.textSoft).width('100%')
        this.entryDetails()
      } else {
        this.fixedSelection()
        if (this.recordFor(this.selectedDate)?.count) {
          Text('原次数计划 · ' + this.recordFor(this.selectedDate)?.count + ' 次').fontSize(12).fontColor(this.palette.textSoft).width('100%')
          this.entryDetails()
        }
      }
      if (this.error) {
        Text(this.error).id('checkin-backfill-error').fontSize(13).fontColor(this.palette.danger).width('100%')
      }
      if (this.agendaKey) {
        Button({ type: ButtonType.Normal }) {
          Row({ space: 5 }) {
            PlanerIcon({ icon: 'back', iconSize: 13, color: this.palette.accentStrong })
            Text(this.agendaBackLabel()).fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.palette.accentStrong)
          }
        }.id('checkin-agenda-return').height(44).padding({ left: 10, right: 10 }).borderRadius(12)
          .backgroundColor(Color.Transparent).accessibilityText(this.agendaBackLabel())
          .onClick(() => { if (this.agendaKey) this.onBack(); })
      }
    }.width('100%').padding(16).id('checkin-date-result')
  }

  @Builder private jumpSection() {
    Column() {
      if (this.nextMissed()) {
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.clock')).fontSize(16).fontColor([CheckInInk.missed(this.palette)])
          Text('还有 ' + this.missedDates.length + ' 天可补卡').fontSize(14).fontColor(this.palette.text).layoutWeight(1)
          Text(this.missedDates.includes(this.selectedDate) ? '下一个' : '去查看').fontSize(14).fontColor(this.palette.accentStrong)
          PlanerIcon({ icon: 'right', iconSize: 12, color: this.palette.accentStrong })
        }.width('100%').constraintSize({ minHeight: 52 }).id('checkin-timeline-missed').accessibilityGroup(true)
          .onClick(() => this.jumpTo(this.nextMissed()))
      }
      if (this.canShowNextDate()) {
        Row({ space: 8 }) {
          Text('下次打卡日').fontSize(14).fontColor(this.palette.text).layoutWeight(1)
          Text(this.nextDate).fontSize(14).fontColor(this.palette.accentStrong)
          PlanerIcon({ icon: 'right', iconSize: 12, color: this.palette.accentStrong })
        }.width('100%').constraintSize({ minHeight: 52 }).id('checkin-backfill-next').accessibilityGroup(true)
          .onClick(() => this.showNextDate())
      }
    }.width('100%').padding({ left: 16, right: 16 })
  }

  @Builder private agendaHeader() {
    Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween, alignItems: ItemAlign.Center }) {
      Text(this.agendaTitle()).fontSize(16).fontWeight(FontWeight.Bold).fontColor(this.palette.text)
      if (this.monthTotal() > 0) {
        Row({ space: 4 }) {
          PlanerIcon({ icon: 'calendar', iconSize: 14, color: this.palette.textSoft })
          Text('点记录查看当天').fontSize(12).fontColor(this.palette.textSoft)
        }.accessibilityLevel('no-hide-descendants')
      }
    }.id('checkin-agenda-title').width('100%').padding({ left: 16, right: 16, top: 14, bottom: 14 })
      .borderWidth({ bottom: 0.5 }).borderColor(this.agendaLift > 0 ? this.palette.border : Color.Transparent)
      // 挡住标题下方的行，保留从标题起滑时父级 Scroll 的手势。
      .translate({ y: this.agendaLift }).zIndex(1).hitTestBehavior(HitTestMode.Default)
  }

  @Builder private agendaCompletion(record: CheckInRecord, stamp: string) {
    if (record.count) {
      Text(this.agendaStatus(record)).fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.palette.text)
    } else {
      Column({ space: 4 }) {
        Row({ space: 5 }) {
          if (stamp) {
            Text(stamp.slice(-5)).fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.palette.text)
          }
          Text((stamp ? '' : '已') + this.agendaStatus(record)).fontSize(12).fontColor(this.palette.textSoft)
        }
        if (this.actualDay(stamp, record.key)) {
          Text(this.actualDay(stamp, record.key)).fontSize(12).fontColor(this.palette.textSoft)
        }
      }.alignItems(HorizontalAlign.End).constraintSize({ maxWidth: '48%' })
    }
  }

  @Builder private agendaRow(record: CheckInRecord) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 10 }) {
        Stack() {
          SymbolGlyph($r('sys.symbol.checkmark')).fontSize(14).fontWeight(FontWeight.Bold)
            .fontColor([CheckInInk.completed(this.palette)])
        }.width(23).height(23).borderRadius(12).backgroundColor(this.palette.successSoft).accessibilityLevel('no')
        Column({ space: 4 }) {
          Text(this.dateTitle(record.key, true)).fontSize(15).fontWeight(FontWeight.Medium)
            .fontColor(this.selectedDate === record.key ? this.palette.accentStrong : this.palette.text)
          if (this.agendaSubtitle(record)) {
            Text(this.agendaSubtitle(record)).fontSize(13).fontColor(this.palette.textSoft).maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        this.agendaCompletion(record, this.stamp(record.completedAt, record.key))
      }.width('100%').constraintSize({ minHeight: 52 }).padding({ left: 6, right: 6, top: 11, bottom: 11 })
    }.id('checkin-agenda-' + record.key).width('100%').padding(0).borderRadius(12)
      .backgroundColor(this.returnedKey === record.key ? Materials.choiceFill(this.palette) : Color.Transparent)
      .accessibilityText(this.agendaDescription(record)).onClick(() => this.showAgendaRecord(record.key))
  }

  @Builder private agendaSection() {
    Column() {
      this.agendaHeader()
      if (this.monthTotal() > 0) {
        Column() {
          ForEach(this.completedRows(), (record: CheckInRecord) => {
            Divider().strokeWidth(0.5).color(this.palette.border).opacity(0.75)
            this.agendaRow(record)
          }, (r: CheckInRecord): string => r.key + ':' + r.name + ':' + r.count + ':' +
            this.agendaStatus(r) + ':' + r.completedAt + ':' + r.status)
        }.width('100%').padding({ left: 10, right: 10, bottom: 6 })
          // 标题停在页头下方后，同步裁掉越过标题底边的行，避免半行日期从两层标题之间透出。
          .clipShape(new RectShape({ width: '100%', height: '100%' }).offset({ x: 0, y: this.agendaLift }))
      }
    }.id('checkin-agenda').width('100%').onAreaChange(() => this.syncAgendaHeader())
  }

  @Builder private sheetMainHeader() {
    Row({ space: 10 }) {
      HistoryBackButton({ palette: this.palette, label: this.agendaKey ? this.agendaBackLabel() :
        (this.previewingNext ? '返回原时间线' : '返回打卡详情'),
        buttonId: 'checkin-timeline-back', onBack: () => this.onBack() })
      Column({ space: 4 }) {
        Text('打卡时间线').fontSize(21).fontWeight(FontWeight.Bold).fontColor(this.palette.text).width('100%')
        Text(this.item()?.name || '打卡计划').fontSize(12).fontColor(this.palette.textSoft).width('100%')
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
      }.layoutWeight(1)
      IconButton({ icon: 'close', label: '关闭打卡详情', palette: this.palette, onTap: () => this.onClose() }).id('checkin-timeline-close')
    }.width('100%').padding({ left: 16, right: 16, top: 14, bottom: 14 })
  }

  @Builder private sheetMainScroll(topInset: () => number) {
    Scroll(this.scroller) {
      Column({ space: 14 }) {
        if (this.saveError) {
          Row({ space: 8 }) {
            Text(this.saveError).layoutWeight(1).fontSize(13).fontColor(this.palette.danger)
            Button('重试保存').height(44).fontSize(14).onClick(() => this.onRetrySave())
          }.width('100%')
        }
        MaterialSection({ palette: this.palette, viewportId: 'checkin-timeline-list', content: () => { this.calendarSection(); } })
        MaterialSection({ palette: this.palette, viewportId: 'checkin-timeline-list', content: () => { this.daySection(); } })
        if (this.nextMissed() || this.canShowNextDate()) {
          MaterialSection({ palette: this.palette, viewportId: 'checkin-timeline-list', content: () => { this.jumpSection(); } })
        }
        MaterialSection({ palette: this.palette, viewportId: 'checkin-timeline-list', content: () => { this.agendaSection(); } })
      }.width('100%').padding({ left: 16, right: 16, top: topInset() + 4, bottom: 32 }).constraintSize({ maxWidth: 680 })
    }.id('checkin-timeline-list').width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Auto)
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      .nestedScroll({ scrollForward: NestedScrollMode.SELF_ONLY, scrollBackward: NestedScrollMode.SELF_ONLY })
      .onAreaChange(() => this.viewportChanged()).onDidScroll(() => {
        this.syncAgendaHeader();
        EditorMaterialRefresh.request(this.getUIContext());
      })
  }

  build() {
    Column() {
      SheetScrollFrame({ palette: this.palette, fadeTail: 6, viewportId: 'checkin-timeline-list',
        header: () => { this.sheetMainHeader(); }, content: (topInset: () => number) => { this.sheetMainScroll(topInset); } })
        .width('100%').layoutWeight(1)
    }.width('100%').height('100%')
  }
}

