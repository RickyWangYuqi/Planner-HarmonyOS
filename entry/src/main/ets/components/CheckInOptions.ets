import { CheckInItem, CheckInFrequency } from '../model/CheckInModel';
import { nextCheckInName, parseCheckInName, validDate } from '../model/CheckInEngine';
import { todayKey } from '../model/PlanerEngine';
import { Palette } from '../theme/Theme';
import { Materials, Motion, ButtonFeedback, PlanerControlModifier } from '../theme/Appearance';
import { MaterialButtonScope } from './MaterialButtonScope';
import { PlanerIcon } from './PlanerIcon';
import { CheckInNextName } from './CheckInNextName';
import { PlanerCalendar } from './CalendarPicker';

export type CheckInOptionKind = 'frequency' | 'step' | 'date';

// 只编辑本次面板的副本。遮罩、返回和取消都不回写，完成时才把对应字段交给主表单。
@Component
export struct CheckInOptions {
  @Prop source: CheckInItem = new CheckInItem();
  @Prop kind: CheckInOptionKind = 'frequency';
  @Prop initialWeek: string = '3';
  @Prop initialMonth: string = '3';
  @Prop palette: Palette = new Palette();
  @Prop maxBodyHeight: number = 450;
  @Prop keyboardInset: number = 0;
  onCancel: () => void = (): void => {};
  onDone: (value: CheckInItem, weekly: string, monthly: string) => void = (): void => {};
  @State private frequency: CheckInFrequency = 'daily';
  @State private quotaMode: boolean = false;
  @State private weekdays: number[] = [];
  @State private monthDays: number[] = [];
  @State private carryOver: boolean = false;
  @State private quotaPinned: boolean = true;
  @State private amount: string = '1';
  @State private dateText: string = '';
  @State private monthReset: number = 0;
  @State private pressedButton: string = '';
  private weeklyTarget: string = '3';
  private monthlyTarget: string = '3';
  private finished: boolean = false;
  private readonly weekOrder: number[] = [1, 2, 3, 4, 5, 6, 0];
  private readonly monthRows: number[] = [0, 7, 14, 21];
  private readonly columns: number[] = [1, 2, 3, 4, 5, 6, 7];

  aboutToAppear(): void {
    this.finished = false;
    this.dateText = this.source.startDate;
    this.frequency = this.source.frequency;
    this.quotaMode = this.source.quota > 0;
    this.weekdays = this.source.weekdays.slice();
    this.monthDays = this.source.monthDays.slice();
    this.carryOver = this.source.carryOver;
    this.quotaPinned = this.source.quotaPinned;
    this.weeklyTarget = this.initialWeek;
    this.monthlyTarget = this.initialMonth;
    this.amount = this.kind === 'step' ? this.source.step.toString() : this.source.quota.toString();
  }

  aboutToDisappear(): void { this.finished = true; this.pressedButton = ''; }

  private range(): boolean { return parseCheckInName(this.source.name).mode === 'range'; }
  private stepLabel(): string { return this.range() ? '每期数量' : '每次增加'; }
  private numberLabel(): string {
    return this.kind === 'step' ? this.stepLabel() : (this.frequency === 'weekly' ? '每周目标' : '每月目标');
  }

  private panelTitle(): string {
    if (this.kind === 'date') return '开始日期';
    return this.kind === 'step' ? this.stepLabel() : '重复频率';
  }

  private dateError(): string {
    if (validDate(this.dateText)) return '';
    if (!/^\d{4}-\d{2}-\d{2}$/.test(this.dateText)) return '请输入 8 位数字或 YYYY-MM-DD 格式的日期';
    const year = Number(this.dateText.slice(0, 4));
    const month = Number(this.dateText.slice(5, 7));
    if (year < 100) return '年份应为 0100 至 9999';
    if (month < 1 || month > 12) return '月份应为 1 至 12 月';
    const last = new Date(year, month, 0).getDate();
    return year + '年' + month + '月可选 1 至 ' + last + ' 日';
  }

  private inputDate(text: string): void {
    if (this.finished) return;
    this.dateText = /^\d{8}$/.test(text) ? text.slice(0, 4) + '-' + text.slice(4, 6) + '-' + text.slice(6) : text;
  }

  private pickDate(key: string): void {
    if (this.finished || !validDate(key)) return;
    this.getUIContext().getFocusController().clearFocus();
    this.dateText = key;
  }

  private pickToday(): void {
    if (this.finished) return;
    this.pickDate(todayKey());
    this.monthReset++;
  }

  private stepButtonSize(): number { return this.kind === 'step' ? 44 : 40; }

  private amountFontSize(): number {
    if (this.kind !== 'step') return 19;
    if (this.amount.length <= 4) return 26;
    return this.amount.length <= 7 ? 17 : 14;
  }

  private ruleLabel(value: CheckInFrequency, quota: boolean): string {
    if (value === 'daily') return '每天';
    if (value === 'weekly') return quota ? '每周按次数' : '每周固定星期';
    return quota ? '每月按次数' : '每月固定日期';
  }

  private rememberTarget(): void {
    if (this.kind !== 'frequency' || !this.quotaMode) return;
    if (this.frequency === 'weekly') this.weeklyTarget = this.amount;
    if (this.frequency === 'monthly') this.monthlyTarget = this.amount;
  }

  private chooseFrequency(value: CheckInFrequency, quota: boolean): void {
    if (this.finished || this.kind !== 'frequency') return;
    this.getUIContext().getFocusController().clearFocus();
    this.rememberTarget();
    this.pressedButton = '';
    // 菜单浮在当前面板上，不改变主表单高度。
    this.getUIContext().animateTo(Motion.quick(), () => {
      this.frequency = value;
      this.quotaMode = value !== 'daily' && quota;
      if (this.quotaMode) this.amount = value === 'weekly' ? this.weeklyTarget : this.monthlyTarget;
    });
  }

  private selectedDays(): number[] { return this.frequency === 'weekly' ? this.weekdays : this.monthDays; }
  private toggleDay(day: number): void {
    const list = this.selectedDays();
    const next = list.includes(day) ? list.filter((d: number): boolean => d !== day) : list.concat(day);
    if (this.frequency === 'weekly') this.weekdays = next;
    else this.monthDays = next;
  }

  private limit(): number {
    return this.kind === 'step' ? Number.MAX_SAFE_INTEGER : (this.frequency === 'weekly' ? 6 : 28);
  }
  private validAmount(): boolean {
    const n = Number(this.amount);
    return Number.isSafeInteger(n) && n > 0 && n <= this.limit();
  }

  private nextName(): string {
    if (!this.validAmount()) return '';
    const candidate = new CheckInItem();
    candidate.name = this.source.name;
    candidate.step = Number(this.amount);
    return nextCheckInName(candidate);
  }

  private validation(): string {
    if (this.kind === 'date') return this.dateError();
    if (this.kind === 'step') {
      if (!this.validAmount()) return '请填写有效的正整数';
      return this.nextName() ? '' : '下一期数字超出有效范围，请调小步长';
    }
    if (this.frequency === 'daily') return '';
    if (this.quotaMode) return this.validAmount() ? '' : '请输入 1 至 ' + this.limit() + ' 次';
    if (this.selectedDays().length) return '';
    return this.frequency === 'weekly' ? '请至少选择一个星期' : '请至少选择一个日期';
  }

  private canStep(direction: number): boolean {
    if (!this.validAmount()) return true;
    return direction > 0 ? Number(this.amount) < this.limit() : Number(this.amount) > 1;
  }

  private changeAmount(text: string): void { this.amount = text.replace(/[^0-9]/g, ''); }

  private stepBy(direction: number): void {
    if (!this.canStep(direction)) return;
    const value = Number(this.amount);
    // 首次步进只纠正空值或越界值，不再额外跳过一个有效数字。
    this.amount = (this.validAmount() ? value + direction : Math.min(this.limit(), Math.max(1, value))).toString();
  }

  private cancel(): void {
    if (this.finished) return;
    this.finished = true;
    this.onCancel();
  }

  private done(): void {
    if (this.finished || this.validation()) return;
    this.finished = true;
    const value = this.source.clone();
    if (this.kind === 'date') {
      value.startDate = this.dateText;
    } else if (this.kind === 'step') {
      value.step = Number(this.amount);
    } else {
      this.rememberTarget();
      value.frequency = this.frequency;
      value.weekdays = this.weekdays.slice();
      value.monthDays = this.monthDays.slice();
      value.quota = this.quotaMode ? Number(this.amount) : 0;
      value.carryOver = this.carryOver;
      value.quotaPinned = this.quotaPinned;
    }
    this.onDone(value, this.weeklyTarget, this.monthlyTarget);
  }

  private weekLabel(day: number): string { return ['日', '一', '二', '三', '四', '五', '六'][day]; }
  private switchRegion(): Rectangle { return { x: -6, y: -12, width: 48, height: 44 }; }

  private isRule(value: CheckInFrequency, quota: boolean): boolean {
    return this.frequency === value && this.quotaMode === quota;
  }

  @Builder private frequencyLabel(value: CheckInFrequency, quota: boolean) {
    // 文字按整行居中。勾选标记独立靠右，切换选项不改变文字的中心。
    Stack({ alignContent: Alignment.End }) {
      Text(this.ruleLabel(value, quota)).width('100%').textAlign(TextAlign.Center)
        .padding({ left: 30, right: 30 }).fontSize(15)
        .fontWeight(this.isRule(value, quota) ? FontWeight.Medium : FontWeight.Regular)
        .fontColor(this.isRule(value, quota) ? this.palette.accentStrong : this.palette.text)
      if (this.isRule(value, quota)) {
        PlanerIcon({ icon: 'check', iconSize: 16, color: this.palette.accentStrong }).margin({ right: 10 })
      }
    }.width('100%').constraintSize({ minHeight: 46 }).padding({ top: 6, bottom: 6 })
  }

  @Builder private frequencyOption(value: CheckInFrequency, quota: boolean) {
    MenuItem(this.frequencyLabel(value, quota))
      .id('checkin-frequency-' + value + (quota ? '-quota' : ''))
      .selected(this.isRule(value, quota)).selectIcon(false).padding(0)
      .accessibilityText(this.ruleLabel(value, quota) + (this.isRule(value, quota) ? '，已选择' : ''))
      .borderRadius(12).borderWidth(1)
      .backgroundColor(this.isRule(value, quota) ? Materials.choiceFill(this.palette) : Color.Transparent)
      .borderColor(this.isRule(value, quota) ? Materials.choiceBorder(this.palette) : Color.Transparent)
      .onClick(() => { this.chooseFrequency(value, quota); })
  }

  @Builder private frequencyChoices() {
    Menu() {
      this.frequencyOption('daily', false)
      this.frequencyOption('weekly', false)
      this.frequencyOption('monthly', false)
      this.frequencyOption('weekly', true)
      this.frequencyOption('monthly', true)
    }.width(196)
  }

  @Builder private modePicker() {
    Button({ type: ButtonType.Normal, stateEffect: false }) {
      Row({ space: 6 }) {
        Text('方式').fontSize(15).fontColor(this.palette.text).layoutWeight(1)
        Text(this.ruleLabel(this.frequency, this.quotaMode)).fontSize(15).fontWeight(FontWeight.Medium)
          .fontColor(this.palette.text)
        Stack() {
          PlanerIcon({ icon: 'up', iconSize: 13, color: this.palette.textSoft }).translate({ y: -4 })
          PlanerIcon({ icon: 'down', iconSize: 13, color: this.palette.textSoft }).translate({ y: 4 })
        }.width(16).height(20).accessibilityLevel('no')
      }.width('100%')
    }.id('checkin-rule-mode').width('100%').constraintSize({ minHeight: 48 }).borderRadius(10).padding(0)
      .backgroundColor(this.pressedButton === 'mode' ? Materials.choiceFill(this.palette) : Color.Transparent)
      .accessibilityText('选择重复方式，' + this.ruleLabel(this.frequency, this.quotaMode))
      .onTouch((event: TouchEvent) => { this.pressedButton = ButtonFeedback.next(this.pressedButton, 'mode', event.type); })
      .bindMenu(this.frequencyChoices(), { placement: Placement.BottomRight })
  }

  @Builder private dayButton(day: number, weekly: boolean) {
    Button(weekly ? this.weekLabel(day) : day.toString(), { type: ButtonType.Normal, stateEffect: false })
      .id((weekly ? 'checkin-weekday-' : 'checkin-monthday-') + day).height(44).layoutWeight(1).padding(0)
      .fontSize(weekly ? 15 : 14).fontWeight(this.selectedDays().includes(day) ? FontWeight.Bold : FontWeight.Regular)
      .fontColor(this.selectedDays().includes(day) ? this.palette.accentStrong : this.palette.textSoft)
      .backgroundColor(this.selectedDays().includes(day) ? Materials.choiceFill(this.palette) : Color.Transparent)
      .borderRadius(12).borderWidth(1)
      .borderColor(this.selectedDays().includes(day) ? Materials.choiceBorder(this.palette) :
        (weekly ? this.palette.border : Color.Transparent))
      .accessibilityText((weekly ? '周' + this.weekLabel(day) : '每月' + day + '日') +
        (this.selectedDays().includes(day) ? '，已选择' : '，未选择'))
      .scale({ x: ButtonFeedback.scale(this.pressedButton, 'day-' + day), y: ButtonFeedback.scale(this.pressedButton, 'day-' + day) })
      .animation(Motion.quick())
      .onTouch((event: TouchEvent) => { this.pressedButton = ButtonFeedback.next(this.pressedButton, 'day-' + day, event.type); })
      .onClick(() => { this.pressedButton = ''; this.toggleDay(day); })
  }

  @Builder private dayOptions() {
    Column({ space: 4 }) {
      Row({ space: 8 }) {
        Text('打卡日').fontSize(15).fontColor(this.palette.text).layoutWeight(1)
        Text(this.selectedDays().length ? '已选 ' + this.selectedDays().length + ' 天' : '至少选一天')
          .fontSize(13).fontColor(this.palette.textSoft)
      }.width('100%').constraintSize({ minHeight: 38 })
      if (this.frequency === 'weekly') {
        Row({ space: 4 }) {
          ForEach(this.weekOrder, (day: number) => { this.dayButton(day, true) }, (day: number): string => day.toString())
        }.width('100%')
      } else {
        ForEach(this.monthRows, (offset: number) => {
          Row({ space: 4 }) {
            ForEach(this.columns, (column: number) => { this.dayButton(offset + column, false) },
              (column: number): string => column.toString())
          }.width('100%')
        }, (offset: number): string => offset.toString())
        // 末行余下四格留给短月规则，勾选 29 至 31 日不再长出一行或移动触点。
        Row({ space: 4 }) {
          this.dayButton(29, false)
          this.dayButton(30, false)
          this.dayButton(31, false)
          Column() {
            if (this.monthDays.some((day: number): boolean => day > 28)) {
              Text('当月没有的日期会自动跳过').id('checkin-short-month')
                .fontSize(12).lineHeight(18).fontColor(this.palette.textSoft).width('100%')
            }
          }.layoutWeight(4).margin({ left: 12 })
        }.width('100%').alignItems(VerticalAlign.Center)
      }
    }.width('100%')
  }

  @Builder private stepButtonContent(direction: number) {
    Button({ type: ButtonType.Circle, stateEffect: false }) {
      Image(direction > 0 ? $r('app.media.plus') : $r('app.media.minus'))
        .width(this.kind === 'step' ? 21 : 17).height(this.kind === 'step' ? 21 : 17)
        .fillColor(this.palette.accentStrong).draggable(false).accessibilityLevel('no')
    }.id((this.kind === 'step' ? 'checkin-step-' : 'checkin-quota-') + (direction > 0 ? 'plus' : 'minus'))
      .width(this.stepButtonSize()).height(this.stepButtonSize()).padding(0).borderRadius(this.stepButtonSize() / 2)
      .responseRegion(this.kind === 'step' ? { x: 0, y: 0, width: 44, height: 44 } : { x: -2, y: -2, width: 44, height: 44 })
      .attributeModifier(new PlanerControlModifier(this.palette))
      .enabled(this.canStep(direction)).opacity(this.canStep(direction) ? 1 : 0.4)
      .accessibilityText((direction > 0 ? '增加' : '减少') + (this.kind === 'step' ? '步长' : '目标次数'))
      .scale({ x: ButtonFeedback.scale(this.pressedButton, direction.toString()),
        y: ButtonFeedback.scale(this.pressedButton, direction.toString()) }).animation(Motion.quick())
      .onTouch((event: TouchEvent) => { this.pressedButton = ButtonFeedback.next(this.pressedButton, direction.toString(), event.type); })
      .onClick(() => { this.pressedButton = ''; this.stepBy(direction); })
  }

  @Builder private stepButton(direction: number) {
    MaterialButtonScope({ palette: this.palette, controlHeight: this.stepButtonSize(), radius: this.stepButtonSize() / 2,
      touchExpansion: this.kind === 'step' ? 0 : 2, content: () => { this.stepButtonContent(direction); } })
      .width(this.stepButtonSize()).height(this.stepButtonSize())
  }

  @Builder private numberControls() {
    Row({ space: this.kind === 'step' ? 10 : 8 }) {
      this.stepButton(-1)
      TextInput({ text: this.amount, placeholder: '—' }).id(this.kind === 'step' ? 'checkin-step' : 'checkin-quota-value')
        .type(InputType.Number).selectAll(true).maxLength(32).layoutWeight(1).height(44)
        .fontSize(this.amountFontSize()).fontWeight(FontWeight.Bold)
        .fontColor(this.validation() ? this.palette.danger : this.palette.text)
        .backgroundColor(Color.Transparent).borderRadius(0).borderWidth({ bottom: 1 })
        .borderColor(this.validation() ? this.palette.danger : '#50' + this.palette.accent.substring(1))
        .padding({ left: 0, right: 0 }).textAlign(TextAlign.Center)
        .accessibilityText(this.numberLabel() + (this.validation() ? '，' + this.validation() : ''))
        .onChange((value: string) => this.changeAmount(value))
        .onBlur(() => { if (this.validAmount()) this.amount = Number(this.amount).toString(); })
      this.stepButton(1)
    }.width(this.kind === 'step' ? 180 : 150).constraintSize({ maxWidth: '100%' })
      .alignItems(VerticalAlign.Center)
  }

  @Builder private numberRow() {
    if (this.kind === 'step') {
      // 窄窗口或大字体下把整组控件换到下一行，数字变化不挪动加减按钮。
      Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center, justifyContent: FlexAlign.SpaceBetween }) {
        Text(this.stepLabel()).id('checkin-step-title').fontSize(17).fontWeight(FontWeight.Medium)
          .fontColor(this.palette.text).margin({ right: 8 })
        this.numberControls()
      }.width('100%')
    } else {
      Row({ space: 10 }) {
        Column({ space: 3 }) {
          Text(this.numberLabel()).fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette.text).width('100%')
          if (!this.validAmount()) {
            Text(this.validation()).id('checkin-option-error').fontSize(12).fontColor(this.palette.danger).width('100%')
          } else {
            Text('1 至 ' + this.limit() + ' 次').fontSize(12).fontColor(this.palette.textSoft).width('100%')
          }
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        this.numberControls()
      }.width('100%').constraintSize({ minHeight: 48 }).alignItems(VerticalAlign.Center)
    }
  }

  @Builder private quotaOptions() {
    Column({ space: 6 }) {
      this.numberRow()
      Text('同一天可多次打卡，不生成日程。').fontSize(12).lineHeight(18).fontColor(this.palette.textSoft).width('100%')
      Divider().strokeWidth(1).color(this.palette.text).opacity(0.12).margin({ top: 4, bottom: 2 })
      Row({ space: 12 }) {
        Text('未完成次数顺延到下期').fontSize(14).fontColor(this.palette.text).layoutWeight(1)
          .onClick(() => { this.carryOver = !this.carryOver; })
        Toggle({ type: ToggleType.Switch, isOn: this.carryOver }).id('checkin-quota-carry')
          .margin(0).responseRegion(this.switchRegion()).selectedColor(this.palette.accent)
          .accessibilityText('未完成次数顺延到下期').onChange((value: boolean) => { this.carryOver = value; })
      }.width('100%').constraintSize({ minHeight: 44 })
      Row({ space: 12 }) {
        Text('置顶显示').fontSize(14).fontColor(this.palette.text).layoutWeight(1)
          .onClick(() => { this.quotaPinned = !this.quotaPinned; })
        Toggle({ type: ToggleType.Switch, isOn: this.quotaPinned }).id('checkin-quota-pin')
          .margin(0).responseRegion(this.switchRegion()).selectedColor(this.palette.accent)
          .accessibilityText('置顶显示').onChange((value: boolean) => { this.quotaPinned = value; })
      }.width('100%').constraintSize({ minHeight: 44 })
    }.width('100%')
  }

  @Builder private stepNameRow(current: boolean) {
    Row({ space: 8 }) {
      Text(current ? '本期' : '下一期').fontSize(13).fontColor(this.palette.textSoft)
        .width('46fp').margin({ top: 2 })
      if (!current && this.validation()) {
        Text('—').layoutWeight(1).fontSize(16).fontColor(this.palette.textSoft)
      } else {
        CheckInNextName({ name: current ? this.source.name : this.nextName(), current: current,
          palette: this.palette, nodeId: current ? 'checkin-step-current' : 'checkin-step-preview' }).layoutWeight(1)
      }
    }.width('100%').alignItems(VerticalAlign.Top)
  }

  @Builder private comparison() {
    Column({ space: 6 }) {
      this.stepNameRow(true)
      this.stepNameRow(false)
    }.id('checkin-step-comparison').width('100%').accessibilityGroup(true)
      .accessibilityText('本期，' + this.source.name + (this.validation() ? '' : '，下一期，' + this.nextName()))
  }

  @Builder private dateOptions() {
    Column({ space: 6 }) {
      Row({ space: 10 }) {
        PlanerIcon({ icon: 'calendar', iconSize: 19, color: this.palette.textSoft })
        TextInput({ text: this.dateText, placeholder: 'YYYY-MM-DD' }).id('checkin-start-date')
          .layoutWeight(1).height(46).padding(0).maxLength(10).selectAll(true)
          .fontSize(18).fontWeight(FontWeight.Medium).backgroundColor(Color.Transparent).borderRadius(0)
          .fontColor(this.validation() ? this.palette.danger : this.palette.text)
          .accessibilityText('输入开始日期，年、月、日' + (this.validation() ? '，' + this.validation() : ''))
          .onChange((text: string) => this.inputDate(text))
        Button('设为今天', { type: ButtonType.Normal }).id('checkin-date-today').height(44)
          .constraintSize({ minWidth: 64 }).padding(0).fontSize(15).fontWeight(FontWeight.Medium)
          .fontColor(this.palette.accentStrong).backgroundColor(Color.Transparent)
          .accessibilityText('开始日期设为今天').onClick(() => this.pickToday())
      }.width('100%')
      Divider().color(this.palette.border).opacity(0.7)
      if (this.validation()) {
        Text(this.validation()).id('checkin-date-error').fontSize(13).fontColor(this.palette.danger).width('100%')
      }
      PlanerCalendar({ value: this.dateText, checkInPicker: true, monthReset: this.monthReset, palette: this.palette,
        onSelect: (key: string): void => this.pickDate(key) }).width('100%')
    }.width('100%')
  }

  @Builder private optionBody() {
    Column({ space: 10 }) {
      if (this.kind === 'date') {
        this.dateOptions()
      } else {
        this.modePicker()
        if (this.frequency !== 'daily') {
          Divider().strokeWidth(1).color(this.palette.text).opacity(0.12)
          if (this.quotaMode) { this.quotaOptions() } else { this.dayOptions() }
        }
      }
    }.width('100%').padding({ top: 4, bottom: 4 })
  }

  @Builder private doneButton() {
    Button('完成', { type: ButtonType.Normal, stateEffect: false }).id('checkin-option-done')
      .width('100%').height(46).borderRadius(14).fontSize(16).fontColor(this.palette.accent)
      .attributeModifier(new PlanerControlModifier(this.palette, true))
      .enabled(!this.validation()).opacity(this.validation() ? 0.45 : 1)
      .accessibilityText(this.validation() ? '完成，' + this.validation() : '完成')
      .scale({ x: ButtonFeedback.scale(this.pressedButton, 'done'), y: ButtonFeedback.scale(this.pressedButton, 'done') })
      .animation(Motion.quick())
      .onTouch((event: TouchEvent) => { this.pressedButton = ButtonFeedback.next(this.pressedButton, 'done', event.type); })
      .onClick(() => this.done())
  }

  // 自定义表单保留数字输入和预览，操作行与系统确认框共用按钮、分隔线的系统资源。
  @Builder private stepAction(apply: boolean) {
    Button(apply ? '完成' : '取消', { type: ButtonType.Capsule })
      .id(apply ? 'checkin-option-done' : 'checkin-step-cancel')
      .buttonStyle(ButtonStyleMode.TEXTUAL).backgroundColor(Color.Transparent)
      .layoutWeight(1).height($r('sys.float.ohos_id_button_height'))
      .responseRegion({ x: 0, y: -2, width: '100%', height: 44 })
      .fontSize($r('sys.float.alertdialog_normal_button_text_font_size')).fontWeight(FontWeight.Medium)
      .fontColor(apply ? this.palette.accent : this.palette.textSoft)
      .enabled(!apply || !this.validation())
      .accessibilityText(apply ? (this.validation() ? '完成，' + this.validation() : '完成') : '取消')
      .onClick(() => {
        if (apply) this.done();
        else this.cancel();
      })
  }

  @Builder private stepDialogBody() {
    Column({ space: 12 }) {
      // 只有长名称预览滚动。键盘弹起后，调节和确认都留在预览下方。
      Scroll() {
        this.comparison()
      }.id('checkin-step-scroll').width('100%').align(Alignment.Top)
        .constraintSize({ maxHeight: Math.max(48, Math.min(226, this.maxBodyHeight - this.keyboardInset - 60)) })
        .scrollBar(BarState.Auto)
      Divider().strokeWidth(1).color(this.palette.text).opacity(0.12).accessibilityLevel('no')
      this.numberRow()
      if (this.validation()) {
        Text(this.validation()).id('checkin-step-error').fontSize(13).fontColor(this.palette.danger)
          .width('100%').textAlign(TextAlign.End)
      }
      Row({ space: $r('sys.float.ohos_id_dialog_divider_padding_horizon') }) {
        this.stepAction(false)
        Divider().vertical(true).height($r('sys.float.ohos_id_dialog_divider_height'))
          .strokeWidth(1).color($r('sys.color.alertdialog_divider_color'))
          .accessibilityLevel('no')
        this.stepAction(true)
      }.width('100%')
    }.id('checkin-step-dialog').width('100%').padding({ left: 16, right: 16, top: 18, bottom: 14 })
  }

  @Builder private sheetBody() {
    Column({ space: 10 }) {
      Row() {
        Text(this.panelTitle()).id('checkin-option-title')
          .fontSize(19).fontWeight(FontWeight.Bold).fontColor(this.palette.text).layoutWeight(1)
        Button('取消', { type: ButtonType.Normal }).id('checkin-option-cancel').height(44)
          .constraintSize({ minWidth: 48 }).fontSize(15).fontColor(this.palette.textSoft)
          .padding(0).backgroundColor(Color.Transparent).onClick(() => this.cancel())
      }.width('100%')
      Scroll() { this.optionBody() }.id('checkin-options-scroll').width('100%').align(Alignment.Top)
        .constraintSize({ maxHeight: Math.max(56, this.maxBodyHeight - this.keyboardInset) }).scrollBar(BarState.Auto)
        .nestedScroll({ scrollForward: NestedScrollMode.SELF_ONLY, scrollBackward: NestedScrollMode.SELF_ONLY })
      MaterialButtonScope({ palette: this.palette, controlHeight: 46, content: () => { this.doneButton(); } })
        .width('100%').height(46)
    }.id('checkin-options').width('100%').padding({ left: 20, right: 20, top: 12, bottom: 20 + this.keyboardInset })
  }

  build() {
    if (this.kind === 'step') {
      this.stepDialogBody()
    } else {
      this.sheetBody()
    }
  }
}
