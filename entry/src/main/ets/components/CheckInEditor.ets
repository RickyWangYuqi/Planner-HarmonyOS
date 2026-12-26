import { SheetScrollFrame } from './SheetScrollFrame';
import { AppData } from '../model/PlanerModel';
import { CheckInItem, CheckInFrequency, CheckInNamePattern, CheckInRecord } from '../model/CheckInModel';
import { validateCheckIn, parseCheckInName, formatCheckInName, nextCheckInName, checkInEditableRecord } from '../model/CheckInEngine';
import { todayKey, realDateOf } from '../model/PlanerEngine';
import { Palette } from '../theme/Theme';
import { Materials, Motion, PlanerControlModifier, ButtonFeedback } from '../theme/Appearance';
import { MaterialButtonScope } from './MaterialButtonScope';
import { MaterialSection, EditorMaterialRefresh } from './MaterialSection';
import { PlanerCalendar } from './CalendarPicker';
import { IconButton } from './IconButton';
import { PlanerIcon } from './PlanerIcon';
import { HistoryBackButton } from './HistoryBackButton';

@Component
export struct CheckInEditor {
  @Prop item: CheckInItem = new CheckInItem();
  @Prop @Watch('progressTargetChanged') data: AppData = new AppData();
  @Prop palette: Palette = new Palette();
  @Prop isSubpage: boolean = false;
  // 从某条历史日程进入详情时，本期进度只作用于该期快照，而不是今天 / 下一有效周期。
  @Prop progressKey: string = '';
  onBack: () => void = (): void => {};
  onSave: (item: CheckInItem, progress?: number | null, progressKey?: string) => string = (): string => '';
  onClose: () => void = (): void => {};
  scroller: Scroller = new Scroller();
  onInputFocus: (id: string) => void = (): void => {};
  onInputBlur: (id: string) => void = (): void => {};
  onViewportChange: () => void = (): void => {};
  @State private name: string = '';
  @State private progressEnabled: boolean = false;
  @State private progressValue: number = 0;
  @State private progressDate: string = '';
  private progressDirty: boolean = false;
  private readonly progressStops: number[] = [0, 25, 50, 75, 100];
  @State private selectedGroup: string = '';
  @State private groupTouched: boolean = false;
  @State private draftGroups: string[] = [];
  @State private creatingGroup: boolean = false;
  @State private groupName: string = '';
  @State @Watch('progressTargetChanged') private startDate: string = '';
  @State @Watch('progressTargetChanged') private frequency: CheckInFrequency = 'daily';
  @State @Watch('progressTargetChanged') private weekdays: number[] = [];
  @State @Watch('progressTargetChanged') private monthDays: number[] = [];
  @State @Watch('progressTargetChanged') private quotaMode: boolean = false;
  @State private quota: number = 3;
  @State private quotaText: string = '3';
  @State private carryOver: boolean = false;
  @State private quotaPinned: boolean = true;
  @State private autoIncrement: boolean = false;
  @State private step: string = '1';
  @State private error: string = '';
  @State private calendarShown: boolean = false;
  @State private pressedButton: string = '';
  private readonly weekOrder: number[] = [1, 2, 3, 4, 5, 6, 0];
  private readonly monthRows: number[] = [0, 7, 14, 21, 28];
  private readonly columns: number[] = [1, 2, 3, 4, 5, 6, 7];

  aboutToAppear(): void {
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
    this.quotaText = this.quota.toString();
    this.carryOver = this.item.carryOver === true;
    this.quotaPinned = this.item.quotaPinned !== false;
    this.autoIncrement = this.item.id ? this.item.autoIncrement : false;
    const pattern = parseCheckInName(this.name);
    this.step = this.item.id ? this.item.step.toString() : (pattern.valid ? pattern.step.toString() : '1');
    this.progressTargetChanged();
  }

  aboutToDisappear(): void { this.pressedButton = ''; this.onInputBlur('checkin-group-name'); }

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
    if (this.progressKey) {
      const existing = this.data.checkInRecords.find((record: CheckInRecord): boolean =>
        record.itemId === source.id && record.key === this.progressKey);
      if (existing && existing.status !== 'pending' && this.progressKey <= realDateOf(this.data)) {
        // 首页点进的今日待办可能被草稿改到未来。历史期与今日已完成快照仍固定在原日期。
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

  private animateLayout(change: () => void): void {
    const animation = Motion.spring();
    animation.onFinish = (): void => this.viewportChanged();
    this.getUIContext().animateTo(animation, change);
    EditorMaterialRefresh.request(this.getUIContext());
  }

  private viewportChanged(): void {
    this.onViewportChange();
    EditorMaterialRefresh.request(this.getUIContext());
  }

  private save(): void {
    if (this.data.settings.showGroups && this.creatingGroup && this.groupName.trim()) this.createGroup();
    const candidate = this.candidate();
    this.error = validateCheckIn(candidate);
    if (this.error) return;
    const writeProgress = this.progressDirty && candidate.quota === 0;
    const progressTarget = writeProgress ? this.progressRecordFor(candidate) : undefined;
    if (writeProgress && !progressTarget) { this.error = '当前计划暂无可编辑进度的周期'; return; }
    if (!candidate.id) candidate.id = 'checkin-' + Date.now().toString(36) + '-' + Math.random().toString(36).slice(2, 8);
    this.error = this.onSave(candidate, writeProgress ? (this.progressEnabled ? this.progressValue : null) : undefined,
      progressTarget ? progressTarget.key : '');
  }

  private toggleWeek(day: number): void {
    this.weekdays = this.weekdays.includes(day) ? this.weekdays.filter((value: number): boolean => value !== day) : this.weekdays.concat(day);
  }
  private toggleMonth(day: number): void {
    this.monthDays = this.monthDays.includes(day) ? this.monthDays.filter((value: number): boolean => value !== day) : this.monthDays.concat(day);
  }
  private weekLabel(day: number): string { return ['日', '一', '二', '三', '四', '五', '六'][day]; }

  private recognitionHint(): string {
    const pattern = this.pattern();
    if (!this.name.trim()) return '编号或区间可以分别按周期自动递增、接续（一次只能开启一项）';
    if (!pattern.valid) return pattern.error;
    const description = pattern.mode === 'range' ? '区间可以按周期自动接续' : '编号可以按周期自动递增';
    return description + '，' + (this.autoIncrement ? '已开启自动递增/接续' : '点击开启自动递增/接续');
  }

  private toast(message: string): void {
    try { this.getUIContext().getPromptAction().showToast(Materials.toast({ message: message, duration: 2600 })); } catch (_) {}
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
      this.autoIncrement = false; this.error = error; this.toast(error); return;
    }
    this.error = '';
    this.animateLayout(() => { this.autoIncrement = true; });
    this.toast('自动递增已打开，下一期将显示' + nextName);
  }

  private changeAutoIncrement(value: boolean): void {
    if (value) this.enableAutoIncrement();
    else this.animateLayout(() => { this.autoIncrement = false; this.error = ''; });
  }
  private preview(): string {
    const candidate = this.candidate();
    const error = validateCheckIn(candidate);
    if (error) return error;
    const name = nextCheckInName(candidate);
    return name ? '下一期：' + name : '下一期数字超出有效范围，请调整名称或步长。';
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

  private groupTouch(id: string, event: TouchEvent): void {
    const next = ButtonFeedback.next(this.pressedButton, id, event.type);
    if (next !== this.pressedButton) this.getUIContext().animateTo(Motion.quick(), () => { this.pressedButton = next; });
  }

  @Builder private heading(title: string) {
    Text(title).fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette.text).width('100%')
  }

  @Builder private nameSectionBody() {
    Column({ space: 10 }) {
      this.heading('名称')
      TextArea({ text: this.name, placeholder: '想坚持做什么？' }).id('checkin-name').width('100%').height(92).padding(12).fontSize(16)
        .fontColor(this.palette.text).placeholderColor(this.palette.textSoft).backgroundColor(Materials.input(this.palette)).borderRadius(12).maxLength(120)
        .onFocus(() => this.onInputFocus('checkin-name')).onBlur(() => this.onInputBlur('checkin-name'))
        .onChange((value: string) => this.changeName(value))
      Text(this.recognitionHint()).id('checkin-name-recognition').fontSize(12).fontColor(this.pattern().valid ? this.palette.accent : this.palette.textSoft)
        .lineHeight(19).width('100%').constraintSize({ minHeight: 36 })
        .onClick(() => { if (!this.autoIncrement) this.enableAutoIncrement(); })
    }.width('100%').padding(14)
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
      Row() {
        Text('本期进度').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette.text)
        Text(this.progressEnabled ? `${this.progressValue}%` : '未设置').id('checkin-progress-value').fontSize(13)
          .fontColor(this.progressEnabled ? this.palette.accent : this.palette.textFaint).margin({ left: 8 }).layoutWeight(1)
        Toggle({ type: ToggleType.Switch, isOn: this.progressEnabled }).id('checkin-progress-enable').selectedColor(this.palette.accent)
          .accessibilityText('设置本期完成进度').onChange((enabled: boolean) => this.changeProgressEnabled(enabled))
      }.width('100%')
      Text(this.progressDate).fontSize(12).fontColor(this.palette.textSoft).width('100%')
      if (this.progressEnabled) {
        Column({ space: 8 }) {
          Slider({ value: this.progressValue, min: 0, max: 100, step: 5, style: SliderStyle.OutSet })
            .width('100%').selectedColor(this.palette.accent).id('checkin-progress-slider')
            .onChange((value: number) => this.changeProgress(value))
          Row({ space: 5 }) {
            ForEach(this.progressStops, (value: number) => {
              MaterialButtonScope({ palette: this.palette, content: () => { this.progressStopButton(value); } }).layoutWeight(1).height(44)
            }, (value: number): string => value.toString())
          }.width('100%')
        }.width('100%').transition(Motion.reveal())
      }
    }.id('checkin-progress').width('100%').padding(14).clip(false)
  }

  @Builder private datePickerButton() {
        Button(this.calendarShown ? '收起' : '日历', { type: ButtonType.Normal, stateEffect: false }).id('checkin-date-picker').width('100%').height(46).padding(0)
          .fontSize(14).fontColor(this.palette.accent).borderRadius(12).attributeModifier(new PlanerControlModifier(this.palette, true))
          .scale({ x: ButtonFeedback.scale(this.pressedButton, 'date-picker'), y: ButtonFeedback.scale(this.pressedButton, 'date-picker') }).animation(Motion.quick())
          .onTouch((event: TouchEvent) => { this.pressedButton = ButtonFeedback.next(this.pressedButton, 'date-picker', event.type); })
          .onClick(() => { this.pressedButton = ''; this.animateLayout(() => { this.calendarShown = !this.calendarShown; }); })
  }

  @Builder private dateSectionBody() {
    Column({ space: 10 }) {
      this.heading('开始日期')
      Row({ space: 8 }) {
        TextInput({ text: this.startDate, placeholder: 'YYYY-MM-DD' }).id('checkin-start-date').height(46).layoutWeight(1)
          .fontColor(this.palette.text).backgroundColor(Materials.input(this.palette)).borderRadius(12).maxLength(10)
          .onFocus(() => this.onInputFocus('checkin-start-date')).onBlur(() => this.onInputBlur('checkin-start-date'))
          .onChange((value: string) => { this.startDate = value; this.error = ''; })
        MaterialButtonScope({ palette: this.palette, controlHeight: 46, content: () => { this.datePickerButton(); } }).width(64).height(46)
      }.width('100%')
      if (this.calendarShown) {
        Column() {
          PlanerCalendar({ value: this.startDate, compact: true, palette: this.palette,
            onSelect: (key: string): void => this.animateLayout(() => { this.startDate = key; this.calendarShown = false; }) })
        }.width('100%').transition(Motion.reveal())
      }
    }.width('100%').padding(14).clip(false)
  }

  private maxQuota(): number { return this.frequency === 'weekly' ? 6 : 28; }

  @Builder private frequencyButtonContent(title: string, value: CheckInFrequency) {
    Row() {
      Button({ type: ButtonType.Normal, stateEffect: false }) {
        Text(title).fontSize(14).fontColor(this.frequency === value ? this.palette.accent : this.palette.textSoft)
      }.id('checkin-frequency-' + value).width('100%').height('100%').padding(0).borderRadius(12)
        .attributeModifier(new PlanerControlModifier(this.palette, this.frequency === value))
        .scale({ x: ButtonFeedback.scale(this.pressedButton, 'frequency-' + value), y: ButtonFeedback.scale(this.pressedButton, 'frequency-' + value) }).animation(Motion.quick())
        .onTouch((event: TouchEvent) => { this.pressedButton = ButtonFeedback.next(this.pressedButton, 'frequency-' + value, event.type); })
        .onClick(() => { this.pressedButton = ''; this.animateLayout(() => { this.frequency = value; if (value === 'daily') this.quotaMode = false; else this.quota = Math.min(this.quota, value === 'weekly' ? 6 : 28); this.quotaText = this.quota.toString(); }); })
    }.width('100%').height('100%')
  }

  @Builder private frequencyButton(title: string, value: CheckInFrequency) {
    MaterialButtonScope({ palette: this.palette, controlHeight: 44, content: () => { this.frequencyButtonContent(title, value); } })
      .layoutWeight(1).height(44)
  }

  @Builder private quotaModeContent(quota: boolean) {
    Row() {
      Button({ type: ButtonType.Normal, stateEffect: false }) {
        Text(quota ? '按次数' : (this.frequency === 'weekly' ? '按星期' : '按日期')).fontSize(13)
          .fontColor(this.quotaMode === quota ? this.palette.accent : this.palette.textSoft)
      }.id(quota ? 'checkin-quota-mode' : 'checkin-quota-fixed').width('100%').height('100%').padding(0).borderRadius(12)
        .attributeModifier(new PlanerControlModifier(this.palette, this.quotaMode === quota))
        .onClick(() => { this.animateLayout(() => {
          this.quotaMode = quota;
          if (quota) { this.quota = Math.min(this.quota, this.maxQuota()); this.quotaText = this.quota.toString(); }
        }); })
    }.width('100%').height('100%')
  }

  @Builder private quotaModeButton(quota: boolean) {
    MaterialButtonScope({ palette: this.palette, controlHeight: 44, content: () => { this.quotaModeContent(quota); } })
      .layoutWeight(1).height(44)
  }

  @Builder private quotaStepContent(label: string, id: string, enabled: boolean, tap: () => void) {
    Row() {
      Button({ type: ButtonType.Normal, stateEffect: false }) {
        if (label === '+') {
          Image($r('app.media.plus')).width(18).height(18).fillColor(this.palette.accent).draggable(false).accessibilityLevel('no')
        } else if (label === '−') {
          Image($r('app.media.minus')).width(16).height(16).fillColor(this.palette.textSoft).draggable(false).accessibilityLevel('no')
        } else {
          Text(label).fontSize(18).fontColor(this.palette.accent)
        }
      }.id(id).width('100%').height('100%').padding(0).borderRadius(12)
        .attributeModifier(new PlanerControlModifier(this.palette, false))
        .onClick(tap)
    }.width('100%').height('100%')
  }

  @Builder private quotaStepButton(label: string, id: string, enabled: boolean, tap: () => void) {
    MaterialButtonScope({ palette: this.palette, controlHeight: 44, content: () => { this.quotaStepContent(label, id, enabled, tap); } })
      .width(44).height(44)
  }

  @Builder private monthDay(day: number) {
    if (day <= 31) {
      Button({ type: ButtonType.Normal, stateEffect: false }) {
        Text(day.toString()).fontSize(15).fontColor(this.monthDays.includes(day) ? this.palette.accent : this.palette.textSoft)
          .maxLines(1).textAlign(TextAlign.Center).width('100%')
      }.id('checkin-monthday-' + day).layoutWeight(1).height(44).padding(0).borderRadius(10)
        .backgroundColor(this.monthDays.includes(day) ? this.palette.accentSoft : Materials.input(this.palette))
        .scale({ x: ButtonFeedback.scale(this.pressedButton, 'monthday-' + day), y: ButtonFeedback.scale(this.pressedButton, 'monthday-' + day) }).animation(Motion.quick())
        .onTouch((event: TouchEvent) => { this.pressedButton = ButtonFeedback.next(this.pressedButton, 'monthday-' + day, event.type); })
        .onClick(() => { this.pressedButton = ''; this.toggleMonth(day); })
    } else { Blank().layoutWeight(1).height(44) }
  }

  @Builder private frequencySectionBody() {
    Column({ space: 12 }) {
      this.heading('重复频率')
      Row({ space: 8 }) {
        this.frequencyButton('每天', 'daily')
        this.frequencyButton('每周', 'weekly')
        this.frequencyButton('每月', 'monthly')
      }.width('100%')
      if (this.frequency !== 'daily') {
        Row({ space: 8 }) {
          this.quotaModeButton(false)
          this.quotaModeButton(true)
        }.width('100%').transition(Motion.reveal())
      }
      if (this.frequency !== 'daily' && this.quotaMode) {
        Column({ space: 10 }) {
          Row({ space: 10 }) {
            Text(this.frequency === 'weekly' ? '每周完成' : '每月完成').fontSize(14).fontColor(this.palette.textSoft)
            this.quotaStepButton('−', 'checkin-quota-minus', this.quota > 1, () => { this.quota = Math.max(1, this.quota - 1); this.quotaText = this.quota.toString(); })
            TextInput({ text: this.quotaText, placeholder: '1' }).id('checkin-quota-value').type(InputType.Number)
              .width(52).height(40).fontSize(15).fontColor(this.palette.text).textAlign(TextAlign.Center)
              .onBlur(() => { this.quotaText = this.quota.toString(); })
              .backgroundColor(Materials.input(this.palette)).borderRadius(12)
              .onChange((value: string) => {
                const digits = value.replace(/[^0-9]/g, '');
                this.quotaText = digits;
                const parsed = Math.floor(Number(digits));
                if (parsed > this.maxQuota()) {
                  this.quota = this.maxQuota(); this.quotaText = this.quota.toString();
                } else {
                  this.quota = Math.max(1, Number.isFinite(parsed) && parsed > 0 ? parsed : 1);
                }
              })
            this.quotaStepButton('+', 'checkin-quota-plus', this.quota < this.maxQuota(), () => { this.quota = Math.min(this.maxQuota(), this.quota + 1); this.quotaText = this.quota.toString(); })
            Text('次').fontSize(14).fontColor(this.palette.textSoft).layoutWeight(1)
          }.width('100%').alignItems(VerticalAlign.Center)
          Text('可集中在一天完成，某天可多次').fontSize(12).fontColor(this.palette.textSoft).width('100%')
          Row() {
            Text('未达标顺延到下一期').fontSize(13).fontColor(this.palette.text).layoutWeight(1)
            Toggle({ type: ToggleType.Switch, isOn: this.carryOver }).id('checkin-quota-carry').selectedColor(this.palette.accent)
              .onChange((value: boolean) => { this.carryOver = value; })
          }.width('100%')
          Row() {
            Text('置顶显示').fontSize(13).fontColor(this.palette.text).layoutWeight(1)
            Toggle({ type: ToggleType.Switch, isOn: this.quotaPinned }).id('checkin-quota-pin').selectedColor(this.palette.accent)
              .onChange((value: boolean) => { this.quotaPinned = value; })
          }.width('100%')
        }.width('100%').transition(Motion.reveal())
      }
      if (this.frequency === 'weekly' && !this.quotaMode) {
        Row({ space: 4 }) {
          ForEach(this.weekOrder, (day: number) => {
            Button(this.weekLabel(day), { type: ButtonType.Normal, stateEffect: false }).id('checkin-weekday-' + day).height(44).layoutWeight(1).padding(0)
              .fontSize(14).fontColor(this.weekdays.includes(day) ? this.palette.accent : this.palette.textSoft)
              .backgroundColor(this.weekdays.includes(day) ? this.palette.accentSoft : Materials.input(this.palette)).borderRadius(10)
              .scale({ x: ButtonFeedback.scale(this.pressedButton, 'weekday-' + day), y: ButtonFeedback.scale(this.pressedButton, 'weekday-' + day) }).animation(Motion.quick())
              .onTouch((event: TouchEvent) => { this.pressedButton = ButtonFeedback.next(this.pressedButton, 'weekday-' + day, event.type); })
              .onClick(() => { this.pressedButton = ''; this.toggleWeek(day); })
          }, (day: number): string => day.toString())
        }.width('100%').transition(Motion.reveal())
      }
      if (this.frequency === 'monthly' && !this.quotaMode) {
        Column({ space: 6 }) {
          ForEach(this.monthRows, (offset: number) => {
            Row({ space: 4 }) {
              ForEach(this.columns, (column: number) => { this.monthDay(offset + column) }, (column: number): string => column.toString())
            }.width('100%')
          }, (offset: number): string => offset.toString())
          Text('没有所选日期的月份将跳过').fontSize(12).fontColor(this.palette.textSoft).lineHeight(18).width('100%').margin({ top: 4 })
        }.width('100%').transition(Motion.reveal())
      }
    }.width('100%').padding(14).clip(false)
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
      Text(this.currentGroup() ? '已选分组：' + this.currentGroup() + ' · 随计划保存' : '未分组，可选择或新建')
        .fontSize(12).lineHeight(18).fontColor(this.currentGroup() ? this.palette.accent : this.palette.textSoft).width('100%')
    }.id('checkin-groups').width('100%').padding(14).alignItems(HorizontalAlign.Start).clip(false)
  }

  @Builder private incrementSectionBody() {
    Column({ space: 12 }) {
      Row({ space: 12 }) {
        Column({ space: 4 }) {
          Text('自动递增/接续').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette.text).width('100%')
          Text('后续周期自动接续名称中的数字').fontSize(12).fontColor(this.palette.textSoft).lineHeight(18).width('100%')
        }.layoutWeight(1)
        Toggle({ type: ToggleType.Switch, isOn: $$this.autoIncrement }).id('checkin-auto-increment').selectedColor(this.palette.accent)
          .onChange((value: boolean) => this.changeAutoIncrement(value))
      }.width('100%')
      if (this.autoIncrement) {
        Column({ space: 12 }) {
          Text(this.pattern().mode === 'range' ? '步长（每期数量）' : '步长（每次增加）').fontSize(14).fontColor(this.palette.text).width('100%')
          TextInput({ text: this.step, placeholder: '1' }).id('checkin-step').type(InputType.Number).height(46)
            .fontColor(this.palette.text).backgroundColor(Materials.input(this.palette)).borderRadius(12)
            .onFocus(() => this.onInputFocus('checkin-step')).onBlur(() => this.onInputBlur('checkin-step'))
            .onChange((value: string) => { this.step = value; this.error = ''; })
          Text(this.preview()).id('checkin-next-preview').fontSize(13).fontColor(this.palette.accent).lineHeight(20).width('100%')

        }.width('100%').transition(Motion.reveal())
      }
    }.width('100%').padding(14).clip(false)
  }

  @Builder private saveButton() {
    Button('保存', { type: ButtonType.Normal, stateEffect: false }).id('checkin-save').width('100%').height(46).borderRadius(12)
      .fontSize(16).fontColor(this.palette.accent).attributeModifier(new PlanerControlModifier(this.palette, true))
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

  @Builder private sheetMainScroll(topInset: () => number) {
      Scroll(this.scroller) {
        Column({ space: 18 }) {
          MaterialSection({ palette: this.palette, viewportId: 'checkin-editor-scroll', content: () => { this.nameSectionBody(); } }).width('100%')
          if (this.item.id && this.progressDate) {
            MaterialSection({ palette: this.palette, viewportId: 'checkin-editor-scroll', content: () => { this.progressSectionBody(); } }).width('100%')
          }
          MaterialSection({ palette: this.palette, viewportId: 'checkin-editor-scroll', content: () => { this.dateSectionBody(); } }).width('100%')
          MaterialSection({ palette: this.palette, viewportId: 'checkin-editor-scroll', content: () => { this.frequencySectionBody(); } }).width('100%')
          if (this.data.settings.showGroups) {
            MaterialSection({ palette: this.palette, viewportId: 'checkin-editor-scroll', content: () => { this.groupSectionBody(); } }).width('100%')
          }
          MaterialSection({ palette: this.palette, viewportId: 'checkin-editor-scroll', content: () => { this.incrementSectionBody(); } }).width('100%')
        }.width('100%').padding({ left: 16, right: 16, top: topInset() + 4, bottom: 24 }).constraintSize({ maxWidth: 680 }).clip(false)
      }.id('checkin-editor-scroll').width('100%').layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Auto).edgeEffect(EdgeEffect.Spring)
        .onAreaChange(() => this.viewportChanged()).onDidScroll(() => EditorMaterialRefresh.request(this.getUIContext()))
  }

  build() {
    Column() {
      SheetScrollFrame({ palette: this.palette, fadeTail: 6, viewportId: 'checkin-editor-scroll',
        header: () => { this.sheetMainHeader(); }, content: (topInset: () => number) => { this.sheetMainScroll(topInset); } }).width('100%').layoutWeight(1)
      Divider().color(this.palette.border).opacity(0.6)
      Column({ space: 8 }) {
        if (this.error) Text(this.error).id('checkin-editor-error').fontSize(13).fontColor(this.palette.danger).width('100%')
        MaterialButtonScope({ palette: this.palette, controlHeight: 46, content: () => { this.saveButton(); } }).width('100%').height(46)
      }.width('100%').padding({ left: 20, right: 20, top: 12, bottom: 18 }).constraintSize({ maxWidth: 680 })
    }.width('100%').height('100%').backgroundColor(Color.Transparent)
  }
}

