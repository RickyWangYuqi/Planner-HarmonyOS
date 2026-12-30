import { KeyboardAvoidMode as PageKeyboardAvoidMode, promptAction } from '@kit.ArkUI';
import { deviceInfo } from '@kit.BasicServicesKit';
import { CheckInOptionKind, CheckInOptions } from './CheckInOptions';
import { CheckInNextName } from './CheckInNextName';
import { SheetMaterialSurface } from './SheetMaterialSurface';
import { ResponsiveLayout } from '../theme/ResponsiveLayout';
import { SheetScrollFrame } from './SheetScrollFrame';
import { AppData } from '../model/PlanerModel';
import { CheckInItem, CheckInFrequency, CheckInNamePattern, CheckInRecord } from '../model/CheckInModel';
import { validDate, validateCheckIn, parseCheckInName, formatCheckInName, nextCheckInName, checkInEditableRecord, removedCheckInProgress, removedQuotaSwitchTasks } from '../model/CheckInEngine';
import { todayKey, realDateOf, fromKey, formatMonthDay } from '../model/PlanerEngine';
import { DraftGuard } from './DraftGuard';
import { Palette } from '../theme/Theme';
import { Materials, Motion, PlanerControlModifier, ButtonFeedback } from '../theme/Appearance';
import { MaterialButtonScope } from './MaterialButtonScope';
import { MaterialSection, EditorMaterialRefresh } from './MaterialSection';
import { IconButton } from './IconButton';
import { PlanerIcon } from './PlanerIcon';
import { HistoryBackButton } from './HistoryBackButton';

@Component
export struct CheckInEditor {
  @Prop item: CheckInItem = new CheckInItem();
  @Prop @Watch('progressTargetChanged') data: AppData = new AppData();
  @Prop palette: Palette = new Palette();
  @Prop isSubpage: boolean = false;
  @Prop windowWidth: number = 0;
  @Prop optionKeyboardInset: number = 0;
  onOptionsChange: (open: boolean) => void = (): void => {};
  // 从某条历史日程进入详情时，本期进度只作用于该期快照，而不是今天 / 下一有效周期。
  @Prop progressKey: string = '';
  draftGuard: DraftGuard | undefined = undefined;
  private stopWatching: (() => void) | undefined = undefined;
  onBack: () => void = (): void => {};
  onSave: (item: CheckInItem, progress?: number | null, progressKey?: string) => string = (): string => '';
  onClose: () => void = (): void => {};
  scroller: Scroller = new Scroller();
  onInputFocus: (id: string) => void = (): void => {};
  onInputBlur: (id: string) => void = (): void => {};
  onViewportChange: () => void = (): void => {};
  onReveal: (id: string, switching?: boolean) => void = (): void => {};
  onCancelReveal: () => void = (): void => {};
  onRevealStop: () => void = (): void => {};
  private layoutRevision: number = 0;
  @State private switchingMinHeight: number = 0;
  private touchingScroll: boolean = false;
  @State private name: string = '';
  @State private progressEnabled: boolean = false;
  @State private progressValue: number = 0;
  @State private progressDate: string = '';
  private progressDirty: boolean = false;
  private submitted: boolean = false;
  private confirmingChange: boolean = false;
  private editorSession: number = 0;
  private readonly progressStops: number[] = [0, 25, 50, 75, 100];
  @State private selectedGroup: string = '';
  @State private groupTouched: boolean = false;
  @State private draftGroups: string[] = [];
  @State private creatingGroup: boolean = false;
  @State private groupName: string = '';
  @State @Watch('scheduleChanged') private startDate: string = '';
  @State @Watch('scheduleChanged') private frequency: CheckInFrequency = 'daily';
  @State @Watch('scheduleChanged') private weekdays: number[] = [];
  @State @Watch('scheduleChanged') private monthDays: number[] = [];
  @State @Watch('scheduleChanged') private quotaMode: boolean = false;
  @State private quota: number = 3;
  @State private optionsVisible: boolean = false;
  private stepDialog: promptAction.DialogController | undefined = undefined;
  private stepChangedKeyboardMode: boolean = false;
  private stepClosing: boolean = false;
  @State private panelBodyLimit: number = 450;
  private optionsActive: boolean = false;
  private optionKind: CheckInOptionKind = 'frequency';
  private optionSource: CheckInItem = new CheckInItem();
  private weeklyTarget: string = '3';
  private monthlyTarget: string = '3';
  @State private carryOver: boolean = false;
  @State private quotaPinned: boolean = true;
  // 原生开关会先写入自己的值。单独接收这一步，草稿和布局仍只读取校验后的 autoIncrement。
  @State private incrementSwitch: boolean = false;
  @State private autoIncrement: boolean = false;
  @State private step: string = '1';
  @State private error: string = '';
  @State private pressedButton: string = '';
  private readonly weekOrder: number[] = [1, 2, 3, 4, 5, 6, 0];

  aboutToAppear(): void {
    this.editorSession++; this.confirmingChange = false;
    this.submitted = false;
    this.name = this.item.name;
    const record = this.progressRecord();
    this.progressEnabled = !!record && (record.progress !== null || record.status === 'completed');
    this.progressValue = record ? (record.progress !== null ? record.progress : (record.status === 'completed' ? 100 : 0)) : 0;
    this.progressDirty = false;
    this.selectedGroup = this.item.group || '';
    this.groupTouched = false; this.draftGroups = []; this.creatingGroup = false; this.groupName = '';
    this.startDate = this.item.startDate || todayKey();
    this.frequency = this.item.frequency;
    this.weekdays = this.item.weekdays.slice(); this.monthDays = this.item.monthDays.slice();
    this.quotaMode = this.item.quota > 0;
    this.quota = this.item.quota > 0 ? this.item.quota : 3;
    this.weeklyTarget = this.frequency === 'weekly' ? this.quota.toString() : '3';
    this.monthlyTarget = this.frequency === 'monthly' ? this.quota.toString() : '3';
    this.carryOver = this.item.carryOver === true;
    this.quotaPinned = this.item.quotaPinned !== false;
    this.setAutoIncrement(this.item.id ? this.item.autoIncrement : false);
    const pattern = parseCheckInName(this.name);
    this.step = this.item.id ? this.item.step.toString() : (pattern.valid ? pattern.step.toString() : '1');
    this.progressTargetChanged();
    const initial = this.draftState();
    const progress = this.progressEnabled ? this.progressValue : -1;
    this.stopWatching = this.draftGuard?.watch((): boolean => !this.submitted &&
      (initial !== this.draftState() || (this.progressDirty && progress !== (this.progressEnabled ? this.progressValue : -1))));
  }

  private draftState(): string {
    const days = this.frequency === 'weekly' ? this.weekdays : this.monthDays;
    const rule = this.frequency === 'daily' ? '' : (this.quotaMode ?
      'quota:' + this.quota + ':' + this.carryOver + ':' + this.quotaPinned :
      days.slice().sort((a: number, b: number): number => a - b).join(','));
    return JSON.stringify([this.name.trim(), this.startDate.trim(), this.frequency, rule, this.selectedGroup,
      this.creatingGroup ? this.groupName.trim() : '', this.autoIncrement ? 'step:' + this.step : '']);
  }

  aboutToDisappear(): void {
    this.layoutRevision++;
    if (this.stepDialog && !this.stepClosing) this.closeOptions();
    if (this.optionsActive) this.optionsDisappeared();
    this.editorSession++; this.stopWatching?.(); this.pressedButton = ''; this.onInputBlur('checkin-group-name');
  }

  private pattern(): CheckInNamePattern { return parseCheckInName(this.name.trim()); }

  private candidate(): CheckInItem {
    const result = this.item.clone();
    result.name = this.name.trim(); result.goal = ''; result.notes = '';
    // 关闭分组显示时保留原归属；未操作选择时跟随外部删组或修改，避免保存旧草稿复活分组。
    result.group = this.data.settings.showGroups ? this.currentGroup() : this.latestGroup();
    result.startDate = this.startDate.trim(); result.frequency = this.frequency;
    result.weekdays = this.weekdays.slice(); result.monthDays = this.monthDays.slice();
    result.quota = this.frequency !== 'daily' && this.quotaMode ? this.quota : 0;
    result.carryOver = result.quota > 0 && this.carryOver;
    result.quotaPinned = this.quotaPinned;
    result.autoIncrement = this.autoIncrement; result.step = this.numberValue(this.step);
    result.count = result.step; result.incrementMode = 'segment'; result.confirmNext = false;
    // 未手改的数字随后台新进度前进；改前后缀不应把跨日更新后的数字退回旧值。
    const latest = this.data.checkIns.find((item: CheckInItem): boolean => item.id === this.item.id);
    if (latest) {
      const original = parseCheckInName(this.item.name);
      const draft = parseCheckInName(result.name);
      const current = parseCheckInName(latest.name);
      if (result.name === this.item.name.trim()) result.name = latest.name;
      else if (original.valid && draft.valid && current.valid && original.mode === draft.mode && current.mode === draft.mode &&
        original.start === draft.start && original.end === draft.end) {
        result.name = formatCheckInName(draft, current.start, current.end);
      }
    }
    const pattern = parseCheckInName(result.name);
    result.useRange = pattern.valid && pattern.mode === 'range';
    if (pattern.valid) { result.rangeStart = pattern.start; result.rangeEnd = pattern.end; }
    return result;
  }

  // 指定期数只在已有快照、未待确认且不晚于真实今天时生效；否则回退到今天 / 下一有效周期。
  private progressRecordFor(source: CheckInItem): CheckInRecord | undefined {
    if (source.quota > 0) return undefined;
    // 手改的草稿跨午夜后仍对应原先显示的周期。用户主动改期时继续使用新节律。
    const key = this.progressDirty && this.progressDate && this.progressDate < realDateOf(this.data) ?
      this.progressDate : this.progressKey;
    if (key) {
      const existing = this.data.checkInRecords.find((record: CheckInRecord): boolean =>
        record.itemId === source.id && record.key === key);
      if (existing && existing.status !== 'pending' && key <= realDateOf(this.data)) {
        // 首页点进的今日待办在修改规则后可能从未来开始。历史期与今日已完成快照仍固定在原日期。
        if (existing.key === realDateOf(this.data) && existing.status !== 'completed') {
          return checkInEditableRecord(this.data, source);
        }
        return CheckInRecord.copy(existing);
      }
    }
    return checkInEditableRecord(this.data, source);
  }

  private progressRecord(): CheckInRecord | undefined {
    return this.progressRecordFor(this.candidate());
  }

  private scheduleChanged(): void {
    // 只在已提示错误时重新校验，切换规则后不保留上一种频率的提示。
    if (this.error) this.error = this.validateDraft();
    this.progressTargetChanged();
  }

  private progressTargetChanged(): void {
    const record = this.progressRecord();
    this.progressDate = this.item.id && record ? record.key : '';
    // 未手改的数值跟随有效周期与外部写回，不能把昨日百分比显示为新首期进度。
    if (this.progressDirty) return;
    this.progressEnabled = !!record && (record.progress !== null || record.status === 'completed');
    this.progressValue = record ? (record.progress !== null ? record.progress : (record.status === 'completed' ? 100 : 0)) : 0;
  }

  private changeProgressEnabled(enabled: boolean): void {
    if (this.progressEnabled === enabled) return;
    this.animateLayout(() => { this.progressEnabled = enabled; this.progressDirty = true; });
  }

  private changeProgress(value: number): void {
    this.progressValue = Math.max(0, Math.min(100, Math.round(value)));
    this.progressDirty = true;
  }

  private numberValue(value: string): number { return value.trim().length === 0 ? Number.NaN : Number(value); }

  private changeName(value: string): void {
    const previous = this.pattern();
    this.name = value; this.error = '';
    const pattern = this.pattern();
    // 数字或模式变化时重新识别步长；只改前后缀保留用户调整过的数量。
    if (pattern.valid && (!previous.valid || pattern.mode !== previous.mode || pattern.start !== previous.start || pattern.end !== previous.end)) {
      this.step = pattern.step.toString();
    }
  }

  private cancelReveal(): void {
    this.layoutRevision++;
    this.onCancelReveal();
  }

  // 滚动区外层保留旧范围，内层始终按真实内容测量。手指接管时不能提前移除
  // 保留高度，否则 Scroll 会在触点下把内容瞬间夹到新的底部。
  private settleScrollRange(): void {
    if (!this.switchingMinHeight || this.touchingScroll) return;
    const ui = this.getUIContext();
    const viewport = ui.getFrameNodeById('checkin-editor-scroll');
    const body = ui.getFrameNodeById('checkin-editor-body');
    const offset = this.scroller.offset();
    if (viewport?.isAttached() && body?.isAttached() && offset) {
      const limit = Math.max(0, ui.px2vp(body.getMeasuredSize().height - viewport.getMeasuredSize().height));
      if (offset.yOffset > limit + 1) {
        this.onReveal('checkin-editor-body', true);
        return;
      }
    }
    this.switchingMinHeight = 0;
  }

  private scrollTouch(type: TouchType): void {
    if (type === TouchType.Down) {
      this.touchingScroll = true;
      this.cancelReveal();
    } else if (type === TouchType.Up || type === TouchType.Cancel) {
      this.touchingScroll = false;
      this.settleScrollRange();
    }
  }

  private animateLayout(change: () => void, keepRange: boolean = false): void {
    this.cancelReveal();
    const revision = this.layoutRevision;
    const ui = this.getUIContext();
    // 应用较短的摘要或隐藏进度时，等偏移回到实际范围再释放保留高度。
    if (keepRange || this.switchingMinHeight) {
      const viewport = ui.getFrameNodeById('checkin-editor-scroll');
      if (viewport?.isAttached()) {
        const offset = this.scroller.offset();
        if (offset && offset.yOffset > 0) {
          this.switchingMinHeight = Math.ceil(ui.px2vp(viewport.getMeasuredSize().height) + offset.yOffset);
        }
      }
    }
    const animation = Motion.spring();
    animation.onFinish = (): void => {
      if (revision !== this.layoutRevision) return;
      this.settleScrollRange();
      this.viewportChanged();
    };
    ui.animateTo(animation, change);
    if (this.switchingMinHeight) this.onReveal('checkin-editor-body', true);
    EditorMaterialRefresh.request(ui);
  }

  private viewportChanged(): void {
    this.onViewportChange();
    EditorMaterialRefresh.request(this.getUIContext());
  }

  private ruleChangeHint(): string {
    if (!this.item.id || this.item.quota <= 0 || this.quotaMode) return '';
    const recorded = this.data.checkInRecords.some(record => record.itemId === this.item.id &&
      record.key === realDateOf(this.data) && record.count > 0);
    return recorded ? '今天已记的次数会保留，明天起按新规则安排日程。' : '';
  }

  private ruleChangeWarning(candidate: CheckInItem): string {
    const removed = removedCheckInProgress(this.data, candidate);
    const messages: string[] = [];
    const tasks = removedQuotaSwitchTasks(this.data, candidate);
    if (tasks > 0) messages.push('改为按次数打卡将移除 ' + tasks + ' 条关联日程。');
    if (removed.length) {
      const first = removed[0];
      messages.push(removed.length > 1 ?
        '将移除 ' + removed.length + ' 期的未完成进度，包括 ' + first.key + ' 的 ' + first.progress + '%。' :
        '将移除 ' + first.key + ' 的 ' + first.progress + '% 进度。');
    }
    if (candidate.quota > 0 && this.progressDirty && this.progressEnabled && this.progressValue > 0) {
      messages.push('按次数打卡不会保存刚填写的 ' + this.progressValue + '% 进度。');
    }
    return messages.join('');
  }

  private async save(): Promise<void> {
    if (this.submitted || this.confirmingChange || this.optionsActive) return;
    if (this.data.settings.showGroups && this.creatingGroup && this.groupName.trim()) this.createGroup();
    const candidate = this.candidate();
    this.error = this.validateDraft();
    if (this.error) {
      if (this.error.includes('开始日期')) {
        this.openOptions('date');
      } else if (this.missingDays() || this.error.includes('目标') || this.error.includes('次数')) {
        this.openOptions('frequency');
      } else this.onReveal('checkin-name');
      return;
    }
    const writeProgress = this.progressDirty && candidate.quota === 0;
    const progressTarget = writeProgress ? this.progressRecordFor(candidate) : undefined;
    if (writeProgress && (!progressTarget || progressTarget.status === 'pending')) {
      this.error = '当前周期无法记录进度，请先调整名称或打卡日期';
      return;
    }
    const warning = this.ruleChangeWarning(candidate);
    if (warning) {
      const session = this.editorSession;
      const data = this.data;
      const draft = this.draftState();
      this.confirmingChange = true;
      try {
        const result = await this.getUIContext().getPromptAction().showDialog(Materials.confirmation(this.palette, {
          title: '确认更改打卡规则？', message: warning + '已完成记录保留。',
          buttons: [{ text: '取消', color: this.palette.textSoft }, { text: '更改规则', color: this.palette.danger }]
        }));
        if (session !== this.editorSession || result.index !== 1) return;
        if (data !== this.data || this.draftState() !== draft || this.ruleChangeWarning(candidate) !== warning) {
          this.error = '计划已变化，请核对后再保存';
          return;
        }
      } catch (_) {
        // 系统返回或确认框不可用时，不执行可能丢失进度的保存。
        return;
      } finally {
        if (session === this.editorSession) this.confirmingChange = false;
      }
    }
    if (!candidate.id) candidate.id = 'checkin-' + Date.now().toString(36) + '-' + Math.random().toString(36).slice(2, 8);
    this.submitted = true;
    this.error = this.onSave(candidate, writeProgress ? (this.progressEnabled ? this.progressValue : null) : undefined,
      progressTarget ? progressTarget.key : '');
    if (this.error) this.submitted = false;
  }

  private missingDays(): boolean {
    return !this.quotaMode && ((this.frequency === 'weekly' && !this.weekdays.length) ||
      (this.frequency === 'monthly' && !this.monthDays.length));
  }

  private validateDraft(): string { return validateCheckIn(this.candidate()); }

  private openOptions(kind: CheckInOptionKind): void {
    if (this.optionsActive || this.confirmingChange || this.submitted) return;
    if (kind === 'step' && (!this.autoIncrement || !this.pattern().valid)) return;
    this.cancelReveal();
    this.pressedButton = '';
    this.getUIContext().getFocusController().clearFocus();
    this.optionKind = kind;
    this.optionSource = this.candidate();
    // 切回固定日期时临时保留次数计划的开关，最终提交仍由 candidate 过滤。
    this.optionSource.carryOver = this.carryOver;
    this.optionsActive = true;
    this.onOptionsChange(true);
    if (kind === 'step') {
      this.openStepDialog();
    } else {
      this.optionsVisible = true;
    }
  }

  private async openStepDialog(): Promise<void> {
    const controller = new promptAction.DialogController();
    this.stepDialog = controller;
    try {
      const ui = this.getUIContext();
      // 和确认框一样由系统绘制背板并执行默认进退场，Builder 只提供表单内容。
      const options: promptAction.DialogOptions = {
        alignment: DialogAlignment.Center, cornerRadius: 24, autoCancel: true,
        width: this.windowWidth > 32 ? Math.min(320, this.windowWidth - 32) : '90%',
        keyboardAvoidMode: KeyboardAvoidMode.DEFAULT,
        onWillDisappear: (): void => { if (this.stepDialog === controller) this.stepClosing = true; },
        onDidDisappear: (): void => { if (this.stepDialog === controller) this.optionsDisappeared(); }
      };
      if (deviceInfo.apiAvailable('26.0.0')) options.systemMaterial = Materials.dialog(this.palette);
      if (!Materials.supported()) {
        options.backgroundColor = Materials.sheetColor(this.palette);
        options.backgroundBlurStyle = BlurStyle.NONE;
      }
      // 主页面关闭了键盘避让。仅在步长窗存续期间恢复系统避让，防止键盘盖住操作行。
      if (ui.getKeyboardAvoidMode() === PageKeyboardAvoidMode.NONE) {
        this.stepChangedKeyboardMode = true;
        ui.setKeyboardAvoidMode(PageKeyboardAvoidMode.OFFSET);
      }
      await ui.getPromptAction().presentCustomDialog(() => this.optionsContent(), controller, options);
    } catch (_) {
      if (this.stepDialog !== controller) return;
      this.optionsDisappeared();
      this.error = '无法打开递增设置，请重试';
    }
  }

  private closeOptions(): void {
    if (!this.optionsActive || this.stepClosing) return;
    // 失焦前标记退场，避免连续完成或取消时再次回填。
    const dialog = this.stepDialog;
    if (dialog) this.stepClosing = true;
    this.getUIContext().getFocusController().clearFocus();
    if (dialog) {
      dialog.close();
    } else {
      this.optionsVisible = false;
    }
  }

  private optionsDisappeared(): void {
    if (!this.optionsActive) return;
    this.optionsVisible = false;
    this.stepDialog = undefined;
    if (this.stepChangedKeyboardMode) {
      const ui = this.getUIContext();
      if (ui.getKeyboardAvoidMode() === PageKeyboardAvoidMode.OFFSET) {
        ui.setKeyboardAvoidMode(PageKeyboardAvoidMode.NONE);
      }
      this.stepChangedKeyboardMode = false;
    }
    this.stepClosing = false;
    this.optionsActive = false;
    this.onOptionsChange(false);
  }

  private applyOptions(value: CheckInItem, weekly: string, monthly: string): void {
    if (!this.optionsActive || this.stepClosing || (!this.optionsVisible && !this.stepDialog)) return;
    this.closeOptions();
    if (this.optionKind === 'date') {
      // 日期也采用面板草稿。取消和返回不触发进度重算，确认只应用日期字段。
      if (value.startDate !== this.startDate) {
        this.animateLayout(() => { this.startDate = value.startDate; }, true);
      }
      return;
    }
    if (this.optionKind === 'step') {
      this.step = value.step.toString();
      if (this.error) this.error = this.validateDraft();
      return;
    }
    // 只应用频率字段，避免把面板打开时的名称、分组或当期进度覆盖回去。
    this.animateLayout(() => {
      this.weeklyTarget = weekly;
      this.monthlyTarget = monthly;
      this.weekdays = value.weekdays.slice();
      this.monthDays = value.monthDays.slice();
      this.frequency = value.frequency;
      this.quota = value.quota > 0 ? value.quota : 3;
      this.carryOver = value.carryOver;
      this.quotaPinned = value.quotaPinned;
      this.quotaMode = value.quota > 0;
      this.scheduleChanged();
    }, true);
  }

  private dateTitle(): string {
    if (!validDate(this.startDate)) return '选择日期';
    return this.startDate.substring(0, 4) + '年' + formatMonthDay(this.startDate);
  }

  private dateWeekday(): string {
    return validDate(this.startDate) ? '周' + this.weekLabel(fromKey(this.startDate).getDay()) : '';
  }

  private ruleTitle(): string {
    if (this.frequency === 'daily') return '每天';
    const label = this.frequency === 'weekly' ? '每周' : '每月';
    if (this.quotaMode) return label + ' ' + this.quota + ' 次';
    const count = this.frequency === 'weekly' ? this.weekdays.length : this.monthDays.length;
    return count ? label + ' ' + count + ' 天' : (this.frequency === 'weekly' ? '每周固定星期' : '每月固定日期');
  }

  private ruleDetails(): string {
    if (this.quotaMode) {
      return '按次数' + (this.carryOver ? ' · 未完成顺延' : '') + (this.quotaPinned ? ' · 置顶' : '');
    }
    if (this.frequency === 'weekly') {
      const days = this.weekOrder.filter((d: number): boolean => this.weekdays.includes(d));
      if (!days.length) return '选择星期，可多选';
      if (days.join() === '1,2,3,4,5') return '周一至周五';
      if (days.length === 7) return '周一至周日';
      return days.map((d: number): string => '周' + this.weekLabel(d)).join('、');
    }
    const dates = this.monthDays.slice().sort((a: number, b: number): number => a - b);
    if (!dates.length) return '选择日期，可多选';
    if (dates.length > 5) return dates.slice(0, 3).join('、') + ' 日等 ' + dates.length + ' 天';
    return dates.join('、') + ' 日';
  }

  private weekLabel(day: number): string { return ['日', '一', '二', '三', '四', '五', '六'][day]; }

  private recognitionHint(): string {
    const pattern = this.pattern();
    if (!this.name.trim() || !/[0-9]/.test(this.name)) return '';
    if (!pattern.valid) return pattern.error.includes('多组') ? '含多组数字，将按原名重复' : '将按原名重复';
    return pattern.mode === 'range' ? '自动接续区间' : '自动递增编号';
  }

  private setAutoIncrement(value: boolean, error: string = ''): void {
    this.incrementSwitch = value;
    this.autoIncrement = value;
    this.error = error;
  }

  private enableAutoIncrement(): void {
    const pattern = this.pattern();
    const step = this.numberValue(this.step);
    let error = pattern.error;
    if (!error && (!Number.isSafeInteger(step) || step < 1)) error = '请输入大于零的整数步长';
    const candidate = this.candidate(); candidate.autoIncrement = true;
    const nextName = !error ? nextCheckInName(candidate) : '';
    if (!error && !nextName) error = '下一期数字超出有效范围，请调整名称或步长';
    if (error) {
      this.setAutoIncrement(false, error); return;
    }
    this.animateLayout(() => this.setAutoIncrement(true));
  }

  private changeAutoIncrement(value: boolean): void {
    // 开关和文字只通知意图。预览行增删及下方卡片位移由同一次布局动画驱动。
    if (value === this.autoIncrement) return;
    if (value) this.enableAutoIncrement();
    else this.animateLayout(() => this.setAutoIncrement(false), true);
  }

  private preview(): string {
    const candidate = this.candidate();
    if (!this.pattern().valid) return '请只保留一个编号或区间，或关闭自动递增';
    if (!Number.isSafeInteger(candidate.step) || candidate.step < 1) return '请填写正整数';
    const name = nextCheckInName(candidate);
    return name ? '下一期：' + name : '下一期数字超出有效范围，请调整名称或步长。';
  }

  private stepSummary(): string {
    return this.pattern().mode === 'range' ? '每期 ' + this.step : '步长 +' + this.step;
  }

  private shortPreview(): string {
    const preview = this.preview();
    if (!preview.startsWith('下一期：')) return preview;
    const name = preview.substring('下一期：'.length);
    if (name.length <= 16) return name;
    // 长名称优先保留变化的编号。点开后可核对完整名称。
    const value = parseCheckInName(name);
    if (!value.valid) return name;
    const digits = name.substring(value.prefix.length, name.length - value.suffix.length);
    const before = Array.from(value.prefix);
    const after = Array.from(value.suffix);
    return (before.length > 8 ? '…' + before.slice(-7).join('') : value.prefix) + digits +
      (after.length > 6 ? after.slice(0, 5).join('') + '…' : value.suffix);
  }

  private latestGroup(): string {
    const latest = this.data.checkIns.find((item: CheckInItem): boolean => item.id === this.item.id);
    return latest ? latest.group : (this.item.group || '');
  }

  private currentGroup(): string { return this.groupTouched ? this.selectedGroup : this.latestGroup(); }

  private groups(): string[] {
    const groups = this.data.groups.slice();
    this.draftGroups.forEach((group: string): void => { if (!groups.includes(group)) groups.push(group); });
    const selected = this.currentGroup();
    if (selected && !groups.includes(selected)) groups.push(selected);
    return groups;
  }

  private pickGroup(group: string): void {
    this.animateLayout(() => {
      this.selectedGroup = this.currentGroup() === group ? '' : group;
      this.groupTouched = true; this.error = '';
    });
  }

  private openGroupForm(): void {
    this.animateLayout(() => { this.creatingGroup = true; this.groupName = ''; });
  }

  private cancelGroupForm(): void {
    this.animateLayout(() => { this.creatingGroup = false; this.groupName = ''; });
    this.onInputBlur('checkin-group-name');
  }

  private createGroup(): void {
    const group = this.groupName.trim();
    if (!group) return;
    this.animateLayout(() => {
      // 草稿只在保存计划时写入目录；关闭表单或校验失败都不会创建全局分组。
      if (!this.groups().includes(group)) this.draftGroups = this.draftGroups.concat(group);
      this.selectedGroup = group; this.groupTouched = true; this.error = '';
      this.groupName = ''; this.creatingGroup = false;
    });
    this.onInputBlur('checkin-group-name');
  }

  private groupChipWidth(group: string): number {
    const measured = this.getUIContext().getMeasureUtils().measureTextSize({
      textContent: group || '未分组', fontSize: 13, fontWeight: FontWeight.Medium
    });
    return Math.max(60, Math.min(230, this.getUIContext().px2vp(Number(measured.width)) + 28));
  }

  // 标准开关去掉边距后为 36 × 20 vp，使用明确的热区，避免设备忽略 calc 宽度。
  private switchRegion(): Rectangle {
    return { x: -6, y: -12, width: 48, height: 44 };
  }

  private groupTouch(id: string, event: TouchEvent): void {
    const next = ButtonFeedback.next(this.pressedButton, id, event.type);
    if (next !== this.pressedButton) this.getUIContext().animateTo(Motion.quick(), () => { this.pressedButton = next; });
  }

  private rowPressColor(id: string): ResourceColor {
    // 起止颜色的 RGB 一致，只改变透明度，避免短按时闪过深色矩形。
    return (this.pressedButton === id ? '#10' : '#00') + this.palette.text.substring(1);
  }

  @Builder private heading(title: string) {
    Text(title).fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette.text).width('100%')
  }

  @Builder private nameSectionBody() {
    Column() {
      Text('名称').fontSize(13).fontColor(this.palette.textSoft).width('100%')
      Row({ space: 4 }) {
        TextArea({ text: this.name, placeholder: '输入打卡名称' }).id('checkin-name').layoutWeight(1)
          .constraintSize({ minHeight: 46, maxHeight: 136 }).padding({ left: 0, right: 0, top: 11, bottom: 10 })
          .fontSize(20).fontWeight(FontWeight.Bold).fontColor(this.palette.text).placeholderColor(this.palette.textFaint)
          .backgroundColor(Color.Transparent).borderRadius(0).maxLength(120).accessibilityText('打卡名称')
          .onFocus(() => this.onInputFocus('checkin-name')).onBlur(() => this.onInputBlur('checkin-name'))
          .onChange((value: string) => this.changeName(value))
        Button({ type: ButtonType.Normal, stateEffect: false }) {
          Row() {
            PlanerIcon({ icon: 'edit', iconSize: 17, color: this.palette.textSoft })
          }.width('100%').justifyContent(FlexAlign.End)
        }.id('checkin-name-edit').width(44).height(44).padding(0).backgroundColor(Color.Transparent)
          .accessibilityText('编辑打卡名称').onClick(() => { this.getUIContext().getFocusController().requestFocus('checkin-name'); })
      }.width('100%').alignItems(VerticalAlign.Center)
      if (this.pattern().valid || this.autoIncrement) {
        this.incrementSectionBody()
      } else if (this.recognitionHint() && !this.error) {
        Text(this.recognitionHint()).id('checkin-name-hint').fontSize(12)
          .fontColor(this.palette.textSoft).lineHeight(18).width('100%').textAlign(TextAlign.Start)
      }
    }.width('100%').padding({ left: 16, right: 16, top: 15, bottom: 14 }).alignItems(HorizontalAlign.Start)
  }

  @Builder private progressStopButton(value: number) {
    Button(`${value}%`, { type: ButtonType.Normal, stateEffect: false }).id('checkin-progress-' + value.toString())
      .width('100%').height(44).padding(0).fontSize(12).borderRadius(12)
      .fontColor(this.progressValue === value ? this.palette.accent : this.palette.textSoft)
      .attributeModifier(new PlanerControlModifier(this.palette, this.progressValue === value))
      .scale({ x: ButtonFeedback.scale(this.pressedButton, 'progress:' + value), y: ButtonFeedback.scale(this.pressedButton, 'progress:' + value) })
      .onTouch((event: TouchEvent) => this.groupTouch('progress:' + value, event))
      .onDisAppear(() => { if (this.pressedButton === 'progress:' + value) this.pressedButton = ''; })
      .onClick(() => {
        this.pressedButton = '';
        this.getUIContext().animateTo(Motion.quick(), () => this.changeProgress(value));
      })
  }

  @Builder private progressSectionBody() {
    Column({ space: 10 }) {
      Row({ space: 12 }) {
        Column({ space: 6 }) {
          Row({ space: 8 }) {
            Text('本期进度').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette.text)
            Text(this.progressEnabled ? `${this.progressValue}%` : '未设置').id('checkin-progress-value').fontSize(13)
              .fontColor(this.progressEnabled ? this.palette.accentStrong : this.palette.textSoft)
          }.width('100%')
          Text(this.progressDate).fontSize(12).fontColor(this.palette.textSoft).width('100%')
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        Toggle({ type: ToggleType.Switch, isOn: this.progressEnabled }).id('checkin-progress-enable')
          .margin(0).responseRegion(this.switchRegion()).selectedColor(this.palette.accent)
          .accessibilityText('设置本期完成进度').onChange((enabled: boolean) => this.changeProgressEnabled(enabled))
      }.width('100%').alignItems(VerticalAlign.Center).constraintSize({ minHeight: 44 })
      if (this.progressEnabled) {
        Column({ space: 8 }) {
          Slider({ value: this.progressValue, min: 0, max: 100, step: 5, style: SliderStyle.OutSet })
            .width('100%').selectedColor(this.palette.accent).id('checkin-progress-slider')
            .sliderInteractionMode(SliderInteraction.SLIDE_AND_CLICK_UP)
            .onChange((value: number) => this.changeProgress(value))
          Row({ space: 5 }) {
            ForEach(this.progressStops, (value: number) => {
              MaterialButtonScope({ palette: this.palette, content: () => { this.progressStopButton(value); } }).layoutWeight(1).height(44)
            }, (value: number): string => value.toString())
          }.width('100%')
        }.width('100%').transition(Motion.reveal())
      }
    }.id('checkin-progress').width('100%')
      .padding({ left: 16, right: 16, top: 12, bottom: this.progressEnabled ? 16 : 12 }).clip(false)
  }

  @Builder private dateSectionBody() {
    Row({ space: 4 }) {
      Button({ type: ButtonType.Normal, stateEffect: false }) {
        Column({ space: 7 }) {
          Text('开始日期').fontSize(13).fontColor(this.palette.textSoft).width('100%')
          Row({ space: 8 }) {
            Text(this.dateTitle()).id('checkin-date-value').fontSize(19).fontWeight(FontWeight.Bold)
              .fontColor(this.palette.text).flexShrink(1)
            if (this.dateWeekday()) {
              Text(this.dateWeekday()).id('checkin-date-weekday').fontSize(14).fontWeight(FontWeight.Medium)
                .fontColor(this.palette.accentStrong).flexShrink(0)
            }
          }.width('100%').alignItems(VerticalAlign.Center)
        }.width('100%').alignItems(HorizontalAlign.Start)
      }.id('checkin-date-picker').layoutWeight(1).borderRadius(12).padding({ top: 14, bottom: 16 })
        .backgroundColor(this.rowPressColor('date-picker'))
        .accessibilityText('开始日期，' + this.dateTitle() + this.dateWeekday() + '，打开日历')
        .onTouch((event: TouchEvent) => this.groupTouch('date-picker', event))
        .onClick(() => this.openOptions('date'))
      Button({ type: ButtonType.Normal, stateEffect: false }) {
        PlanerIcon({ icon: 'edit', iconSize: 17, color: this.palette.textSoft })
      }.id('checkin-date-edit').width(44).height(44).borderRadius(12).padding(0)
        .backgroundColor(this.rowPressColor('date-edit')).accessibilityText('编辑开始日期，打开日历')
        .onTouch((event: TouchEvent) => this.groupTouch('date-edit', event))
        .onClick(() => this.openOptions('date'))
    }.id('checkin-date-section').width('100%').padding({ left: 16, right: 3 })
  }

  @Builder private frequencySectionBody() {
    Column() {
      Button({ type: ButtonType.Normal, stateEffect: false }) {
        Row({ space: 12 }) {
          Column({ space: 6 }) {
            Text('重复频率').fontSize(13).fontColor(this.palette.textSoft).width('100%')
            Text(this.ruleTitle()).id('checkin-rule-summary').fontSize(19).fontWeight(FontWeight.Bold)
              .fontColor(this.palette.text).width('100%')
            if (this.frequency !== 'daily') {
              Text(this.ruleDetails()).id('checkin-rule-details').fontSize(14).lineHeight(22)
                .fontColor(this.palette.textSoft).width('100%')
            }
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          PlanerIcon({ icon: 'right', iconSize: 16, color: this.palette.textSoft })
        }.width('100%').alignItems(VerticalAlign.Center)
      }.id('checkin-frequency-picker').width('100%').borderRadius(0)
        .padding({ left: 16, right: 16, top: 15, bottom: 16 })
        .backgroundColor(this.rowPressColor('frequency'))
        .accessibilityText('重复频率，' + this.ruleTitle() +
          (this.frequency === 'daily' ? '' : '，' + (this.quotaMode ? '目标，' : '打卡日，') + this.ruleDetails()) + '，点击修改')
        .onTouch((event: TouchEvent) => this.groupTouch('frequency', event))
        .onClick(() => this.openOptions('frequency'))
    }.id('checkin-rule-section').width('100%').borderRadius(18).clip(true)
      .onDisAppear(() => { if (this.pressedButton === 'frequency') this.pressedButton = ''; })
  }

  @Builder private groupLabelButton(group: string) {
    Button(group || '未分组', { type: ButtonType.Normal, stateEffect: false }).id('checkin-group-' + group)
      .width('100%').height(44).borderRadius(12).fontSize(13).padding({ left: 13, right: 13 })
      .fontColor(this.currentGroup() === group ? this.palette.accent : this.palette.textSoft)
      .attributeModifier(new PlanerControlModifier(this.palette, this.currentGroup() === group, false, true, BorderStyle.Solid))
      .scale({ x: ButtonFeedback.scale(this.pressedButton, 'group:' + group), y: ButtonFeedback.scale(this.pressedButton, 'group:' + group) })
      .onTouch((event: TouchEvent) => this.groupTouch('group:' + group, event))
      .onClick(() => { this.pressedButton = ''; this.pickGroup(group); })
      .onDisAppear(() => { if (this.pressedButton === 'group:' + group) this.pressedButton = ''; })
  }

  @Builder private groupCreateButton() {
    Button({ type: ButtonType.Normal, stateEffect: false }) {
      Row({ space: 6 }) {
        PlanerIcon({ icon: 'plus', color: this.palette.accent, iconSize: 16 })
        Text('新建分组').fontSize(13).fontColor(this.palette.accent)
      }
    }.id('checkin-group-create').width('100%').height(44).borderRadius(12)
      .attributeModifier(new PlanerControlModifier(this.palette, this.creatingGroup, false, true, BorderStyle.Dashed))
      .padding({ left: 13, right: 13 })
      .scale({ x: ButtonFeedback.scale(this.pressedButton, 'group-create'), y: ButtonFeedback.scale(this.pressedButton, 'group-create') })
      .onTouch((event: TouchEvent) => this.groupTouch('group-create', event))
      .onClick(() => { this.pressedButton = ''; this.openGroupForm(); })
  }

  @Builder private groupCancelButton() {
    Button('取消', { type: ButtonType.Normal, stateEffect: false }).id('checkin-group-cancel').width('100%').height(44).fontSize(13)
      .fontColor(this.palette.textSoft).attributeModifier(new PlanerControlModifier(this.palette)).borderRadius(12)
      .scale({ x: ButtonFeedback.scale(this.pressedButton, 'group-cancel'), y: ButtonFeedback.scale(this.pressedButton, 'group-cancel') })
      .onTouch((event: TouchEvent) => this.groupTouch('group-cancel', event))
      .onClick(() => { this.pressedButton = ''; this.cancelGroupForm(); })
  }

  @Builder private groupConfirmButton() {
    Button(this.groups().includes(this.groupName.trim()) ? '选用分组' : '创建并选中', { type: ButtonType.Normal, stateEffect: false })
      .id('checkin-group-confirm').width('100%').height(44).fontSize(13).fontColor(this.palette.accent)
      .attributeModifier(new PlanerControlModifier(this.palette, true)).borderRadius(12).enabled(this.groupName.trim().length > 0)
      .scale({ x: ButtonFeedback.scale(this.pressedButton, 'group-confirm'), y: ButtonFeedback.scale(this.pressedButton, 'group-confirm') })
      .onTouch((event: TouchEvent) => this.groupTouch('group-confirm', event))
      .onClick(() => { this.pressedButton = ''; this.createGroup(); })
  }

  @Builder private groupChip(group: string) {
    MaterialButtonScope({ palette: this.palette, content: () => { this.groupLabelButton(group); } })
      .width(this.groupChipWidth(group)).height(44).margin({ right: 8, bottom: 8 }).transition(Motion.reveal())
  }

  @Builder private groupSectionBody() {
    Column({ space: 10 }) {
      this.heading('分组')
      Flex({ wrap: FlexWrap.Wrap }) {
        this.groupChip('')
        ForEach(this.groups(), (group: string) => { this.groupChip(group) }, (group: string): string => group)
        MaterialButtonScope({ palette: this.palette, content: () => { this.groupCreateButton(); } })
          .width(this.groupChipWidth('新建分组') + 22).height(44).margin({ right: 8, bottom: 8 })
      }.width('100%').clip(false)
      if (this.creatingGroup) {
        Column({ space: 8 }) {
          TextInput({ text: this.groupName, placeholder: '分组名称' }).id('checkin-group-name')
            .height(44).fontSize(15).fontColor(this.palette.text).backgroundColor(Materials.inset(this.palette)).borderRadius(12)
            .onFocus(() => this.onInputFocus('checkin-group-name')).onBlur(() => this.onInputBlur('checkin-group-name'))
            .onChange((value: string) => { this.groupName = value; this.error = ''; }).onSubmit(() => this.createGroup())
          Row({ space: 8 }) {
            MaterialButtonScope({ palette: this.palette, content: () => { this.groupCancelButton(); } }).layoutWeight(1).height(44)
            MaterialButtonScope({ palette: this.palette, content: () => { this.groupConfirmButton(); } }).layoutWeight(2).height(44)
          }.width('100%')
        }.width('100%').transition(Motion.reveal())
      }
      if (this.draftGroups.includes(this.currentGroup())) {
        Text('新分组随计划保存').fontSize(12).lineHeight(18).fontColor(this.palette.accent).width('100%')
      }
    }.id('checkin-groups').width('100%').padding({ top: 15, left: 16, right: 16,
      bottom: this.creatingGroup || this.draftGroups.includes(this.currentGroup()) ? 16 : 8 })
      .alignItems(HorizontalAlign.Start).clip(false)
  }

  @Builder private incrementSectionBody() {
    // 限制预览过渡的显示范围，避免展开初期和收起末尾越过卡片边缘。
    Column() {
      Divider().color(this.palette.border).opacity(0.65).margin({ top: 8, bottom: 4 })
      Row({ space: 12 }) {
        Text(this.pattern().valid ? (this.pattern().mode === 'range' ? '自动接续区间' : '自动递增') : '自动递增或接续')
          .id('checkin-name-recognition').fontSize(15).fontColor(this.palette.text).textAlign(TextAlign.Start)
          .layoutWeight(1).constraintSize({ minHeight: 44 }).onClick(() => this.changeAutoIncrement(!this.autoIncrement))
        Toggle({ type: ToggleType.Switch, isOn: $$this.incrementSwitch }).id('checkin-auto-increment')
          .margin(0).responseRegion(this.switchRegion())
          .selectedColor(this.palette.accent).accessibilityText('自动递增或接续')
          .onChange((value: boolean) => this.changeAutoIncrement(value))
      }.width('100%').alignItems(VerticalAlign.Center).constraintSize({ minHeight: 44 })
      if (this.autoIncrement && this.pattern().valid) {
        Button({ type: ButtonType.Normal, stateEffect: false }) {
          Row({ space: 8 }) {
            Text('下一期').fontSize(13).fontColor(this.palette.textSoft)
            CheckInNextName({ name: this.shortPreview(), palette: this.palette, compact: true,
              nodeId: 'checkin-next-preview' }).layoutWeight(1)
            Row({ space: 4 }) {
              PlanerIcon({ icon: 'tune', iconSize: 17, color: this.palette.accentStrong })
              Text(this.stepSummary()).fontSize(14).fontColor(this.palette.accentStrong).fontWeight(FontWeight.Medium)
                .flexShrink(1).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
            }.constraintSize({ maxWidth: '42%' })
          }.width('100%').padding({ top: 6, bottom: 6 })
        }.id('checkin-step-picker').width('100%').constraintSize({ minHeight: 46 }).margin({ top: 4 })
          .borderRadius(12).padding(0).backgroundColor(this.rowPressColor('step'))
          .accessibilityText(this.preview() + '，' + (this.pattern().mode === 'range' ? '每期数量' : '每次增加') + this.step + '，点击修改')
          .scale({ x: ButtonFeedback.scale(this.pressedButton, 'step'), y: ButtonFeedback.scale(this.pressedButton, 'step') })
          // 展开时先让出行高再显字，收起时先淡出，避免文字被移动中的下边缘切开。
          .transition(TransitionEffect.asymmetric(
            TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: -5 }))
              .animation({ delay: 90, duration: 150, curve: Curve.EaseInOut }),
            TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: -5 }))
              .animation({ duration: 100, curve: Curve.EaseOut })))
          .onTouch((event: TouchEvent) => this.groupTouch('step', event))
          .onClick(() => this.openOptions('step'))
      } else if (this.autoIncrement && !this.error) {
        Text(this.preview()).fontSize(13).fontColor(this.palette.danger).width('100%')
      }
    }.width('100%').alignItems(HorizontalAlign.Start).clip(true)
  }

  @Builder private optionsContent() {
    CheckInOptions({ source: this.optionSource, kind: this.optionKind, palette: this.palette,
      initialWeek: this.weeklyTarget, initialMonth: this.monthlyTarget, maxBodyHeight: this.panelBodyLimit,
      keyboardInset: this.optionKeyboardInset,
      onCancel: () => this.closeOptions(),
      onDone: (value: CheckInItem, weekly: string, monthly: string) => this.applyOptions(value, weekly, monthly) })
  }

  @Builder private optionsSurface() {
    SheetMaterialSurface({ palette: this.palette, fitContent: true, content: () => { this.optionsContent(); } })
  }

  @Builder private saveButton() {
    Button('保存', { type: ButtonType.Normal, stateEffect: false }).id('checkin-save').width('100%').height(46).borderRadius(12)
      .fontSize(16).fontColor(this.palette.accent).attributeModifier(new PlanerControlModifier(this.palette, true))
      .enabled(this.name.trim().length > 0).opacity(this.name.trim().length > 0 ? 1 : 0.45)
      .scale({ x: ButtonFeedback.scale(this.pressedButton, 'save'), y: ButtonFeedback.scale(this.pressedButton, 'save') }).animation(Motion.quick())
      .onTouch((event: TouchEvent) => { this.pressedButton = ButtonFeedback.next(this.pressedButton, 'save', event.type); })
      .onClick(() => { this.pressedButton = ''; this.save(); })
  }

  @Builder private sheetMainHeader() {
      Row({ space: 12 }) {
        if (this.isSubpage) {
          HistoryBackButton({ palette: this.palette, label: '返回打卡', buttonId: 'checkin-editor-back', onBack: () => this.onBack() })
        }
        Column({ space: 5 }) {
          Text(this.item.id ? '编辑打卡' : '新建打卡').fontSize(21).fontWeight(FontWeight.Bold).fontColor(this.palette.text).width('100%')
        }.layoutWeight(1)
        IconButton({ icon: 'close', palette: this.palette, label: '取消编辑', onTap: () => this.onClose() })
      }.width('100%').padding({ left: this.isSubpage ? 12 : 20, right: 12, top: 12, bottom: 12 })
  }

  @Builder private editorBody(topInset: () => number) {
        Column({ space: 14 }) {
          MaterialSection({ palette: this.palette, viewportId: 'checkin-editor-scroll', content: () => { this.nameSectionBody(); } }).width('100%')
          MaterialSection({ palette: this.palette, viewportId: 'checkin-editor-scroll', content: () => { this.frequencySectionBody(); } }).width('100%')
          MaterialSection({ palette: this.palette, viewportId: 'checkin-editor-scroll', content: () => { this.dateSectionBody(); } }).width('100%')
          if (this.item.id && this.progressDate) {
            MaterialSection({ palette: this.palette, viewportId: 'checkin-editor-scroll', content: () => { this.progressSectionBody(); } }).width('100%')
          }
          if (this.data.settings.showGroups) {
            MaterialSection({ palette: this.palette, viewportId: 'checkin-editor-scroll', content: () => { this.groupSectionBody(); } }).width('100%')
          }
        }.id('checkin-editor-body').width('100%').padding({ left: 16, right: 16, top: topInset() + 4, bottom: 24 }).clip(false)
  }

  @Builder private sheetMainScroll(topInset: () => number) {
      Scroll(this.scroller) {
        Column() {
          this.editorBody(topInset)
        }.width('100%').constraintSize({ maxWidth: 680, minHeight: this.switchingMinHeight }).clip(false)
      }.id('checkin-editor-scroll').width('100%').layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Auto).edgeEffect(EdgeEffect.Spring)
        .onTouch((event: TouchEvent) => this.scrollTouch(event.type))
        .onScrollStop(() => { this.onRevealStop(); this.settleScrollRange(); })
        .onAreaChange(() => this.viewportChanged()).onDidScroll(() => EditorMaterialRefresh.request(this.getUIContext()))
  }

  build() {
    Column() {
      SheetScrollFrame({ palette: this.palette, fadeTail: 6, viewportId: 'checkin-editor-scroll',
        header: () => { this.sheetMainHeader(); }, content: (topInset: () => number) => { this.sheetMainScroll(topInset); } }).width('100%').layoutWeight(1)
      Divider().color(this.palette.border).opacity(0.6)
      Column({ space: 8 }) {
        if (this.error) {
          Text(this.error).id('checkin-editor-error').fontSize(13).fontColor(this.palette.danger).width('100%')
        } else if (this.ruleChangeHint()) {
          Text(this.ruleChangeHint()).id('checkin-rule-impact').fontSize(13).fontColor(this.palette.textSoft).lineHeight(19).width('100%')
        }
        MaterialButtonScope({ palette: this.palette, controlHeight: 46, content: () => { this.saveButton(); } }).width('100%').height(46)
      }.id('checkin-editor-footer').width('100%').padding({ left: 20, right: 20, top: 12, bottom: 18 }).constraintSize({ maxWidth: 680 })
    }.width('100%').height('100%').backgroundColor(Color.Transparent)
      .onSizeChange((_old: SizeOptions, size: SizeOptions): void => {
        const height = Number(size.height);
        if (height > 0) this.panelBodyLimit = Math.max(80, height - 160);
      })
      .bindSheet($$this.optionsVisible, this.optionsSurface(), Materials.sheet(this.palette, {
        height: SheetSize.FIT_CONTENT, width: ResponsiveLayout.sheetWidth(this.windowWidth, false),
        preferType: this.windowWidth >= 600 ? SheetType.CENTER : SheetType.BOTTOM,
        dragBar: false, showClose: false, keyboardAvoidMode: SheetKeyboardAvoidMode.NONE,
        onDisappear: (): void => this.optionsDisappeared()
      }))
  }
}

