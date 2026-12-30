import { SheetScrollFrame } from './SheetScrollFrame';
import { ScrollHeaderMotion } from '../theme/ScrollHeaderMotion';
import { window, display, FrameCallback } from '@kit.ArkUI';
import { HdsNavigation, HdsNavigationTitleMode, HdsNavigationTitleBarStyle, ScrollEffectType, hdsMaterial } from '@kit.UIDesignKit';
import { AppAction, AppData } from '../model/PlanerModel';
import { CheckInItem, CheckInRecord, CheckInStats, CheckInTodayStats, CheckInQuotaStatus, CheckInQuotaWindow, CheckInEntry } from '../model/CheckInModel';
import { checkInStats, checkInTimeline, checkInFutureTimeline, previewCheckInRecord, isCheckInDate, withdrawnCheckIn, validateCheckInAction, quotaStatus, quotaTodayCount, checkInQuotaTimeline, quotaWindowStart, quotaWindowEnd } from '../model/CheckInEngine';
import { realDateOf, addDays, fromKey } from '../model/PlanerEngine';
import { Palette } from '../theme/Theme';
import { Materials, Motion, PlanerControlModifier, ButtonFeedback } from '../theme/Appearance';
import { ResponsiveLayout } from '../theme/ResponsiveLayout';
import { SheetMaterialSurface } from './SheetMaterialSurface';
import { MaterialButtonScope } from './MaterialButtonScope';
import { MaterialSection, EditorMaterialRefresh } from './MaterialSection';
import { CheckInToggleButton } from './CheckInToggleButton';
import { CheckInAction, CheckInInk } from './CheckInAction';
import { DraftGuard } from './DraftGuard';
import { CheckInEditor } from './CheckInEditor';
import { CheckInBackfill } from './CheckInBackfill';
import { CheckInFilter } from './CheckInFilter';
import { HistoryBackButton } from './HistoryBackButton';
import { IconButton } from './IconButton';
import { PlanerIcon } from './PlanerIcon';

// 布局提交后只做一次焦点测量，避免反复请求帧造成无效渲染。
class CheckInFocusFrame extends FrameCallback {
  private callback: () => void;
  constructor(callback: () => void) { super(); this.callback = callback; }
  onIdle(_time: number): void { this.callback(); }
}

@Component
export struct CheckInView {
  @State private headerMotion: ScrollHeaderMotion = new ScrollHeaderMotion();
  @StorageProp('planerSafeTop') safeTop: number = 0;
  @Prop @Watch('dataChanged') data: AppData = new AppData();
  @Prop palette: Palette = new Palette();
  @Prop windowWidth: number = 0;
  @Prop safeBottom: number = 0;
  @Prop requestedItemId: string = '';
  // 从主页某条日程进入时携带该期的 key，编辑进度只作用于这一期。
  @Prop requestedKey: string = '';
  @Prop @Watch('openRequestedItem') requestRevision: number = 0;
  @Prop saveError: string = '';
  onAction: (action: AppAction) => string = (): string => '';
  onSharePlan: (id: string) => void = () => {};
  onRetrySave: () => void = (): void => {};
  onSheetChange: (shown: boolean) => void = (): void => {};
  onRequestFinished: () => void = (): void => {};
  draftGuard: DraftGuard | undefined = undefined;
  @State @Watch('sheetChanged') private sheetShown: boolean = false;
  @State @Watch('shareSelection') private modal: string = 'detail';
  @State private modalProgress: number = 0;
  @State private modalTravel: number = 360;
  @State private navigationMoving: boolean = false;
  private modalWidth: number = 0;
  private navigationVersion: number = 0;
  @State @Watch('refreshSelectedDerived') private selectedId: string = '';
  @State private editorItem: CheckInItem = new CheckInItem();
  @State private recordKey: string = '';
  @State private draftName: string = '';
  @State private actionError: string = '';
  @State private showAll: boolean = false;
  @State private pressedButton: string = '';
  @State private listDirection: number = 1;
  @State private keyboardInset: number = 0;
  @State private todayStats: CheckInTodayStats = new CheckInTodayStats();
  @State private overallStats: CheckInStats = new CheckInStats();
  @State private selectedStats: CheckInStats = new CheckInStats();
  @State private selectedTimeline: CheckInRecord[] = [];
  @State private selectedFutureTimeline: CheckInRecord[] = [];
  @State private selectedQuota: CheckInQuotaStatus = new CheckInQuotaStatus();
  @State private selectedWindows: CheckInQuotaWindow[] = [];
  @State private lastCompletion: string = '';
  @State private listViewportWidth: number = 0;
  @State private detailTextWidth: number = 0;
  private sheetActive: boolean = false;
  @State private progressKey: string = '';
  private sheetWindow: window.Window | undefined = undefined;
  private keyboardObserverVersion: number = 0;
  private keyboardHeightPx: number = 0;
  private sheetBottomVp: number = 0;
  private sheetAreaKnown: boolean = false;
  private detailScroller: Scroller = new Scroller();
  private timelineScroller: Scroller = new Scroller();
  private returnWithinTimeline: (() => void) | undefined = undefined;
  private editorScroller: Scroller = new Scroller();
  private rangeScroller: Scroller = new Scroller();
  private overviewScroller: Scroller = new Scroller();
  private createdPlanId: string = '';
  private focusedInput: string = '';
  private focusScrollTimer: number = -1;
  private focusScrollVersion: number = 0;
  private focusFrameQueued: boolean = false;
  private revealRevision: number = 0;
  private revealingEditor: boolean = false;
  private deferredReveal: string = '';
  private keyboardLayoutVersion: number = 0;
  private keyboardSettling: boolean = false;
  @State private editorOptionsOpen: boolean = false;
  private keyboardListener: (height: number) => void = (height: number): void => {
    if (!this.sheetActive) return;
    this.keyboardHeightPx = Math.max(0, height);
    this.updateKeyboardInset();
  };

  aboutToAppear(): void { this.dataChanged(); if (this.requestedItemId) this.openRequestedItem(); }
  aboutToDisappear(): void { this.cancelNavigation(); this.stopKeyboardObserver(); this.onSheetChange(false); this.onSharePlan(''); }
  private shareSelection(): void {
    this.onSharePlan(this.sheetShown && this.modal === 'detail' ? this.selectedId : '');
  }
  private sheetChanged(): void {
    this.shareSelection();
    this.pressedButton = '';
    if (!this.sheetShown) this.cancelNavigation();
    this.onSheetChange(this.sheetShown);
  }
  private today(): string { return realDateOf(this.data); }

  private dataChanged(): void {
    const summary = new CheckInTodayStats();
    this.todayItems().forEach((item: CheckInItem): void => {
      if (item.quota > 0) {
        summary.quotaPlans++;
        summary.quotaEntries += this.quotaToday(item);
      } else {
        summary.fixedDue++;
        if (this.completedToday(item)) summary.fixedDone++;
      }
    });
    this.todayStats = summary;
    this.overallStats = checkInStats(this.data);
    this.refreshSelectedDerived();
  }

  private refreshSelectedDerived(): void {
    this.shareSelection();
    this.selectedStats = this.selectedId ? checkInStats(this.data, this.selectedId) : new CheckInStats();
    this.selectedTimeline = this.selectedId ? checkInTimeline(this.data, this.selectedId, 4) : [];
    this.selectedFutureTimeline = this.selectedId ? checkInFutureTimeline(this.data, this.selectedId, 3) : [];
    const plan = this.selected();
    this.selectedQuota = plan.quota > 0 ? quotaStatus(this.data, plan) : new CheckInQuotaStatus();
    this.selectedWindows = plan.quota > 0 ? checkInQuotaTimeline(this.data, plan.id, 2) : [];
    const today = this.today();
    let last = '';
    if (plan.id && plan.paused) {
      this.data.checkInRecords.forEach((record: CheckInRecord): void => {
        if (record.itemId === plan.id && record.key <= today && record.key > last &&
          (record.status === 'completed' || record.count > 0)) last = record.key;
      });
    }
    this.lastCompletion = last;
  }

  private stats(scope: string): CheckInStats { return scope === 'selected' ? this.selectedStats : this.overallStats; }

  private metricValue(scope: string, field: string): string {
    const value = this.stats(scope);
    if (field === 'rate') return value.total ? value.rate + '%' : '—';
    if (field === 'completed') return value.completed + ' 次';
    const amount = field === 'currentStreak' ? value.currentStreak : value.longestStreak;
    return amount + ' ' + this.streakUnit(scope);
  }

  private streakUnit(scope: string): string {
    if (scope !== 'selected' || this.selected().quota === 0) return '个打卡日';
    return this.selected().frequency === 'weekly' ? '周' : '个月';
  }

  private goalLabel(scope: string): string {
    const stats = this.stats(scope);
    const fixed = scope === 'selected' && !this.selected().quota && !stats.quotaCompleted;
    return (fixed ? '应打卡 ' : '累计目标 ') + stats.total + ' 次';
  }

  private breakdown(): string {
    const stats = this.selectedStats;
    const fixed = stats.completed - stats.quotaCompleted;
    if (!stats.quotaCompleted || (!fixed && this.selected().quota)) return '';
    return '固定日期 ' + fixed + ' 次 · 按次数 ' + stats.quotaCompleted + ' 次';
  }

  private emptyStats(): string {
    if (this.selected().startDate > this.today() && this.selectedFutureTimeline.some(r => r.status === 'completed')) {
      return '提前完成的记录在打卡日计入';
    }
    return '暂无到期目标';
  }

  private statsExplanation(): string {
    const plan = this.selected();
    const stats = this.selectedStats;
    const rate = stats.total ? '已完成 ' + stats.completed + ' 次 ÷ ' + this.goalLabel('selected') +
      '，完成率 ' + stats.rate + '%' : '没有到期目标时暂不计算完成率。';
    const period = plan.frequency === 'weekly' ? '周' : '月';
    const rule = plan.quota ? '同一天可记录多次。累计目标按各' + period + '的基础目标相加，顺延次数不重复计算。' :
      '每个应打卡日计 1 次。提前完成的记录到计划日才计入。';
    const history = this.breakdown() ? '\n' + this.breakdown() + '，两种记录合并统计。' : '';
    const streak = plan.quota ? '连续达标按' + period + '计算。本' + period + '尚未结束，暂未达标不会中断连续记录。' :
      '只统计应打卡日。休息或暂停不会中断连续记录，今天结束前也不会断签。';
    return rate + '\n\n' + rule + history + '\n\n' + streak;
  }

  private async explainStats(): Promise<void> {
    try {
      await this.getUIContext().getPromptAction().showDialog(Materials.confirmation(this.palette, {
        title: '统计说明', message: this.statsExplanation(), buttons: [{ text: '知道了', color: this.palette.accent }]
      }));
    } catch (_) {}
  }

  private itemById(id: string): CheckInItem {
    return this.data.checkIns.find((item: CheckInItem): boolean => item.id === id) || new CheckInItem();
  }

  private timelineRecord(key: string): CheckInRecord {
    return this.selectedTimeline.find(record => record.key === key) || this.selectedFutureTimeline.find(record => record.key === key) ||
      this.recordFor(this.selectedId, key) || new CheckInRecord();
  }

  private hasSnapshot(key: string): boolean { return !!this.recordFor(this.selectedId, key); }

  private entryNames(record: CheckInRecord): string {
    // 右侧已有次数。同名记录只展示一次，递增或改名后的明细仍按记录顺序显示。
    if (!record.entries.length) return record.name;
    const first = record.entries[0].name;
    if (record.entries.every((entry: CheckInEntry): boolean => entry.name === first)) return first;
    return record.entries.map((entry: CheckInEntry): string => entry.name).join('、');
  }

  private snapshotContentText(key: string): string {
    if (key > this.today()) return this.timelineRecord(key).name || '数字超出范围，请先调整计划';
    if (!this.hasSnapshot(key)) return '当日内容待填写';
    const record = this.timelineRecord(key);
    if (!record.count) return record.name;
    const names = this.entryNames(record);
    return (record.fixedSnapshot ? record.name + '\n' : '') + '按次数完成 ' + record.count + ' 次 · ' + names;
  }

  private sectionCount(section: string): number {
    if (section === 'today') return this.todayItems().length;
    if (section === 'waiting') return this.waiting().length;
    if (section === 'completed') return this.completed().length;
    if (section === 'paused') return this.paused().length;
    if (section === 'started' || section === 'upcoming') return this.plansByStart(section === 'upcoming').length;
    return this.active().length;
  }

  private modalTitle(): string {
    if (this.modal === 'timeline') return '打卡时间线';
    if (this.modal === 'range') return '确认本期内容';
    return this.selected().name;
  }

  private modalSubtitle(): string {
    if (this.modal === 'range') return this.selected().name + ' · ' + this.recordKey;
    if (this.modal !== 'detail') return this.selected().name;
    return this.frequencyLabel(this.selected()) + ' · ' + this.itemStatus(this.selected());
  }

  private startKeyboardObserver(): void {
    if (this.sheetActive) return;
    this.sheetActive = true;
    this.observeKeyboard();
  }

  private async observeKeyboard(): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context) return;
    const version = ++this.keyboardObserverVersion;
    try {
      const sheetWindow = await window.getLastWindow(context);
      // 异步取窗期间已关闭的弹层不能重新注册监听。
      if (!this.sheetActive || version !== this.keyboardObserverVersion) return;
      this.sheetWindow = sheetWindow;
      sheetWindow.on('keyboardHeightChange', this.keyboardListener);
      this.keyboardHeightPx = sheetWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_KEYBOARD).bottomRect.height;
      this.updateKeyboardInset();
    } catch {
      console.error('打卡弹层读取键盘区域失败');
    }
  }

  private stopKeyboardObserver(): void {
    this.editorOptionsOpen = false;
    this.sheetActive = false;
    this.focusedInput = '';
    this.cancelFocusedInputScroll();
    this.keyboardObserverVersion++;
    this.keyboardLayoutVersion++;
    this.keyboardSettling = false;
    this.deferredReveal = '';
    if (this.sheetWindow) {
      try { this.sheetWindow.off('keyboardHeightChange', this.keyboardListener); }
      catch { console.error('打卡弹层移除键盘监听失败'); }
    }
    this.sheetWindow = undefined;
    this.keyboardHeightPx = 0;
    this.sheetAreaKnown = false;
    this.keyboardInset = 0;
  }

  private updateSheetArea(area: Area): void {
    const bottom = Number(area.globalPosition.y) + Number(area.height);
    if (!this.sheetActive || !Number.isFinite(bottom)) return;
    this.sheetBottomVp = bottom;
    this.sheetAreaKnown = true;
    this.updateKeyboardInset();
  }

  private updateKeyboardInset(): void {
    if (!this.sheetActive) return;
    const uiContext = this.getUIContext();
    const root = uiContext.getFrameNodeById('checkin-sheet-root');
    if (root) {
      // 节点位置是 vp、测量高度是 px；使用带变换的实际位置覆盖半模态平移。
      const height = uiContext.px2vp(root.getMeasuredSize().height);
      const bottom = root.getPositionToWindowWithTransform().y + height;
      if (height > 0 && Number.isFinite(bottom)) {
        this.sheetBottomVp = bottom;
        this.sheetAreaKnown = true;
      }
    }
    if (!this.sheetWindow || !this.sheetAreaKnown || this.keyboardHeightPx <= 0) {
      this.setKeyboardInset(0);
      return;
    }
    try {
      const height = this.sheetWindow.getWindowProperties().windowRect.height;
      const keyboardTop = uiContext.px2vp(Math.max(0, height - this.keyboardHeightPx));
      this.setKeyboardInset(Math.max(0, this.sheetBottomVp - keyboardTop));
    } catch {
      console.error('打卡弹层读取窗口尺寸失败');
    }
  }

  // 页面关闭了系统键盘避让。同一个窗口只由当前操作的面板避让，避免下层草稿一起移动。
  private sheetInset(options: boolean): number {
    return this.editorOptionsOpen === options ? this.keyboardInset : 0;
  }

  private setKeyboardInset(value: number): void {
    if (Math.abs(this.keyboardInset - value) < 0.5) return;
    // 仅压缩弹层内部滚动内容，固定操作区随局部内边距抬起。
    const animation = Motion.quick();
    const version = ++this.keyboardLayoutVersion;
    this.keyboardSettling = true;
    animation.onFinish = (): void => {
      if (version !== this.keyboardLayoutVersion) return;
      this.keyboardSettling = false;
      if (this.deferredReveal) this.revealSection(this.deferredReveal, true);
      else this.scheduleFocusedInputScroll();
    };
    this.getUIContext().animateTo(animation, () => { this.keyboardInset = value; });
    this.scheduleFocusedInputScroll();
  }

  private focusInput(id: string): void {
    this.cancelReveal();
    this.focusedInput = id;
    this.scheduleFocusedInputScroll();
  }

  private blurInput(id: string): void {
    if (this.focusedInput !== id) return;
    this.focusedInput = '';
    this.cancelFocusedInputScroll();
  }

  private cancelFocusedInputScroll(): void {
    this.focusScrollVersion++;
    this.focusFrameQueued = false;
    if (this.focusScrollTimer >= 0) clearTimeout(this.focusScrollTimer);
    this.focusScrollTimer = -1;
  }

  private scheduleFocusedInputScroll(): void {
    if (!this.sheetActive || !this.focusedInput) return;
    const version = this.focusScrollVersion;
    if (!this.focusFrameQueued) {
      this.focusFrameQueued = true;
      this.getUIContext().postFrameCallback(new CheckInFocusFrame((): void => {
        if (!this.sheetActive || version !== this.focusScrollVersion) return;
        this.focusFrameQueued = false;
        this.ensureFocusedInputVisible();
      }));
    }
    if (this.focusScrollTimer >= 0) clearTimeout(this.focusScrollTimer);
    // 键盘和局部避让都有动画，再补一次稳定布局测量；关闭/失焦会取消。
    this.focusScrollTimer = setTimeout((): void => {
      this.focusScrollTimer = -1;
      if (this.sheetActive && version === this.focusScrollVersion) this.ensureFocusedInputVisible();
    }, 320);
  }

  private sheetVisibleTop(viewportId: string, fallback: number): number {
    const uiContext = this.getUIContext();
    const header = uiContext.getFrameNodeById(viewportId + '-header');
    if (!header || !header.isAttached()) return fallback;
    return Math.max(fallback, header.getPositionToWindowWithTransform().y +
      uiContext.px2vp(header.getMeasuredSize().height) + 8);
  }

  private cancelReveal(): void {
    this.revealRevision++;
    this.deferredReveal = '';
    if (!this.revealingEditor) return;
    this.revealingEditor = false;
    // 手指接管或切换面板时，在当前偏移停下，不回到原起点。
    const viewport = this.getUIContext().getFrameNodeById('checkin-editor-scroll');
    if (!viewport?.isAttached()) return;
    const offset = this.editorScroller.offset();
    if (offset) this.editorScroller.scrollTo({ xOffset: offset.xOffset, yOffset: offset.yOffset, animation: false });
  }

  // 展开时按真实可见区做最小位移。收起时只修正超过正文底部的偏移。
  private revealSection(targetId: string, editor: boolean, switching: boolean = false): void {
    const revision = ++this.revealRevision;
    const navigation = this.navigationVersion;
    this.deferredReveal = '';
    const ui = this.getUIContext();
    const frame = new CheckInFocusFrame((): void => {
      if (revision !== this.revealRevision || navigation !== this.navigationVersion) return;
      if (editor ? (!this.sheetShown || this.modal !== 'editor' || this.navigationMoving) : this.sheetShown) return;
      if (editor && this.keyboardSettling) {
        this.deferredReveal = targetId;
        return;
      }
      const viewportId = editor ? 'checkin-editor-scroll' : 'checkin-overview-scroll';
      const viewport = ui.getFrameNodeById(viewportId);
      const target = ui.getFrameNodeById(targetId);
      if (!viewport || !target || !viewport.isAttached() || !target.isAttached()) return;
      const top = viewport.getPositionToWindowWithTransform().y;
      const start = editor ? this.sheetVisibleTop(viewportId, top + 8) : top + this.safeTop + 68;
      // 键盘已通过弹层内边距抬起保存栏，不能再从视口减一次键盘高度。
      let end = top + ui.px2vp(viewport.getMeasuredSize().height) - (editor ? 8 : 100 + this.safeBottom);
      if (editor) {
        const footer = ui.getFrameNodeById('checkin-editor-footer');
        if (footer?.isAttached()) end = Math.min(end, footer.getPositionToWindowWithTransform().y - 8);
      }
      const y = target.getPositionToWindowWithTransform().y;
      const height = ui.px2vp(target.getMeasuredSize().height);
      if (end <= start || height <= 0) return;
      const limitOnly = editor && targetId === 'checkin-editor-body';
      const delta = limitOnly ? 0 : (y < start || height > end - start ? y - start : Math.max(0, y + height - end));
      if (!Number.isFinite(delta)) return;
      const scroller = editor ? this.editorScroller : this.overviewScroller;
      const offset = scroller.offset();
      if (!offset || !Number.isFinite(offset.yOffset)) return;
      let destination = Math.max(0, offset.yOffset + delta);
      // 换成较短的面板时，目标卡片可能已完全可见，但旧偏移会使底部留白。
      // 用内层正文计算真实上限，一次滚动同时满足可见性与边界。
      if (editor) {
        const body = ui.getFrameNodeById('checkin-editor-body');
        if (body?.isAttached()) {
          const limit = Math.max(0, ui.px2vp(body.getMeasuredSize().height - viewport.getMeasuredSize().height));
          destination = Math.min(destination, limit);
        }
      }
      const distance = Math.abs(destination - offset.yOffset);
      if (distance <= 1) return;
      this.revealingEditor = editor;
      scroller.scrollTo({ xOffset: 0, yOffset: destination, animation: {
        duration: Math.min(340, 200 + Math.round(distance / 2)), curve: Curve.EaseInOut, canOverScroll: false
      } });
    });
    // 面板换位与收缩在下一帧一起启动。首次展开仍留时间给输入法避让。
    if (editor && !switching) ui.postDelayedFrameCallback(frame, 100);
    else ui.postFrameCallback(frame);
  }

  private ensureFocusedInputVisible(): void {
    if (!this.sheetActive || !this.focusedInput) return;
    const uiContext = this.getUIContext();
    const input = uiContext.getFrameNodeById(this.focusedInput);
    const viewportId = this.modal === 'timeline' ? 'checkin-timeline-list' :
      (this.modal === 'editor' ? 'checkin-editor-scroll' : 'checkin-range-scroll');
    const viewport = uiContext.getFrameNodeById(viewportId);
    if (!input || !viewport || !input.isAttached() || !viewport.isAttached()) return;
    const inputTop = input.getPositionToWindowWithTransform().y;
    const timelineInput = this.focusedInput === 'checkin-timeline-name';
    // 行内补卡还需要让输入框下方的提交按钮可达。
    const inputHeight = uiContext.px2vp(input.getMeasuredSize().height) + (timelineInput ? 54 : 0);
    const viewportHeight = uiContext.px2vp(viewport.getMeasuredSize().height);
    if (inputHeight <= 0 || viewportHeight <= 16) return;
    let visibleTop = this.sheetVisibleTop(viewportId, viewport.getPositionToWindowWithTransform().y + 8);
    let visibleBottom = viewport.getPositionToWindowWithTransform().y + viewportHeight - 8;
    let distance = 0;
    if (inputHeight > visibleBottom - visibleTop) distance = inputTop - visibleTop;
    else if (inputTop + inputHeight > visibleBottom) distance = inputTop + inputHeight - visibleBottom;
    else if (inputTop < visibleTop) distance = inputTop - visibleTop;
    if (Math.abs(distance) > 0.5) this.activeScroller().scrollBy(0, distance);
  }

  private activeScroller(): Scroller {
    if (this.modal === 'timeline') return this.timelineScroller;
    if (this.modal === 'editor') return this.editorScroller;
    return this.modal === 'range' ? this.rangeScroller : this.detailScroller;
  }

  private buttonTouch(id: string, event: TouchEvent): void {
    const next = ButtonFeedback.next(this.pressedButton, id, event.type);
    if (next !== this.pressedButton) this.getUIContext().animateTo(Motion.quick(), () => { this.pressedButton = next; });
  }

  private tapButton(tap: () => void): void { this.pressedButton = ''; tap(); }

  private switchList(all: boolean): void {
    if (all === this.showAll) return;
    this.pressedButton = '';
    this.listDirection = all ? 1 : -1;
    this.getUIContext().animateTo(Motion.spring(), () => { this.showAll = all; });
  }

  private listTravel(): number {
    // 使用完整窗口距离；百分比位移只覆盖内容宽度，会在左右留白处残留旧卡片。
    return Math.max(this.windowWidth, this.listViewportWidth, 360) + 32;
  }

  private listTransition(): TransitionEffect {
    const travel = this.listTravel();
    return TransitionEffect.asymmetric(
      TransitionEffect.translate({ x: this.listDirection > 0 ? travel : -travel }),
      TransitionEffect.translate({ x: this.listDirection > 0 ? -travel : travel })).animation(Motion.spring());
  }

  private cancelNavigation(): void {
    this.cancelReveal();
    this.returnWithinTimeline = undefined;
    this.navigationVersion++;
    this.navigationMoving = false;
  }

  private navigationFrameRateRange(): ExpectedFrameRateRange {
    let maximum = 0;
    try {
      // 当前 refreshRate 可能正处于静止页面的低刷档，不能拿它限制转场帧率。
      const rates = display.getDefaultDisplaySync().supportedRefreshRates || [];
      rates.forEach((rate: number): void => {
        if (Number.isInteger(rate) && rate > maximum) maximum = rate;
      });
    } catch (_) {}
    // 未提供能力列表时请求 120；系统按设备上限和调度策略修正，不修改全局帧率。
    if (maximum <= 0) maximum = 120;
    return { min: 0, max: maximum, expected: maximum };
  }

  private animateModal(progress: number, revision: number): void {
    if (!this.sheetShown || revision !== this.navigationVersion) return;
    const animation = Motion.spring();
    animation.expectedFrameRateRange = this.navigationFrameRateRange();
    animation.onFinish = (): void => {
      if (!this.sheetShown || revision !== this.navigationVersion) return;
      this.navigationMoving = false;
      // 退场完成后再卸载子页，详情及其时间线始终保留原滚动位置。
      if (progress === 0) this.modal = 'detail';
      EditorMaterialRefresh.request(this.getUIContext());
    };
    // 只提交合成层位移和透明度，不在动画事务中创建表单或初始化材质高度。
    this.getUIContext().animateTo(animation, (): void => { this.modalProgress = progress; });
  }

  private showModal(next: string): void {
    if (next === this.modal && !this.navigationMoving) return;
    this.cancelReveal();
    this.focusedInput = ''; this.cancelFocusedInputScroll(); this.pressedButton = ''; this.actionError = '';
    const revision = ++this.navigationVersion;
    this.navigationMoving = true;
    if (next === 'detail') {
      // 仍在离屏预布局时没有可播放的退场位移，直接清理，不能依赖空动画的回调。
      if (this.modalProgress === 0) {
        this.modal = 'detail'; this.navigationMoving = false;
      } else this.animateModal(0, revision);
      return;
    }
    this.modalTravel = Math.max(this.modalWidth || this.windowWidth, 360);
    this.modalProgress = 0;
    this.modal = next;
    // 第一帧提交表单布局，第二帧提交 MaterialSection 的首次高度回填。
    // 空闲回调只用于启动一次原生属性动画，不逐帧用 JS 驱动位移。
    this.getUIContext().postFrameCallback(new CheckInFocusFrame((): void => {
      if (!this.sheetShown || revision !== this.navigationVersion) return;
      this.getUIContext().postFrameCallback(new CheckInFocusFrame((): void => {
        this.animateModal(1, revision);
      }));
    }));
  }

  private openRequestedItem(): void {
    const item = this.data.checkIns.find((value: CheckInItem): boolean => value.id === this.requestedItemId);
    if (!item || item.deleted) { this.toast('找不到关联的打卡计划'); this.onRequestFinished(); return; }
    if (item.endedDate) { this.toast('该计划已结束，可在历史打卡中恢复'); this.onRequestFinished(); return; }
    this.openDetail(item);
    // openDetail 会清空旧目标；请求携带的期数在打开正确计划后再设置。
    this.progressKey = this.requestedKey;
  }

  private selected(): CheckInItem {
    return this.data.checkIns.find((item: CheckInItem): boolean => item.id === this.selectedId) || new CheckInItem();
  }

  private recordFor(id: string, key: string): CheckInRecord | undefined {
    return this.data.checkInRecords.find((record: CheckInRecord): boolean => record.itemId === id && record.key === key);
  }

  // 只在各状态分区内稳定前置次数配额；不修改存储顺序，取消置顶即可恢复原位置。
  private pinQuotaItems(items: CheckInItem[]): CheckInItem[] {
    return items.filter((item: CheckInItem): boolean => item.quota > 0 && item.quotaPinned)
      .concat(items.filter((item: CheckInItem): boolean => !(item.quota > 0 && item.quotaPinned)));
  }

  private toggleQuotaPin(value: boolean): void {
    const item = this.selected();
    if (!item.id || item.quota <= 0 || item.quotaPinned === value) return;
    const action = new AppAction('CHECKIN_QUOTA_PIN'); action.id = item.id; action.quotaPinned = value;
    // 仅更新显示偏好，保持当前页面；不触发编辑保存中的编号解析与周期同步。
    this.dispatch(action, value ? '已置顶' : '已取消置顶');
  }

  // 已结束计划只出现在历史打卡页，不再进入今日 / 全部计划或暂停分区。
  private active(): CheckInItem[] { return this.pinQuotaItems(this.data.checkIns.filter((item: CheckInItem): boolean => !item.deleted && !item.paused && !item.endedDate)); }
  private paused(): CheckInItem[] { return this.pinQuotaItems(this.data.checkIns.filter((item: CheckInItem): boolean => !item.deleted && item.paused && !item.endedDate)); }
  private plansByStart(upcoming: boolean): CheckInItem[] {
    const today = this.today();
    return this.active().filter((item: CheckInItem): boolean => (item.startDate > today) === upcoming);
  }
  private dueToday(item: CheckInItem): boolean {
    if (item.quota > 0) {
      const status = quotaStatus(this.data, item);
      return status.active && (status.remaining > 0 || quotaTodayCount(this.data, item, this.today()) > 0);
    }
    const record = this.recordFor(item.id, this.today());
    if (record?.count && !record.fixedSnapshot) return false;
    return !!record || isCheckInDate(item, this.today());
  }
  private canActToday(id: string): boolean {
    const item = this.itemById(id);
    return !!item.id && !item.paused && !item.endedDate && !item.deleted && this.dueToday(item);
  }
  private completedToday(item: CheckInItem): boolean {
    if (item.quota > 0) return quotaTodayCount(this.data, item, this.today()) > 0;
    const record = this.recordFor(item.id, this.today());
    return record?.status === 'completed' && (!record.count || record.fixedSnapshot);
  }
  // 完成只改变按钮状态，稳定的计划顺序避免卡片跳到另一分区。
  private todayItems(): CheckInItem[] { return this.active().filter((item: CheckInItem): boolean => this.dueToday(item)); }
  private waiting(): CheckInItem[] { return this.active().filter((item: CheckInItem): boolean => this.dueToday(item) && !this.completedToday(item)); }
  private completed(): CheckInItem[] { return this.active().filter((item: CheckInItem): boolean => this.completedToday(item)); }
  private todayCaption(): string {
    const today = this.today();
    return this.shortDay(today) + '  周' + '日一二三四五六'.charAt(fromKey(today).getDay());
  }

  private todayHeading(): string {
    if (!this.todayStats.fixedDue) return '按次数打卡';
    return this.todayStats.quotaPlans ? '固定打卡' : '今日打卡';
  }

  private todayProgress(): string {
    const stats = this.todayStats;
    if (!stats.fixedDue) return this.todayQuotaLabel();
    return '已完成 ' + stats.fixedDone + ' / ' + stats.fixedDue + ' 项';
  }

  private todayQuotaLabel(): string {
    return '已记录 ' + this.todayStats.quotaEntries + ' 次';
  }

  private frequencyLabel(item: CheckInItem): string {
    if (item.quota > 0) return (item.frequency === 'weekly' ? '每周 ' : '每月 ') + item.quota + ' 次';
    if (item.frequency === 'daily') return '每天';
    if (item.frequency === 'weekly') return '每周' + item.weekdays.slice().sort((a: number, b: number): number => (a || 7) - (b || 7))
      .map((day: number): string => ['日', '一', '二', '三', '四', '五', '六'][day]).join('、');
    return '每月 ' + item.monthDays.slice().sort((a: number, b: number): number => a - b).join('、') + ' 日';
  }

  private quotaUnit(item: CheckInItem): string { return item.frequency === 'weekly' ? '本周' : '本月'; }

  private startLabel(): string {
    const start = this.selected().startDate;
    return start ? this.shortDay(start) + '起' : '';
  }

  private fullSubtitle(): string {
    const frequency = this.frequencyLabel(this.selected());
    const start = this.startLabel();
    return start ? frequency + ' · ' + start : frequency;
  }

  // 根据标题旁实际剩余宽度换行，避免拆开日期或让长频率挤掉管理入口。
  private splitStartLabel(): boolean {
    if (!this.detailTextWidth || !this.startLabel()) return false;
    const ui = this.getUIContext();
    const size = ui.getMeasureUtils().measureTextSize({ textContent: this.fullSubtitle(), fontSize: 12 });
    return ui.px2vp(Number(size.width)) + 2 > this.detailTextWidth;
  }

  private managementWidth(): number {
    const ui = this.getUIContext();
    // 四字操作名随字号缩放。两侧合计 28vp（含系统菜单内边距），另留 2vp 吸收像素取整。
    return 14 * 2 + 18 + 12 + Math.ceil(ui.px2vp(ui.fp2px(15)) * 4) + 2;
  }

  private quotaToday(item: CheckInItem): number { return quotaTodayCount(this.data, item, this.today()); }
  private quotaAllowed(planId: string, kind: string): boolean {
    const item = planId ? this.itemById(planId) : this.selected();
    if (!item.quota || item.paused || item.endedDate || item.deleted) return false;
    if (kind === 'minus') return this.quotaToday(item) > 0;
    const status = quotaStatus(this.data, item);
    return status.active && !status.paused && status.remaining > 0;
  }

  private addQuota(item: CheckInItem): void {
    const action = new AppAction('CHECKIN_QUOTA_ADD'); action.id = item.id; action.key = this.today();
    this.dispatch(action, '');
  }
  private removeQuota(item: CheckInItem): void {
    const action = new AppAction('CHECKIN_QUOTA_REMOVE'); action.id = item.id; action.key = this.today();
    this.dispatch(action, '');
  }

  private recordLabel(record: CheckInRecord): string {
    if (record.count && !record.fixedSnapshot) return '次数记录';
    if (record.status === 'completed') return record.advanced ? '已提前打卡' : (record.backfilled ? '已补卡' : '已完成');
    if (record.key > this.today()) return record.name ? '未来计划' : '需调整内容';
    if (record.status === 'pending') return record.key < this.today() ? '未完成 · 未确认内容' : '待确认内容';
    return record.key < this.today() ? '未完成' : '待打卡';
  }

  private itemStatus(item: CheckInItem): string {
    if (item.quota > 0) {
      if (item.paused) return '已暂停';
      if (item.endedDate) return '已结束';
      if (item.startDate > this.today()) return '将于 ' + item.startDate + ' 开始';
      const status = quotaStatus(this.data, item);
      if (!status.active) return '本期暂无目标';
      if (status.met) return this.quotaUnit(item) + '已达标';
      const base = this.quotaUnit(item) + ' ' + status.completed + ' / ' + status.target + ' 次';
      return status.debtIn > 0 ? base + '（含顺延 ' + status.debtIn + ' 次）' : base;
    }
    if (item.paused) return '已暂停';
    if (item.startDate > this.today()) return '将于 ' + item.startDate + ' 开始';
    const record = this.recordFor(item.id, this.today());
    return record ? this.recordLabel(record) : (this.dueToday(item) ? '待打卡' : '今天无需打卡');
  }

  private openDetail(item: CheckInItem): void {
    this.cancelNavigation(); this.modalProgress = 0;
    // 只有请求入口会在随后重新设置 progressKey；从列表打开的详情按常规周期编辑进度。
    this.progressKey = ''; this.recordKey = '';
    this.selectedId = item.id; this.modal = 'detail'; this.actionError = ''; this.sheetShown = true;
  }
  private openNew(): void {
    this.cancelNavigation(); this.modalProgress = 1;
    this.progressKey = '';
    this.editorItem = new CheckInItem(); this.selectedId = ''; this.modal = 'editor'; this.actionError = ''; this.sheetShown = true;
  }
  private editSelected(): void { this.editorItem = this.selected().clone(); this.showModal('editor'); }
  private closeSheet(): void { this.pressedButton = ''; this.sheetShown = false; }
  private backToDetail(): void { this.showModal('detail'); }

  private requestExit(leave: () => void): void {
    const rangeChanged = this.modal === 'range' &&
      this.draftName.trim() !== (this.recordFor(this.selectedId, this.recordKey)?.name || '').trim();
    if (this.draftGuard) this.draftGuard.request(this.getUIContext(), this.palette, leave, rangeChanged);
    else leave();
  }

  private requestBack(): void {
    // 月记录和下次打卡日共用一个返回点。标题、系统返回和卡片内返回都从这里进入。
    if (this.modal === 'timeline' && this.returnWithinTimeline) {
      const restore = this.returnWithinTimeline;
      this.returnWithinTimeline = undefined;
      restore();
      return;
    }
    this.requestExit(() => this.backToDetail());
  }

  private dismissSheet(action: DismissSheetAction): void {
    if (this.modal === 'timeline' && action.reason === DismissReason.SLIDE_DOWN) return;
    if (action.reason === DismissReason.PRESS_BACK && this.selectedId && this.modal !== 'detail') {
      this.requestBack();
    } else this.requestExit(() => action.dismiss());
  }

  private sheetDisappeared(): void {
    this.sheetShown = false;
    this.draftGuard?.reset();
    if (this.requestedItemId) this.onRequestFinished();
    if (this.createdPlanId) {
      // 今天清单不展示未来计划，保存后先切到能找到新条目的列表。
      if (!this.showAll && !this.canActToday(this.createdPlanId)) this.switchList(true);
      this.revealSection('checkin-card-' + this.createdPlanId, false);
      this.createdPlanId = '';
    }
  }

  private toast(message: string): void {
    try { this.getUIContext().getPromptAction().showToast(Materials.toast({ message: message, duration: 2200 })); } catch (_) {}
  }

  private dispatch(action: AppAction, message: string): string {
    const error = validateCheckInAction(this.data, action);
    this.actionError = error;
    if (error) { this.toast(error); return error; }
    // 宿主先处理真实跨日，可能依据更新后的日期拒绝动作，不能再提示成功或关闭表单。
    this.actionError = this.onAction(action) || '';
    if (this.actionError) return this.actionError;
    // 配额 +1 / − 通过卡片数字即时反馈，不再弹空 toast。
    if (message) this.toast(message);
    return '';
  }

  private saveItem(item: CheckInItem, progress?: number | null, progressKey: string = ''): string {
    if (this.editorItem.id && !this.data.checkIns.some(plan => plan.id === item.id && !plan.deleted && !plan.endedDate)) {
      return '该计划已结束或移除，请返回列表确认';
    }
    const action = new AppAction('CHECKIN_SAVE'); action.checkIn = item; action.progress = progress;
    // 指定期数只用于本次进度写入；编辑计划本身仍按原语义刷新今日 / 未来周期。
    if (progressKey) action.key = progressKey;
    const created = item.quota > 0 ? '已创建，按次数的计划在打卡页记录' :
      (isCheckInDate(item, this.today()) ? '已创建，今日日程已同步' : '已创建，将在打卡日同步到主页');
    const error = this.dispatch(action, this.editorItem.id ? '已更新打卡计划' : created);
    if (!error) {
      if (this.editorItem.id) this.backToDetail();
      else { this.createdPlanId = item.id; this.closeSheet(); }
    }
    return error;
  }

  private async confirmAction(type: string, title: string, message: string, success: string, key: string = ''): Promise<void> {
    const targetId = this.selectedId;
    // 结束可恢复，确认按钮使用强调色；永久删除仍使用危险色。
    const confirmText = type === 'CHECKIN_END' ? '结束' : '确认';
    const confirmColor = type === 'CHECKIN_END' ? this.palette.accent : this.palette.danger;
    try {
      const result = await this.getUIContext().getPromptAction().showDialog(Materials.confirmation(this.palette, {
        title: title, message: message, buttons: [
          { text: '取消', color: this.palette.textSoft }, { text: confirmText, color: confirmColor }
        ]
      }));
      if (result.index !== 1) return;
      const action = new AppAction(type); action.id = targetId; action.key = key;
      if (!this.dispatch(action, success) && this.selectedId === targetId) {
        if (type === 'CHECKIN_DELETE' || type === 'CHECKIN_END') {
          this.closeSheet(); this.selectedId = ''; this.draftName = ''; this.recordKey = '';
        } else this.backToDetail();
      }
    } catch (_) {}
  }

  private openComplete(item: CheckInItem, key: string): void {
    if (key < this.today()) {
      this.selectedId = item.id; this.recordKey = key; this.draftName = ''; this.actionError = '';
      if (this.sheetShown) this.openTimeline(key); else this.modal = 'timeline';
      this.sheetShown = true;
      return;
    }
    const record = this.recordFor(item.id, key);
    if (record?.status === 'pending') { this.openRange(record); return; }
    const action = new AppAction('CHECKIN_COMPLETE'); action.id = item.id; action.key = key;
    this.dispatch(action, '已完成本次打卡');
  }

  private toggleToday(id: string): void {
    this.pressedButton = '';
    if (this.recordFor(id, this.today())?.status === 'completed') this.undo(id, this.today());
    else this.openComplete(this.itemById(id), this.today());
  }

  private undo(id: string, key: string): void {
    const action = new AppAction('CHECKIN_UNDO'); action.id = id; action.key = key;
    this.dispatch(action, '已撤销本次打卡');
  }

  private pauseSelected(): void {
    const item = this.selected();
    const action = new AppAction(item.paused ? 'CHECKIN_RESUME' : 'CHECKIN_PAUSE'); action.id = item.id;
    this.dispatch(action, item.paused ? '已恢复计划' : '已暂停计划');
  }

  private advance(key: string): string {
    const action = new AppAction('CHECKIN_ADVANCE'); action.id = this.selectedId; action.key = key;
    return this.dispatch(action, '已提前完成 ' + key + ' 的打卡');
  }

  private toggleFuture(key: string): void {
    this.pressedButton = '';
    if (this.timelineRecord(key).status === 'completed') this.undo(this.selectedId, key);
    else this.advance(key);
  }

  private openTimeline(key: string = ''): void {
    if (!this.selectedId || this.navigationMoving) return;
    this.recordKey = key || this.focusedPeriod()[0]?.key || this.today();
    this.showModal('timeline');
  }

  private openBackfill(): void {
    const missing = this.selectedStats.missedDates;
    this.openTimeline(missing[missing.length - 1]);
  }

  private toggleHistory(key: string): void {
    this.pressedButton = '';
    if (key >= this.today() || !previewCheckInRecord(this.data, this.selectedId, key)) return;
    const record = this.recordFor(this.selectedId, key);
    if (record?.count && !record.fixedSnapshot) return;
    if (record?.status === 'completed') this.undo(this.selectedId, key);
    else if (record?.name && record.status === 'ready') this.backfill(key, record.name);
    else this.openTimeline(key);
  }

  // 详情仅显示相邻的三条。月历独立按日期投影，可访问超出预览范围的任意有效日期。
  private focusedPeriod(): CheckInRecord[] {
    const key = this.progressKey || this.today();
    const record = this.selectedTimeline.find(value => value.key === key) ||
      this.selectedFutureTimeline.find(value => value.key === key) || this.recordFor(this.selectedId, key);
    if (!record || (record.count > 0 && !record.fixedSnapshot) || withdrawnCheckIn(this.selected(), record)) return [];
    return [record];
  }

  private adjacentPeriods(): CheckInRecord[] {
    const focus = this.focusedPeriod()[0];
    const key = this.selected().paused ? '' : focus?.key;
    const previous = this.selectedTimeline.filter(r => r.key !== key);
    const upcoming = this.selectedFutureTimeline.filter(r => r.key !== key);
    const before = Math.min(previous.length, Math.max(2, 3 - upcoming.length));
    return previous.slice(0, before).reverse().concat(upcoming.slice(0, 3 - before));
  }

  private shortDay(key: string): string {
    return (key.slice(0, 4) === this.today().slice(0, 4) ? '' : key.slice(0, 4) + '年') +
      Number(key.slice(5, 7)) + '月' + Number(key.slice(-2)) + '日';
  }

  private heroTitle(): string {
    const item = this.selected();
    if (item.paused) return '已暂停';
    if (item.quota) {
      if (item.startDate > this.today()) return '尚未开始';
      const state = this.selectedQuota;
      if (!state.active) return '本期暂无目标';
      return this.quotaUnit(item) + ' ' + state.completed + ' / ' + state.target + ' 次';
    }
    const focus = this.focusedPeriod()[0];
    if (focus && focus.key !== this.today()) return '所选日程 · ' + this.shortDay(focus.key);
    if (focus?.status === 'completed') return '今天已完成';
    if (focus?.status === 'pending') return '本期内容待确认';
    if (focus) return '今天待打卡';
    if (item.startDate > this.today()) return '尚未开始';
    if (this.recordFor(item.id, this.today())?.count) return '今天已按次数记录';
    return '今天休息';
  }

  private heroSubtitle(): string {
    const item = this.selected();
    if (item.paused) {
      const last = this.lastCompletion;
      return last ? '最近完成 · ' + this.shortDay(last) : '暂无完成记录';
    }
    if (item.quota) return item.startDate > this.today() ? '首期截至 ' + this.shortDay(quotaWindowEnd(item, item.startDate)) :
      '今天 ' + this.quotaToday(item) + ' 次' + (item.autoIncrement && !this.selectedQuota.met ? ' · ' + item.name : '');
    const focus = this.focusedPeriod()[0];
    if (!focus) {
      if (item.startDate > this.today()) {
        const first = this.selectedFutureTimeline.find(r => r.key >= item.startDate);
        if (first?.status === 'completed') return '首次打卡已提前完成';
        return first && first.key !== item.startDate ? '首个打卡日 · ' + this.shortDay(first.key) : '';
      }
      const upcoming = this.selectedFutureTimeline.find(r => r.status !== 'completed');
      return upcoming ? '下次 · ' + this.shortDay(upcoming.key) : '今天无需打卡';
    }
    if (focus.key !== this.today()) return this.recordLabel(focus) + ' · ' + (focus.name || '当日内容待填写');
    const stamp = this.completedTime(focus);
    const name = focus.name && focus.name !== item.name ? focus.name + ' · ' : '';
    if (focus.status === 'completed') return name + (stamp ? stamp.slice(5) + ' 完成' : this.shortDay(focus.key));
    return name + this.shortDay(focus.key) + (focus.progress !== null ? ' · 已完成 ' + focus.progress + '%' : '');
  }

  private heroLabel(): string {
    const item = this.selected();
    if (item.paused) return '恢复打卡';
    if (item.quota) {
      if (!this.selectedQuota.active) return '看时间线';
      return this.selectedQuota.met ? '已达标' : '记录一次';
    }
    const record = this.focusedPeriod()[0];
    if (!record) return '看时间线';
    if (record.status === 'completed') return '撤销打卡';
    if (record.key < this.today()) return record.name ? '补卡' : '填写补卡';
    if (record.key > this.today()) return record.name ? '提前打卡' : '查看日期';
    return record.status === 'pending' ? '确认内容' : '打卡';
  }

  private heroIcon(): string {
    if (this.selected().paused) return 'play';
    if (this.selected().quota) return this.selectedQuota.met ? 'check' : (this.selectedQuota.active ? 'plus' : 'calendar');
    if (!this.focusedPeriod().length) return 'calendar';
    return this.focusedPeriod()[0].status === 'completed' ? 'restore' : '';
  }

  private heroAction(): void {
    const plan = this.selected();
    if (this.modal !== 'detail' || this.navigationMoving || !plan.id || plan.endedDate || plan.deleted) return;
    if (plan.paused) { this.pauseSelected(); return; }
    if (plan.quota) {
      if (!this.selectedQuota.active) this.openTimeline(plan.startDate > this.today() ? plan.startDate : this.today());
      else if (this.quotaAllowed('', 'plus')) this.addQuota(plan);
      return;
    }
    const record = this.focusedPeriod()[0];
    if (!record) {
      // 已开始的休息日与“查看全部”使用同一入口。未开始的计划仍直接定位首个打卡日。
      this.openTimeline(plan.startDate > this.today() ? this.nextAdvanceDate() : '');
      return;
    }
    if (record.status === 'completed') this.undo(plan.id, record.key);
    else if (record.key < this.today()) this.toggleHistory(record.key);
    else if (record.key > this.today()) {
      if (record.name) this.advance(record.key);
      else this.openTimeline(record.key);
    } else this.openComplete(plan, record.key);
  }

  private previewAction(key: string): void {
    if (this.modal !== 'detail' || this.navigationMoving) return;
    const record = this.timelineRecord(key);
    if (record.status === 'completed' || (record.count && !record.fixedSnapshot)) { this.openTimeline(key); return; }
    if (key < this.today()) this.toggleHistory(key);
    else if (key > this.today() && record.name && !this.selected().paused) this.toggleFuture(key);
    else this.openTimeline(key);
  }

  private previewLabel(key: string): string {
    const record = this.timelineRecord(key);
    if (record.count && !record.fixedSnapshot) return record.count + ' 次';
    if (record.status === 'completed') return this.recordLabel(record);
    if (key < this.today()) return record.name && record.status === 'ready' ? '补卡' : '填写补卡';
    if (key > this.today()) return record.name ? '提前打卡' : '需调整内容';
    return this.recordLabel(record);
  }

  private quotaPreview(): CheckInQuotaWindow[] {
    const plan = this.selected();
    const windows = this.selectedWindows.slice().reverse();
    if (!plan.quota || plan.paused || plan.endedDate || plan.deleted) return windows;
    const next = new CheckInQuotaWindow();
    next.start = plan.startDate > this.today() ? quotaWindowStart(plan, plan.startDate) :
      addDays(quotaWindowEnd(plan, this.today()), 1);
    next.end = quotaWindowEnd(plan, next.start);
    next.base = plan.quota;
    return windows.concat([next]);
  }

  private windowLabel(w: CheckInQuotaWindow): string {
    const current = w.start <= this.today() && w.end >= this.today();
    const title = this.selected().frequency === 'weekly' ? this.shortDay(w.start) + ' – ' + this.shortDay(w.end) :
      w.start.slice(0, 4) + '年' + Number(w.start.slice(5, 7)) + '月';
    return current ? this.quotaUnit(this.selected()) + ' · ' + title : title;
  }

  private windowStatus(w: CheckInQuotaWindow): string {
    if (!w.target) return w.start > this.today() ? '下期目标' : '尚未开始';
    if (w.met) return '已达标';
    if (w.paused || (this.selected().paused && w.end >= this.today())) return '已暂停';
    return w.end < this.today() ? '未达标' : '进行中';
  }

  private nextAdvanceDate(): string {
    if (this.selected().paused) return '';
    return this.selectedFutureTimeline.find(record => record.status === 'ready' && !!record.name.trim())?.key || '';
  }

  private openRange(record: CheckInRecord): void {
    this.selectedId = record.itemId; this.recordKey = record.key; this.draftName = record.name;
    this.actionError = '';
    if (this.sheetShown) this.showModal('range'); else this.modal = 'range';
    this.sheetShown = true;
  }

  private backfill(key: string, name: string): string {
    const action = new AppAction('CHECKIN_BACKFILL');
    action.id = this.selectedId; action.key = key; action.text = name;
    return this.dispatch(action, '已补卡');
  }

  private generate(): void {
    if (!this.draftName.trim()) { this.actionError = '请输入本期名称'; return; }
    const action = new AppAction('CHECKIN_GENERATE'); action.id = this.selectedId; action.key = this.recordKey;
    action.text = this.draftName.trim();
    if (!this.dispatch(action, '已确认内容并生成本期日程')) this.backToDetail();
  }

  private previousName(): string {
    const previous = this.data.checkInRecords.filter((record: CheckInRecord): boolean =>
      record.itemId === this.selectedId && record.key < this.recordKey && !!record.generatedAt && !record.backfilled)
      .sort((a: CheckInRecord, b: CheckInRecord): number => a.key < b.key ? 1 : -1)[0];
    return previous ? previous.name + '（' + previous.key + '）' : this.selected().name;
  }


  private previewTime(key: string): string {
    const stamp = this.completedTime(this.timelineRecord(key));
    if (stamp.length !== 16) return '';
    if (stamp.slice(0, 10) === key) return stamp.slice(11);
    return stamp.slice(0, 4) === key.slice(0, 4) ? stamp.slice(5) : stamp;
  }

  private completedTime(record: CheckInRecord): string {
    if (!record.completedAt) return '';
    const time = new Date(record.completedAt);
    if (!Number.isFinite(time.getTime())) return record.completedAt;
    return time.getFullYear() + '-' + (time.getMonth() + 1).toString().padStart(2, '0') + '-' + time.getDate().toString().padStart(2, '0') +
      ' ' + time.getHours().toString().padStart(2, '0') + ':' + time.getMinutes().toString().padStart(2, '0');
  }

  @Builder private smallButton(title: string, id: string, tap: () => void, danger: boolean = false) {
    Button(title, { type: ButtonType.Normal, stateEffect: false }).id(id).height(42).fontSize(13).borderRadius(12)
      .padding({ left: 14, right: 14 }).fontColor(danger ? this.palette.danger : this.palette.accent)
      .attributeModifier(new PlanerControlModifier(this.palette, false, danger, false))
      .scale({ x: ButtonFeedback.scale(this.pressedButton, id), y: ButtonFeedback.scale(this.pressedButton, id) })
      .onTouch((event: TouchEvent) => this.buttonTouch(id, event)).onClick(() => this.tapButton(tap))
      .onDisAppear(() => { if (this.pressedButton === id) this.pressedButton = ''; })
  }

  @Builder private sectionTitle(title: string, section: string) {
    Row({ space: 8 }) {
      Text(title).fontSize(16).fontWeight(FontWeight.Bold).fontColor(this.palette.text)
      Text(this.sectionCount(section).toString()).fontSize(12).fontColor(this.palette.textSoft)
    }.width('100%').margin({ top: 4, bottom: 2 })
  }

  @Builder private metric(scope: string, field: string, label: string) {
    Column({ space: 4 }) {
      Text(label).fontSize(12).fontColor(this.palette.textSoft)
      Text(this.metricValue(scope, field)).fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette.text)
    }.layoutWeight(1).alignItems(HorizontalAlign.Start).accessibilityGroup(true)
      .accessibilityText(label + '，' + this.metricValue(scope, field))
  }

  @Builder private statsContent(scope: string) {
    Column({ space: 14 }) {
      Row({ space: 12 }) {
        Column({ space: 4 }) {
          Text('累计完成').fontSize(13).fontColor(this.palette.textSoft)
          Text(this.metricValue(scope, 'completed')).fontSize(26).fontWeight(FontWeight.Bold).fontColor(this.palette.text)
          Text(this.goalLabel(scope)).fontSize(13).fontColor(this.palette.textSoft)
        }.layoutWeight(1).alignItems(HorizontalAlign.Start).accessibilityGroup(true)
        if (this.overallStats.total > 0) { this.statsRing(scope) }
      }.width('100%')
      if (this.overallStats.fixedTotal > 0) {
        Divider().color(this.palette.border)
        Row({ space: 14 }) {
          this.metric(scope, 'currentStreak', '当前连续')
          Divider().vertical(true).height(32).color(this.palette.border)
          this.metric(scope, 'longestStreak', '最长连续')
        }.width('100%')
      }
    }.width('100%').padding(16).id('checkin-overall-stats')
  }

  @Builder private todaySummary() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Text(this.todayHeading()).fontSize(14).fontColor(this.palette.textSoft).layoutWeight(1)
        Text(this.todayCaption()).fontSize(13).fontColor(this.palette.textSoft)
      }.width('100%')
      Text(this.todayProgress()).fontSize(23).fontWeight(FontWeight.Bold).fontColor(this.palette.text)
        .id('checkin-today-progress').width('100%')
      if (this.todayStats.fixedDue > 0) {
        Progress({ value: this.todayStats.fixedDone, total: this.todayStats.fixedDue, type: ProgressType.Linear })
          .width('100%').color(this.palette.accent).backgroundColor(this.palette.accentSoft)
          .style({ strokeWidth: 6 }).accessibilityLevel('no')
        if (this.todayStats.quotaPlans > 0) {
          Row({ space: 8 }) {
            Text('按次数打卡').fontSize(14).fontColor(this.palette.textSoft).layoutWeight(1)
            Text(this.todayQuotaLabel()).fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette.text)
              .id('checkin-today-quota')
          }.width('100%').margin({ top: 4 })
        }
      }
    }.width('100%').padding(16).borderRadius(18).backgroundColor(Materials.fallback(this.palette))
      .id('checkin-today-stats').accessibilityGroup(true)
  }

  @Builder private streak(field: string, label: string) {
    Column({ space: 5 }) {
      Text(label).fontSize(12).fontColor(this.palette.textSoft)
      Text() {
        Span((field === 'currentStreak' ? this.selectedStats.currentStreak : this.selectedStats.longestStreak).toString())
          .fontSize(19).fontWeight(FontWeight.Bold)
        Span(' ' + this.streakUnit('selected')).fontSize(13)
      }.fontColor(this.palette.text)
    }.layoutWeight(1).alignItems(HorizontalAlign.Start).accessibilityGroup(true)
      .accessibilityText(label + '，' + this.metricValue('selected', field))
  }

  @Builder private statsRing(scope: string) {
    Stack() {
      Progress({ value: this.stats(scope).rate, total: 100, type: ProgressType.Ring })
        .width(86).height(86).color(this.palette.accent).backgroundColor(this.palette.accentSoft)
        .style({ strokeWidth: 7 }).accessibilityLevel('no')
      Column({ space: 2 }) {
        Text(this.metricValue(scope, 'rate')).fontSize(17).minFontSize(12).maxFontSize(17)
          .width(62).maxLines(1).fontWeight(FontWeight.Bold).textAlign(TextAlign.Center).fontColor(this.palette.text)
        Text('完成率').fontSize(11).fontColor(this.palette.textSoft).maxLines(1)
      }
    }.width(86).height(86).accessibilityGroup(true).accessibilityText('完成率 ' + this.metricValue(scope, 'rate'))
  }

  @Builder private detailStats() {
    Column({ space: 14 }) {
      Row({ space: 12 }) {
        Column({ space: 3 }) {
          Button({ type: ButtonType.Normal }) {
            Row({ space: 5 }) {
              Text('累计完成').fontSize(13).fontColor(this.palette.textSoft)
              SymbolGlyph($r('sys.symbol.info_circle')).fontSize(15).fontColor([this.palette.textSoft])
            }
          }.id('checkin-stats-info').height(32).padding(0).backgroundColor(Color.Transparent)
            .responseRegion({ x: -5, y: -8, width: '110%', height: 44 })
            .accessibilityText('累计完成，查看统计说明').onClick(() => this.explainStats())
          Text() {
            Span(this.selectedStats.completed.toString()).fontSize(34).fontWeight(FontWeight.Bold)
            Span(' 次').fontSize(16).fontColor(this.palette.textSoft)
          }.fontColor(this.palette.text).maxLines(2)
          Text(this.selectedStats.total ? this.goalLabel('selected') : this.emptyStats())
            .fontSize(13).fontColor(this.palette.textSoft)
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        if (this.selectedStats.total > 0) { this.statsRing('selected') }
      }.width('100%').alignItems(VerticalAlign.Center)
      if (this.breakdown()) {
        Text(this.breakdown()).width('100%').fontSize(12).fontColor(this.palette.textSoft)
      }
      if (this.selectedStats.total > 0) {
        Divider().color(this.palette.border)
        Row({ space: 16 }) {
          this.streak('currentStreak', this.selected().quota ? '连续达标' : '当前连续')
          Divider().vertical(true).height(34).color(this.palette.border)
          this.streak('longestStreak', this.selected().quota ? '最长连续达标' : '最长连续')
        }.width('100%')
      }
    }.width('100%').padding({ left: 18, right: 18, top: 10, bottom: 16 }).id('checkin-detail-metrics')
  }

  @Builder private statsPanel(scope: string) {
    if (scope === 'selected') {
      MaterialSection({ palette: this.palette, viewportId: 'checkin-detail-scroll', content: () => { this.detailStats(); } })
    } else {
      Column() { this.statsContent(scope) }.width('100%').borderRadius(18).backgroundColor(Materials.fallback(this.palette))
    }
  }

  @Builder private itemCard(id: string, quickActions: boolean) {
    Column({ space: 12 }) {
      Row({ space: 10 }) {
        Column({ space: 7 }) {
          Text(this.itemById(id).name).fontSize(17).fontWeight(FontWeight.Medium).fontColor(this.palette.text).width('100%').maxLines(2)
          Text((this.itemById(id).quota > 0 && this.itemById(id).quotaPinned ? '置顶 · ' : '') + this.frequencyLabel(this.itemById(id)) + ' · ' + this.itemStatus(this.itemById(id))).fontSize(12).fontColor(this.palette.textSoft).width('100%')
        }.layoutWeight(1)
        PlanerIcon({ icon: 'right', iconSize: 16, color: this.palette.textSoft })
      }.id('checkin-detail-' + id).width('100%').constraintSize({ minHeight: 44 }).alignItems(VerticalAlign.Center)
        .accessibilityGroup(true).accessibilityText(this.itemById(id).name + '，' + this.frequencyLabel(this.itemById(id)) +
          '，' + this.itemStatus(this.itemById(id)) + '，查看打卡详情')
        .onClick(() => this.openDetail(this.itemById(id)))
      if (quickActions && this.itemById(id).quota > 0 && this.canActToday(id)) {
        Row({ space: 10 }) {
          Text('今天 ' + this.quotaToday(this.itemById(id)) + ' 次').fontSize(14).fontColor(this.palette.text).layoutWeight(1)
          this.quotaButton('', 'checkin-quota-remove-' + id,
            () => this.removeQuota(this.itemById(id)), 44, 44, 14, 'minus', id)
          this.quotaButton('', 'checkin-quota-add-' + id,
            () => this.addQuota(this.itemById(id)), 52, 44, 14, 'plus', id)
        }.width('100%').alignItems(VerticalAlign.Center)
      } else if (quickActions && this.itemById(id).quota === 0 && this.canActToday(id)) {
        Row() {
          if (this.recordFor(id, this.today())?.status === 'ready' && this.recordFor(id, this.today())?.progress !== null) {
            Text('进度 ' + this.recordFor(id, this.today())?.progress + '%').fontSize(13).fontColor(this.palette.accent)
          }
          Blank().layoutWeight(1)
          CheckInToggleButton({ palette: this.palette, completed: this.completedToday(this.itemById(id)),
            pending: this.recordFor(id, this.today())?.status === 'pending', buttonId: 'checkin-complete-' + id,
            onToggle: () => this.toggleToday(id) })
        }.width('100%')
      }
    }.id('checkin-card-' + this.itemById(id).id).width('100%').padding(16).borderRadius(18)
      .backgroundColor(this.itemById(id).quota > 0 ? this.palette.panel : Materials.fallback(this.palette))
  }

  @Builder private errorBanner() {
    if (this.saveError) {
      Column({ space: 8 }) {
        Text(this.saveError).fontSize(13).fontColor(this.palette.danger).lineHeight(20).width('100%')
        this.smallButton('重试保存', 'checkin-retry-save', () => this.onRetrySave())
      }.id('checkin-save-error').width('100%').padding(14).backgroundColor(this.palette.dangerSoft).borderRadius(14)
    }
  }

  @Builder private emptyList() {
    Column({ space: 18 }) {
      Text('从一件小事开始').fontSize(20).fontWeight(FontWeight.Bold).fontColor(this.palette.text)
      this.smallButton('新建打卡', 'checkin-empty-create', () => this.openNew())
    }.width('100%').padding({ top: 38, bottom: 38, left: 12, right: 12 })
  }

  @Builder private allPlans() {
    Column({ space: 14 }) {
      if (this.active().length === 0 && this.paused().length === 0) { this.emptyList() }
      else {
        this.statsPanel('overall')
        if (this.plansByStart(false).length > 0) {
          this.sectionTitle('进行中', 'started')
          ForEach(this.plansByStart(false), (item: CheckInItem) => { this.itemCard(item.id, false) }, (item: CheckInItem): string => item.id)
        }
        if (this.plansByStart(true).length > 0) {
          this.sectionTitle('未开始', 'upcoming')
          ForEach(this.plansByStart(true), (item: CheckInItem) => { this.itemCard(item.id, false) }, (item: CheckInItem): string => item.id)
        }
        if (this.paused().length > 0) {
          this.sectionTitle('已暂停', 'paused')
          ForEach(this.paused(), (item: CheckInItem) => { this.itemCard(item.id, false) }, (item: CheckInItem): string => item.id)
        }
      }
    }.width('100%')
  }

  @Builder private restDay() {
    Column({ space: 8 }) {
      Stack() {
        PlanerIcon({ icon: 'calendar', iconSize: 27, color: this.palette.accentStrong })
      }.width(56).height(56).borderRadius(28).backgroundColor(this.palette.accentSoft).accessibilityLevel('no')
      Text('今天没有打卡安排').id('checkin-rest-title').fontSize(18).fontWeight(FontWeight.Bold)
        .fontColor(this.palette.text).textAlign(TextAlign.Center).margin({ top: 8 })
      Text(this.todayCaption()).id('checkin-rest-date').fontSize(13).fontColor(this.palette.textSoft)
      Button({ type: ButtonType.Normal }) {
        // 文字与标题、日期对齐，箭头只占用右侧预留空间，不参与文字居中。
        Stack({ alignContent: Alignment.End }) {
          Text('查看全部计划').id('checkin-view-all-text').fontSize(15).fontWeight(FontWeight.Medium)
            .fontColor(this.palette.accentStrong).textAlign(TextAlign.Center).padding({ left: 18, right: 18 })
          PlanerIcon({ icon: 'right', iconSize: 14, color: this.palette.accentStrong }).accessibilityLevel('no')
        }
      }.id('checkin-view-all').height(44).padding({ left: 12, right: 12 }).borderRadius(12)
        .backgroundColor(Color.Transparent).accessibilityText('查看全部计划').onClick(() => this.switchList(true))
    }.width('100%').padding({ top: 48, bottom: 28 }).id('checkin-rest-day')
  }

  @Builder private todayPlans() {
    Column({ space: 14 }) {
      if (this.todayStats.fixedDue || this.todayStats.quotaPlans) {
        this.todaySummary()
        ForEach(this.todayItems(), (item: CheckInItem) => { this.itemCard(item.id, true) }, (item: CheckInItem): string => item.id)
      } else if (this.active().length || this.paused().length) {
        this.restDay()
      } else {
        this.emptyList()
      }
    }.width('100%')
  }

  @Builder private overview() {
    Column({ space: 16 }) {
      this.errorBanner()
      CheckInFilter({ selectedMode: this.showAll ? 'all' : 'today', palette: this.palette,
        onSelect: (mode: string): void => this.switchList(mode === 'all') })
      Stack({ alignContent: Alignment.TopStart }) {
        if (this.showAll) {
          Column() { this.allPlans() }.width('100%').transition(this.listTransition())
        } else {
          Column() { this.todayPlans() }.width('100%').transition(this.listTransition())
        }
      }.width('100%').clip(true).id('checkin-plan-lists')
        .onSizeChange((_old: SizeOptions, size: SizeOptions): void => { this.listViewportWidth = Number(size.width); })
    }.width('100%').constraintSize({ maxWidth: 760 })
      .padding({ left: ResponsiveLayout.gutter(this.windowWidth), right: ResponsiveLayout.gutter(this.windowWidth), top: this.safeTop + 72, bottom: 110 + this.safeBottom })
        .onAreaChange((_old: Area, area: Area) => { this.headerMotion.setContent(Number(area.height)); this.headerMotion.read(this.overviewScroller); })
  }

  @Builder private menuLabel(icon: string, label: string, danger: boolean = false) {
    Row({ space: 12 }) {
      PlanerIcon({ icon: icon, iconSize: 18, color: danger ? this.palette.danger : this.palette.textSoft })
      Text(label).fontSize(15).fontColor(danger ? this.palette.danger : this.palette.text)
    }.width('100%').constraintSize({ minHeight: 46 }).justifyContent(FlexAlign.Center)
      // 线性图标比右侧四字标签轻。内容整体左移 2vp，整行热区保持不变。
      .padding({ left: 8, right: 12 })
  }

  @Builder private managementSection() {
    Menu() {
      MenuItemGroup() {
        MenuItem(this.menuLabel('edit', '编辑计划')).id('checkin-edit')
          .accessibilityText('编辑计划').onClick(() => this.editSelected())
        if (this.selected().quota > 0) {
          MenuItem(this.menuLabel('tune', this.selected().quotaPinned ? '取消置顶' : '置顶显示'))
            .id('checkin-quota-pinned').onClick(() => this.toggleQuotaPin(!this.selected().quotaPinned))
        }
        MenuItem(this.menuLabel(this.selected().paused ? 'play' : 'pause', this.selected().paused ? '恢复打卡' : '暂停打卡'))
          .id('checkin-pause-resume').accessibilityText(this.selected().paused ? '恢复打卡' : '暂停打卡')
          .onClick(() => this.pauseSelected())
      }
      MenuItemGroup() {
        MenuItem(this.menuLabel('archive', '结束打卡', true)).id('checkin-end').accessibilityText('结束打卡')
          .onClick(() => {
            this.confirmAction('CHECKIN_END', '结束这个打卡计划？',
              '结束后不再生成新的打卡周期，计划与已有记录会收入「历史打卡」，可在该页面恢复。', '已结束打卡计划，可在历史打卡中恢复');
          })
      }
    }.width(this.managementWidth())
  }

  @Builder private manageMenu() {
    Button({ type: ButtonType.Normal, stateEffect: false }) {
      PlanerIcon({ icon: 'more', iconSize: 22, color: this.palette.textSoft })
    }.id('checkin-management-toggle').width(44).height(44).padding(0).borderRadius(12)
      .attributeModifier(new PlanerControlModifier(this.palette)).accessibilityText('计划管理')
      .scale({ x: ButtonFeedback.scale(this.pressedButton, 'manage'), y: ButtonFeedback.scale(this.pressedButton, 'manage') })
      .onTouch((event: TouchEvent) => this.buttonTouch('manage', event))
      .onDisAppear(() => { if (this.pressedButton === 'manage') this.pressedButton = ''; })
      .bindMenu(this.managementSection(), { placement: Placement.BottomRight })
  }

  @Builder private detailHeader() {
    Row({ space: 8 }) {
      Column({ space: 4 }) {
        Text(this.selected().name).fontSize(21).fontWeight(FontWeight.Bold).fontColor(this.palette.text).width('100%')
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.splitStartLabel() ? this.frequencyLabel(this.selected()) : this.fullSubtitle()).fontSize(12)
          .fontColor(this.palette.textSoft).width('100%').id('checkin-detail-frequency')
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.splitStartLabel()) {
          Text(this.startLabel()).fontSize(12).fontColor(this.palette.textSoft).width('100%').id('checkin-detail-start')
        }
      }.layoutWeight(1).onSizeChange((_previous: SizeOptions, current: SizeOptions) => {
        this.detailTextWidth = Number(current.width);
      })
      if (!this.selected().deleted && !this.selected().endedDate) {
        MaterialButtonScope({ palette: this.palette, controlHeight: 44, radius: 12, content: () => { this.manageMenu(); } })
          .width(44).height(44)
      }
      IconButton({ icon: 'close', label: '关闭打卡详情', palette: this.palette, onTap: () => this.requestExit(() => this.closeSheet()) }).id('checkin-detail-close')
    }.width('100%').padding({ left: 20, right: 16, top: 18, bottom: 14 })
  }

  @Builder private modalHeader() {
    Row({ space: 12 }) {
      if (this.modal !== 'detail') {
        HistoryBackButton({ palette: this.palette, label: '返回打卡详情', buttonId: 'checkin-modal-back', onBack: () => this.requestBack() })
      }
      Column({ space: 4 }) {
        Text(this.modalTitle()).fontSize(21).fontWeight(FontWeight.Bold).fontColor(this.palette.text).width('100%').maxLines(2)
        Text(this.modalSubtitle()).fontSize(12).fontColor(this.palette.textSoft).width('100%').maxLines(2)
      }.layoutWeight(1)
      IconButton({ icon: 'close', label: '关闭打卡详情', palette: this.palette, onTap: () => this.requestExit(() => this.closeSheet()) }).id('checkin-modal-close')
    }.width('100%').padding({ left: 20, right: 16, top: 20, bottom: 14 })
  }

  @Builder private statusSection() {
    Column({ space: 8 }) {
      Row({ space: 10 }) {
        Column({ space: 5 }) {
          Text(this.heroTitle()).id('checkin-current-state').fontSize(18)
            .fontWeight(FontWeight.Bold).fontColor(this.palette.text).width('100%')
          if (this.heroSubtitle()) {
            Text(this.heroSubtitle()).fontSize(13).fontColor(this.palette.textSoft).width('100%')
              .maxLines(3).textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }.layoutWeight(1)
        CheckInAction({ palette: this.palette, label: this.heroLabel(), icon: this.heroIcon(),
          dateKey: this.progressKey || this.today(), buttonId: 'checkin-current-action',
          available: this.selected().paused || !this.selectedQuota.met,
          quiet: !this.selected().paused && (this.selectedQuota.met || this.focusedPeriod()[0]?.status === 'completed' ||
            (!this.selected().quota && !this.focusedPeriod().length)),
          repeatable: this.selected().quota > 0 && !this.selected().paused,
          onTap: () => this.heroAction() })
      }.width('100%')
      if (this.selected().quota > 0 && !this.selected().paused &&
        (this.selectedQuota.debtIn > 0 || this.quotaAllowed('', 'minus'))) {
        Divider().color(this.palette.border)
        Row({ space: 8 }) {
          if (this.selectedQuota.debtIn > 0) {
            Text('基础目标 ' + this.selectedQuota.base + ' 次，另含顺延 ' + this.selectedQuota.debtIn + ' 次')
              .fontSize(12).fontColor(this.palette.textSoft).layoutWeight(1)
          } else { Blank().layoutWeight(1) }
          if (this.quotaAllowed('', 'minus')) {
            Button('撤销一次', { type: ButtonType.Normal }).fontSize(14).height(42).borderRadius(10)
              .padding({ left: 6, right: 6 }).backgroundColor(Color.Transparent).fontColor(this.palette.textSoft)
              .id('checkin-quota-remove-detail').accessibilityText('撤销今天最近一次打卡')
              .onClick(() => this.removeQuota(this.selected()))
          }
        }.width('100%')
      }
    }.width('100%').padding({ left: 16, right: 16, top: 16, bottom: 14 })
  }

  @Builder private timelineHeading() {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 4 }) {
        Text('打卡时间线').layoutWeight(1).fontSize(16).fontWeight(FontWeight.Bold).fontColor(this.palette.text)
        Text('查看全部').fontSize(13).fontColor(this.palette.accentStrong)
        PlanerIcon({ icon: 'right', iconSize: 13, color: this.palette.accentStrong })
      }.width('100%')
    }.id('checkin-open-timeline').width('100%').height(46).borderRadius(10).padding(0)
      .backgroundColor(Color.Transparent).accessibilityText('查看完整打卡时间线')
      .onClick(() => this.openTimeline())
  }

  @Builder private recordMark(key: string) {
    Stack() {
      if (this.timelineRecord(key).status === 'completed') {
        PlanerIcon({ icon: 'check', iconSize: 11, color: CheckInInk.completed(this.palette) })
      } else if (key < this.today()) {
        SymbolGlyph($r('sys.symbol.clock')).fontSize(14).fontColor([CheckInInk.missed(this.palette)])
      } else {
        Row().width(9).height(9).borderRadius(5).borderWidth(1.5).borderColor(this.palette.accent)
      }
    }.width(18).height(18).borderRadius(9).accessibilityLevel('no')
      .backgroundColor(this.timelineRecord(key).status === 'completed' ? this.palette.successSoft : Color.Transparent)
  }

  @Builder private recordRow(key: string) {
    Row({ space: 6 }) {
      Row({ space: 10 }) {
        this.recordMark(key)
        Column({ space: 4 }) {
          Text(this.shortDay(key) + (key === this.today() ? '  今天' : '  周' + '日一二三四五六'.charAt(fromKey(key).getDay())))
            .fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette.text)
          if (this.snapshotContentText(key) !== this.selected().name || this.selected().autoIncrement) {
            Text(this.snapshotContentText(key)).fontSize(12).fontColor(this.palette.textSoft).width('100%')
              .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      }.layoutWeight(1).constraintSize({ minHeight: 52 }).accessibilityGroup(true)
        .accessibilityText(key + '，' + this.snapshotContentText(key) + '，查看当日记录')
        .onClick(() => this.openTimeline(key))
      Column({ space: 3 }) {
        Text(this.previewLabel(key)).fontSize(14).fontWeight(FontWeight.Medium)
          .fontColor(this.timelineRecord(key).status === 'completed' ? CheckInInk.completed(this.palette) : this.palette.accentStrong)
        if (this.timelineRecord(key).completedAt) {
          Text(this.previewTime(key)).fontSize(12).fontColor(this.palette.textSoft)
        }
      }.alignItems(HorizontalAlign.End).justifyContent(FlexAlign.Center).constraintSize({ minWidth: 58, minHeight: 48 })
        .id('checkin-preview-action-' + key).accessibilityGroup(true).accessibilityText(key + '，' + this.previewLabel(key))
        .onClick(() => this.previewAction(key))
    }.id('checkin-record-' + key).width('100%').padding({ top: 4, bottom: 4 })
  }

  @Builder private quotaWindowRow(w: CheckInQuotaWindow) {
    Row({ space: 8 }) {
      Column({ space: 5 }) {
        Text(this.windowLabel(w)).fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.palette.text)
        Text(w.target ? w.completed + ' / ' + w.target + ' 次' + (w.debtIn ? ' · 含顺延 ' + w.debtIn + ' 次' : '') :
          w.base + ' 次').fontSize(13).fontColor(this.palette.textSoft)
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      Text(this.windowStatus(w)).fontSize(13)
        .fontColor(w.met ? CheckInInk.completed(this.palette) : (w.end < this.today() ? CheckInInk.missed(this.palette) : this.palette.textSoft))
      PlanerIcon({ icon: 'right', iconSize: 13, color: this.palette.textSoft })
    }.width('100%').constraintSize({ minHeight: 58 }).padding({ top: 6, bottom: 6 })
      .id('checkin-window-' + w.start).accessibilityGroup(true).onClick(() => {
        this.openTimeline(w.start <= this.today() && w.end >= this.today() ? this.today() :
          (w.start < this.selected().startDate ? this.selected().startDate : w.start));
      })
  }

  @Builder private timelinePreview() {
    Column() {
      this.timelineHeading()
      if (this.selected().quota > 0) {
        ForEach(this.quotaPreview(), (entry: CheckInQuotaWindow) => {
          this.quotaWindowRow(entry)
        }, (entry: CheckInQuotaWindow): string => entry.start + ':' + entry.end + ':' + entry.completed + ':' +
          entry.target + ':' + entry.base + ':' + entry.debtIn + ':' + this.windowStatus(entry))
        if (!this.quotaPreview().length) { this.emptyHistory() }
      } else {
        ForEach(this.adjacentPeriods(), (entry: CheckInRecord) => {
          this.recordRow(entry.key)
        }, (entry: CheckInRecord): string => entry.itemId + ':' + entry.key)
        if (!this.adjacentPeriods().length) { this.emptyHistory() }
        if (this.selectedStats.missedDates.length) {
          Divider().color(this.palette.border)
          Button({ type: ButtonType.Normal }) {
            Row({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.clock')).fontSize(15).fontColor([CheckInInk.missed(this.palette)])
              Text('还有 ' + this.selectedStats.missedDates.length + ' 天可补卡').fontSize(14).fontColor(this.palette.accentStrong)
              PlanerIcon({ icon: 'right', iconSize: 13, color: this.palette.accentStrong })
            }
          }.height(44).width('100%').id('checkin-backfill').borderRadius(10).backgroundColor(Color.Transparent)
            .onClick(() => this.openBackfill())
        }
      }
    }.width('100%').padding({ left: 16, right: 16, top: 6, bottom: 8 })
  }

  @Builder private emptyHistory() {
    Text('暂无其他打卡记录').fontSize(14).fontColor(this.palette.textSoft).width('100%').padding({ top: 10, bottom: 16 })
  }

  @Builder private quotaButtonContent(label: string, id: string, tap: () => void, fontSize: number, width: number, height: number, kind: string, planId: string) {
    Row() {
      Button({ type: ButtonType.Normal, stateEffect: false }) {
        if (kind === 'plus') {
          Image($r('app.media.plus')).width(20).height(20).fillColor(this.palette.accent).draggable(false).accessibilityLevel('no')
        } else if (kind === 'minus' && !label) {
          Image($r('app.media.minus')).width(18).height(18).fillColor(this.palette.textSoft).draggable(false).accessibilityLevel('no')
        } else {
          Text(label).fontSize(fontSize).minFontSize(11).maxFontSize(fontSize).maxLines(1)
            .fontColor(kind === 'minus' ? this.palette.textSoft : this.palette.accent)
        }
      }.id(id).width('100%').height('100%').padding(0).borderRadius(12)
        .attributeModifier(new PlanerControlModifier(this.palette, false))
        .enabled(this.quotaAllowed(planId, kind)).opacity(this.quotaAllowed(planId, kind) ? 1 : 0.38)
        .accessibilityText(kind === 'plus' ? '记录一次打卡' : (kind === 'minus' ? '撤销今天最后一次打卡' : label))
        .onClick(tap)
    }.width('100%').height('100%').justifyContent(FlexAlign.Center).alignItems(VerticalAlign.Center)
  }

  @Builder private quotaButton(label: string, id: string, tap: () => void, width: number, height: number,
    fontSize: number = 14, kind: string = '', planId: string = '') {
    MaterialButtonScope({ palette: this.palette, controlHeight: height,
      content: () => { this.quotaButtonContent(label, id, tap, fontSize, width, height, kind, planId); } })
      .width(width).height(height)
  }

  @Builder private sheetDetailBodyHeader() {
      this.detailHeader()
  }

  @Builder private sheetDetailBodyScroll(topInset: () => number) {
      Scroll(this.detailScroller) {
        Column({ space: 14 }) {
          this.errorBanner()
          if (this.actionError) Text(this.actionError).fontSize(13).fontColor(this.palette.danger).width('100%')
          MaterialSection({ palette: this.palette, viewportId: 'checkin-detail-scroll', content: () => { this.statusSection(); } })
          this.statsPanel('selected')
          MaterialSection({ palette: this.palette, viewportId: 'checkin-detail-scroll', content: () => { this.timelinePreview(); } })
        }.width('100%').padding({ left: 16, right: 16, top: topInset() + 4, bottom: 24 }).constraintSize({ maxWidth: 680 })
      }.id('checkin-detail-scroll').width('100%').layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Auto).edgeEffect(EdgeEffect.Spring)
        .onDidScroll(() => EditorMaterialRefresh.request(this.getUIContext()))
        .onAreaChange(() => EditorMaterialRefresh.request(this.getUIContext()))
  }

  @Builder private detailBody() {
    Column() {
      SheetScrollFrame({ palette: this.palette, fadeTail: 6, viewportId: 'checkin-detail-scroll',
        header: () => { this.sheetDetailBodyHeader(); }, content: (topInset: () => number) => { this.sheetDetailBodyScroll(topInset); } }).width('100%').layoutWeight(1)
    }.width('100%').height('100%')
  }

  @Builder private primaryButton(title: string, id: string, tap: () => void) {
    Button(title, { type: ButtonType.Normal, stateEffect: false }).id(id).width('100%').height(46).borderRadius(12).fontSize(16)
      .fontColor(this.palette.accent).attributeModifier(new PlanerControlModifier(this.palette, true))
      .scale({ x: ButtonFeedback.scale(this.pressedButton, id), y: ButtonFeedback.scale(this.pressedButton, id) })
      .onTouch((event: TouchEvent) => this.buttonTouch(id, event)).onClick(() => this.tapButton(tap))
  }

  @Builder private rangeSection() {
    Column({ space: 18 }) {
      Text('上一期内容').fontSize(13).fontColor(this.palette.textSoft).width('100%')
      Text(this.previousName()).fontSize(18).fontColor(this.palette.text).lineHeight(26).width('100%')
      Divider().color(this.palette.border)
      Text('本期名称').fontSize(14).fontColor(this.palette.text).width('100%')
      TextArea({ text: this.draftName, placeholder: '填写本期打卡名称' }).id('checkin-confirm-name').height(110).padding(12).maxLength(120)
        .onFocus(() => this.focusInput('checkin-confirm-name')).onBlur(() => this.blurInput('checkin-confirm-name'))
        .fontSize(16).fontColor(this.palette.text).backgroundColor(Materials.input(this.palette)).borderRadius(12)
        .onChange((value: string) => { this.draftName = value; this.actionError = ''; })
    }.width('100%').padding(16)
  }

  @Builder private sheetRangeBodyHeader() {
      this.modalHeader()
  }

  @Builder private sheetRangeBodyScroll(topInset: () => number) {
      Scroll(this.rangeScroller) {
        Column() {
          MaterialSection({ palette: this.palette, viewportId: 'checkin-range-scroll', content: () => {
            this.rangeSection()
          } })
        }.width('100%').padding({ left: 20, right: 20, top: topInset() + 20, bottom: 20 }).constraintSize({ maxWidth: 680 })
      }.id('checkin-range-scroll').width('100%').layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Auto).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        .onDidScroll(() => EditorMaterialRefresh.request(this.getUIContext()))
        .onAreaChange(() => { this.scheduleFocusedInputScroll(); EditorMaterialRefresh.request(this.getUIContext()); })
  }

  @Builder private rangeBody() {
    Column() {
      SheetScrollFrame({ palette: this.palette, viewportId: 'checkin-range-scroll',
        header: () => { this.sheetRangeBodyHeader(); }, content: (topInset: () => number) => { this.sheetRangeBodyScroll(topInset); } }).width('100%').layoutWeight(1)
      Column({ space: 10 }) {
        if (this.actionError) Text(this.actionError).id('checkin-range-error').fontSize(13).fontColor(this.palette.danger).width('100%')
        MaterialButtonScope({ palette: this.palette, controlHeight: 46,
          content: () => { this.primaryButton('确认并生成', 'checkin-confirm-range', () => this.generate()); } }).width('100%').height(46)
        Button('暂不', { type: ButtonType.Normal, stateEffect: false }).id('checkin-range-later').width('100%').height(44).fontSize(14)
          .fontColor(this.palette.textSoft).backgroundColor(Color.Transparent).onClick(() => this.backToDetail())
      }.width('100%').padding({ left: 20, right: 20, top: 12, bottom: 18 }).constraintSize({ maxWidth: 680 })
    }.width('100%').height('100%')
  }

  @Builder private subpageBody() {
    if (this.modal === 'timeline') {
      CheckInBackfill({ data: this.data, itemId: this.selectedId, palette: this.palette, initialDate: this.recordKey,
        nextDate: this.nextAdvanceDate(), missedDates: this.selectedStats.missedDates, scroller: this.timelineScroller,
        draftGuard: this.draftGuard, saveError: this.saveError, onRetrySave: () => this.onRetrySave(),
        onTimelineReturn: (restore: (() => void) | undefined): void => { this.returnWithinTimeline = restore; },
        onBack: () => this.requestBack(), onClose: () => this.requestExit(() => this.closeSheet()),
        onComplete: (key: string, name: string): string => this.backfill(key, name),
        onAdvance: (key: string): string => this.advance(key),
        onRecord: (action: AppAction, message: string): string => this.dispatch(action, message),
        onInputFocus: (id: string): void => this.focusInput(id), onInputBlur: (id: string): void => this.blurInput(id),
        onViewportChange: (): void => this.scheduleFocusedInputScroll() })
    } else if (this.modal === 'editor') {
      CheckInEditor({ item: this.editorItem, data: this.data, palette: this.palette, scroller: this.editorScroller,
        windowWidth: this.windowWidth, optionKeyboardInset: this.sheetInset(true),
        onOptionsChange: (open: boolean): void => {
          this.editorOptionsOpen = open;
          this.updateKeyboardInset();
        },
        isSubpage: !!this.selectedId, draftGuard: this.draftGuard, progressKey: this.progressKey, onBack: () => this.requestBack(),
        onInputFocus: (id: string): void => this.focusInput(id), onInputBlur: (id: string): void => this.blurInput(id),
        onViewportChange: (): void => this.scheduleFocusedInputScroll(),
        onReveal: (id: string, switching?: boolean) => this.revealSection(id, true, switching),
        onCancelReveal: () => this.cancelReveal(), onRevealStop: () => { this.revealingEditor = false; },
        onSave: (item: CheckInItem, progress?: number | null, progressKey?: string): string => this.saveItem(item, progress, progressKey),
        onClose: () => this.requestExit(() => this.closeSheet()) })
    } else if (this.modal === 'range') {
      this.rangeBody()
    }
  }

  // 页内含实时背景采样材质，不能在进退场时切成整页离屏缓存再切回。
  // 否则旧页按钮会先丢背板，新页材质会等缓存解除才出现。
  @Builder private modalBody() {
    Stack({ alignContent: Alignment.TopStart }) {
      if (this.selectedId) {
        Column() {
          this.detailBody()
        }.width('100%').height('100%')
          .translate({ x: -0.2 * this.modalProgress * this.modalTravel }).opacity(1 - this.modalProgress)
          .renderGroup(false)
          .hitTestBehavior(this.modal === 'detail' && !this.navigationMoving ? HitTestMode.Default : HitTestMode.None)
          .accessibilityLevel(this.modal === 'detail' && !this.navigationMoving ? 'auto' : 'no-hide-descendants')
      }
      if (this.modal !== 'detail') {
        Column() { this.subpageBody() }.width('100%').height('100%')
          .translate({ x: this.selectedId ? (1 - this.modalProgress) * this.modalTravel : 0 })
          .renderGroup(false)
          .hitTestBehavior(this.navigationMoving ? HitTestMode.None : HitTestMode.Default)
          .accessibilityLevel(this.navigationMoving ? 'no-hide-descendants' : 'auto')
      }
    }.width('100%').height('100%').clip(true)
      .onSizeChange((_old: SizeOptions, size: SizeOptions): void => {
        const width = Number(size.width);
        if (Number.isFinite(width) && width > 0) this.modalWidth = width;
      })
  }

  @Builder private sheetContent() {
    Column() {
      Column() { this.modalBody() }.width('100%').layoutWeight(1)
    }.id('checkin-sheet-root').width('100%').height('100%').padding({ bottom: this.sheetInset(false) })
      .onAppear(() => this.startKeyboardObserver())
      .onDisAppear(() => this.stopKeyboardObserver())
      .onAreaChange((_old: Area, area: Area): void => this.updateSheetArea(area))
  }

  @Builder private materialSheet() {
    SheetMaterialSurface({ palette: this.palette, content: () => { this.sheetContent(); } })
  }

  private headerStyle(): HdsNavigationTitleBarStyle {
    return { backgroundStyle: { backgroundColor: Color.Transparent },
      contentStyle: { titleStyle: { mainTitleColor: this.palette.text } } };
  }

  @Builder private fixedHeader() {
    Row({ space: 12 }) {
      Column() {
      Text('打卡').id('checkin-title').fontSize(24).fontWeight(FontWeight.Bold).fontColor(this.palette.text).width('100%')
        .scale({ x: this.headerMotion.titleScale(24), y: this.headerMotion.titleScale(24), centerX: 0 })
        .translate({ y: this.headerMotion.translateY() })
      }.id('lens-title-checkin').layoutWeight(1).alignItems(HorizontalAlign.Start).clip(false)
        .scale({ x: this.headerMotion.minimumScale, y: this.headerMotion.minimumScale, centerX: 0 })
      Stack() {
        IconButton({ icon: 'plus', label: '新增打卡', tone: 'accent', palette: this.palette, onTap: () => this.openNew() }).id('checkin-create')
      }.width(44).height(44).clip(false)
        .scale({ x: this.headerMotion.bounceScale(), y: this.headerMotion.bounceScale() })
        .translate({ y: this.headerMotion.translateY() })
    }.width('100%').height(56).padding({ left: ResponsiveLayout.gutter(this.windowWidth), right: ResponsiveLayout.gutter(this.windowWidth) })
  }

  build() {
    HdsNavigation() {
      Scroll(this.overviewScroller) { this.overview() }.id('checkin-overview-scroll').width('100%').height('100%')
        .align(Alignment.Top).scrollBar(BarState.Auto).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).clip(false)
        .onAreaChange((_old: Area, area: Area) => { this.headerMotion.setViewport(Number(area.height)); this.headerMotion.read(this.overviewScroller); })
        .onTouch((event: TouchEvent) => this.headerMotion.touch(event.type))
        .onWillScroll((_x: number, _y: number, _state: ScrollState, source: ScrollSource) => { if (this.sheetShown) this.headerMotion.resetFeedback(); else this.headerMotion.source(source); })
        .onDidScroll(() => { if (this.sheetShown) this.headerMotion.resetFeedback(); else this.headerMotion.read(this.overviewScroller, this.getUIContext(), Motion.titleMinimum()); })
        .onScrollStop(() => this.headerMotion.stop())
        .onDisAppear(() => this.headerMotion.disappear())
        .onVisibleAreaChange([0], (visible: boolean) => { if (!visible) this.headerMotion.disappear(); })
    }.width('100%').height('100%').backgroundColor(Color.Transparent)
      .mode(NavigationMode.Stack).hideBackButton(true).hideToolBar(true)
      .titleBar({ avoidLayoutSafeArea: true, enableComponentSafeArea: false,
        style: {
          systemMaterialEffect: { materialType: hdsMaterial.MaterialType.ADAPTIVE, materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          // 固定的原生渐变独立于列表的滑动状态，滚动回调仅驱动标题动效。
          scrollEffectOpts: { enableScrollEffect: false, scrollEffectType: ScrollEffectType.GRADIENT_BLUR },
          originalStyle: this.headerStyle() },
        content: { title: { mainTitle: '' }, stackBuilder: () => { this.fixedHeader(); } }
      }).withTheme({ enableThemeColorMode: true }).titleMode(HdsNavigationTitleMode.MINI)
      .bindSheet($$this.sheetShown, this.materialSheet(), Materials.sheet(this.palette, {
        height: '90%', width: ResponsiveLayout.sheetWidth(this.windowWidth, false),
        preferType: this.windowWidth >= 600 ? SheetType.CENTER : SheetType.BOTTOM,
        showClose: false, dragBar: false, keyboardAvoidMode: SheetKeyboardAvoidMode.NONE,
        radius: { topLeft: 24, topRight: 24, bottomLeft: this.windowWidth >= 600 ? 24 : 0, bottomRight: this.windowWidth >= 600 ? 24 : 0 },
        onWillDismiss: (action: DismissSheetAction): void => this.dismissSheet(action),
        onDisappear: (): void => this.sheetDisappeared()
      }))
  }
}
