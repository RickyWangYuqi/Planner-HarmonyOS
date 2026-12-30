import { Palette } from '../theme/Theme';
import { Materials, Motion } from '../theme/Appearance';
import { fromKey, todayKey } from '../model/PlanerEngine';
import { IconButton } from './IconButton';
import { PlanerIcon } from './PlanerIcon';

@Component
export struct PlanerCalendar {
  @Prop @Watch('syncMonth') value: string = '';
  @Prop @Watch('minimumChanged') minDate: string = '';
  @Prop compact: boolean = false;
  @Prop checkInPicker: boolean = false;
  // 已选今天时仍可在翻月后点「设为今天」回到本月。
  @Prop @Watch('syncMonth') monthReset: number = 0;
  @Prop marks: string[] = [];
  @Prop palette: Palette = new Palette();
  onSelect: (key: string) => void = (_key: string): void => {};
  @State private year: number = new Date().getFullYear();
  @State private month: number = new Date().getMonth();
  private week: string[] = ['一', '二', '三', '四', '五', '六', '日'];
  private rows: number[] = [0, 1, 2, 3, 4, 5];
  private columns: number[] = [0, 1, 2, 3, 4, 5, 6];

  aboutToAppear(): void {
    this.syncMonth();
  }

  private syncMonth(): void {
    let key = this.value;
    if (this.checkInPicker) {
      // 手输时按年月定位。2 月 30 日不能让 Date 自动滚到 3 月，只有完整匹配的日期才选中。
      const month = key.slice(0, 7);
      if (!/^\d{4}-(0[1-9]|1[0-2])$/.test(month) || month < '0100-01') return;
      key = month + '-01';
    } else if (!key || key < this.minDate) {
      key = this.minDate > todayKey() ? this.minDate : todayKey();
    }
    const date = fromKey(key);
    this.year = date.getFullYear();
    this.month = date.getMonth();
  }

  private minimumChanged(): void {
    // 起始日期跨月时，尚未选择的截止日历跟随到可选月份。
    if (!this.value || this.value < this.minDate) this.syncMonth();
  }

  private moveMonth(offset: number): void {
    const date = new Date(this.year, this.month + offset, 1);
    if (this.checkInPicker && (date.getFullYear() < 100 || date.getFullYear() > 9999)) return;
    this.getUIContext().animateTo(Motion.quick(), () => {
      this.year = date.getFullYear();
      this.month = date.getMonth();
    });
  }

  private monthKey(): string {
    const year = this.checkInPicker ? this.year.toString().padStart(4, '0') : this.year.toString();
    return `${year}-${(this.month + 1).toString().padStart(2, '0')}`;
  }

  private day(index: number, calendarMonth: string): number {
    const first = fromKey(calendarMonth + '-01');
    const offset = (first.getDay() + 6) % 7;
    const day = index - offset + 1;
    const count = new Date(first.getFullYear(), first.getMonth() + 1, 0).getDate();
    return day > 0 && day <= count ? day : 0;
  }

  private dateKey(index: number, calendarMonth: string): string {
    return `${calendarMonth}-${this.day(index, calendarMonth).toString().padStart(2, '0')}`;
  }

  private visibleRows(calendarMonth: string): number[] {
    if (!this.compact) return this.rows;
    const first = fromKey(calendarMonth + '-01');
    const offset = (first.getDay() + 6) % 7;
    const days = new Date(first.getFullYear(), first.getMonth() + 1, 0).getDate();
    // 宽表单省去全空的最后一周，日期触控仍保留44vp。
    return this.rows.slice(0, Math.ceil((offset + days) / 7));
  }

  private disabled(index: number, calendarMonth: string): boolean {
    return this.day(index, calendarMonth) === 0 || (this.minDate.length > 0 && this.dateKey(index, calendarMonth) < this.minDate);
  }

  private selectDate(index: number, calendarMonth: string): void {
    if (this.disabled(index, calendarMonth)) return;
    this.getUIContext().animateTo(Motion.quick(), () => this.onSelect(this.dateKey(index, calendarMonth)));
  }

  private cellColor(key: string): ResourceColor {
    if (key !== this.value) return Color.Transparent;
    return this.checkInPicker ? Materials.choiceFill(this.palette) : Materials.inset(this.palette, true);
  }

  private dayColor(key: string): ResourceColor {
    if (this.checkInPicker) return key === this.value ? this.palette.accentStrong : this.palette.text;
    return key === this.value || key === todayKey() ? this.palette.accent : this.palette.text;
  }

  @Builder
  private dateCell(index: number, calendarMonth: string) {
    if (this.day(index, calendarMonth) > 0) {
      Button({ type: ButtonType.Normal }) {
        Stack({ alignContent: Alignment.Bottom }) {
          Text(this.day(index, calendarMonth).toString()).fontSize(14)
            .fontWeight(this.dateKey(index, calendarMonth) === this.value || this.dateKey(index, calendarMonth) === todayKey() ? FontWeight.Bold : FontWeight.Normal)
            .fontColor(this.dayColor(this.dateKey(index, calendarMonth)))
            .width('100%').height(44).textAlign(TextAlign.Center)
          if (this.marks.includes(this.dateKey(index, calendarMonth))) {
            Row().width(5).height(3).borderRadius(1.5).backgroundColor(this.palette.accent).margin({ bottom: 4 })
          }
        }
      }
      .id(this.checkInPicker ? 'checkin-calendar-' + this.dateKey(index, calendarMonth) : '')
      .layoutWeight(1).height(44).padding(0).borderRadius(this.checkInPicker ? 12 : 10)
      .backgroundColor(this.cellColor(this.dateKey(index, calendarMonth)))
      .borderWidth(this.checkInPicker ? 1 : 0)
      .borderColor(this.checkInPicker && this.dateKey(index, calendarMonth) === this.value ?
        Materials.choiceBorder(this.palette) : Color.Transparent)
      .opacity(this.disabled(index, calendarMonth) ? 0.3 : 1).enabled(!this.disabled(index, calendarMonth))
      .accessibilityText(this.dateKey(index, calendarMonth) +
        (this.checkInPicker && this.dateKey(index, calendarMonth) === this.value ? '，已选择' : ''))
      .onClick(() => this.selectDate(index, calendarMonth))
    } else {
      Blank().layoutWeight(1).height(44)
    }
  }

  @Builder private monthButton(offset: number) {
    if (this.checkInPicker) {
      Button({ type: ButtonType.Normal }) {
        PlanerIcon({ icon: offset < 0 ? 'left' : 'right', iconSize: 16, color: this.palette.textSoft })
      }.id(offset < 0 ? 'checkin-month-back' : 'checkin-month-forward')
        .width(44).height(44).padding(0).borderRadius(12).backgroundColor(Color.Transparent)
        .accessibilityText(offset < 0 ? '上个月' : '下个月').onClick(() => this.moveMonth(offset))
    } else {
      IconButton({ icon: offset < 0 ? 'left' : 'right', palette: this.palette,
        label: offset < 0 ? '上个月' : '下个月', onTap: () => this.moveMonth(offset) })
    }
  }

  build() {
    Column({ space: 4 }) {
      Row() {
        this.monthButton(-1)
        Text(`${this.year} 年 ${this.month + 1} 月`).layoutWeight(1).fontSize(15)
          .fontWeight(FontWeight.Bold).fontColor(this.palette.text).textAlign(TextAlign.Center)
        this.monthButton(1)
      }.width('100%')
      Row() {
        ForEach(this.week, (day: string) => {
          Text(day).layoutWeight(1).height(26).fontSize(12)
            .fontColor(this.palette.textFaint).textAlign(TextAlign.Center)
        }, (day: string) => day)
      }.width('100%')
      // 月键同时固定离场网格的日期，动画期间也不会读到下一个月。
      ForEach([this.monthKey()], (calendarMonth: string) => {
        Column({ space: 2 }) {
          ForEach(this.visibleRows(calendarMonth), (row: number) => {
            Row({ space: 2 }) {
              ForEach(this.columns, (column: number) => {
                this.dateCell(row * 7 + column, calendarMonth)
              }, (column: number) => column.toString())
            }.width('100%')
          }, (row: number) => row.toString())
        }.width('100%').transition(Motion.reveal())
      }, (calendarMonth: string) => calendarMonth)
    }.width('100%').padding(this.checkInPicker ? 0 : 8).borderRadius(16)
      .backgroundColor(this.checkInPicker ? Color.Transparent : Materials.inset(this.palette))
  }
}
