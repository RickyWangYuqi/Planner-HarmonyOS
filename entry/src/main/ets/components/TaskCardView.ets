import { Task } from '../model/PlanerModel';
import { formatRange, taskDelayText, todayKey } from '../model/PlanerEngine';
import { Palette } from '../theme/Theme';
import { Materials, Motion } from '../theme/Appearance';
import { IconButton } from './IconButton';
import { PlanerIcon } from './PlanerIcon';
import { ToggleGuard } from './ToggleGuard';

// 列表与跟手浮层共用同一张卡片，拖动手势、定位及透明度交由宿主统一处理。
@Component
export struct TaskCardView {
  @Prop task: Task = new Task();
  @Prop order: number = 1;
  @Prop showNumber: boolean = false;
  @Prop showDefaultProgress: boolean = false;
  @Prop showDates: boolean = false;
  @Prop retainCompletedFutureUntilDue: boolean = false;
  @Prop viewedDate: string = '';
  @Prop realDate: string = todayKey();
  @Prop palette: Palette = new Palette();
  @Prop dragged: boolean = false;
  @Prop preview: boolean = false;
  onToggle: () => void = (): void => {};
  onEdit: () => void = (): void => {};
  private toggleGuard: ToggleGuard = new ToggleGuard();

  private toggleTask(): void {
    if (this.toggleGuard.accept(this.task.id, Date.now())) this.onToggle();
  }

  private delayLabel(): string {
    return taskDelayText(this.task, this.viewedDate || this.realDate, this.realDate);
  }

  private toggleLabel(): string {
    const retain = this.retainCompletedFutureUntilDue && this.task.dueDate && this.task.dueDate >= this.realDate;
    const early = !this.task.completed && this.task.scheduledDate && this.task.scheduledDate > this.realDate && this.task.dueDate;
    if (!this.task.completed && (this.showDates || early) && !retain) return '完成并归入历史，' + this.task.text;
    return (this.task.completed ? '标记为未完成，' : '标记为完成，') + this.task.text;
  }

  private showProgress(): boolean {
    return !this.task.completed && (this.task.progress !== null || this.showDefaultProgress);
  }

  // 日期、延期提示与进度条共用同一行并允许换行：未来日程的日期和进度并排，
  // 延期提示也不再单独占一行把进度条压到卡片底部。
  @Builder
  private dateChip() {
    Text(formatRange(this.task.startDate, this.task.dueDate)).fontSize(11).fontColor(this.palette.accent)
      .padding({ left: 7, right: 7, top: 3, bottom: 3 }).backgroundColor(this.palette.accentSoft).borderRadius(6)
      .margin({ right: 8, top: 2, bottom: 2 })
  }

  @Builder
  private delayChip() {
    Text(this.delayLabel()).fontSize(11).fontWeight(FontWeight.Medium)
      .fontColor(this.delayLabel().startsWith('预计') ? this.palette.accent : this.palette.danger)
      .padding({ left: 7, right: 7, top: 3, bottom: 3 }).borderRadius(7)
      .backgroundColor(this.delayLabel().startsWith('预计') ? this.palette.accentSoft : this.palette.dangerSoft)
      .margin({ right: 8, top: 2, bottom: 2 }).id('task-delay-' + this.task.id)
  }

  @Builder
  private progressChip() {
    Row({ space: 6 }) {
      Progress({ value: this.task.progress === null ? 0 : this.task.progress, total: 100, type: ProgressType.Linear })
        .width(65).color(this.palette.accent).backgroundColor(this.palette.border).style({ strokeWidth: 4 })
      Text((this.task.progress || 0).toString() + '%').fontSize(11).fontColor(this.palette.textSoft)
    }.margin({ right: 8, top: 2, bottom: 2 })
  }

  build() {
    Row({ space: 4 }) {
      Button({ type: ButtonType.Normal }) {
        if (this.task.completed) {
          PlanerIcon({ icon: 'check', color: Color.White, iconSize: 17 })
            .transition(Motion.reveal())
        }
      }
        .width(28).height(28).borderRadius(8)
        .backgroundColor(this.task.completed ? this.palette.accent : this.palette.panel)
        .border({ width: 1.5, color: this.task.completed ? this.palette.accent : this.palette.textFaint, radius: 8 })
        .margin({ left: 4, right: 8 }).padding(0)
        .responseRegion({ x: -8, y: -8, width: 44, height: 44 })
        .accessibilityText(this.toggleLabel())
        .id((this.preview ? 'preview-check-' : 'check-') + this.task.id).onClick(() => this.toggleTask())
      if (this.showNumber) {
        Text(this.order.toString()).fontSize(12).fontColor(this.palette.textSoft)
          .textAlign(TextAlign.Center).width(22).height(22).backgroundColor(this.palette.panel2).borderRadius(6)
      }
      Column({ space: 7 }) {
        Text(this.task.text).fontSize(15).lineHeight(22)
          .fontColor(this.task.completed ? this.palette.textFaint : this.palette.text)
          .decoration({ type: this.task.completed ? TextDecorationType.LineThrough : TextDecorationType.None })
          .width('100%').draggable(false)
        // 当日日程可能保留隐藏时间区间，是否显示日期须由所属分区明确传入。
        if ((this.showDates && !!this.task.dueDate) || this.delayLabel().length > 0 || this.showProgress()) {
          Flex({ direction: FlexDirection.Row, wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
            if (this.showDates && !!this.task.dueDate) {
              this.dateChip()
            }
            if (this.delayLabel().length > 0) {
              this.delayChip()
            }
            if (this.showProgress()) {
              this.progressChip()
            }
          }.width('100%')
        }
      }.layoutWeight(1).alignItems(HorizontalAlign.Start).padding({ left: 3 })
      Row() {
        IconButton({ icon: this.task.checkInId ? 'calendar' : 'edit',
          label: this.task.checkInId ? '查看打卡计划' : '编辑日程',
          palette: this.palette, onTap: () => this.onEdit() })
      }.id((this.preview ? 'preview-edit-' : 'edit-') + this.task.id)
    }.width('100%').padding({ left: 8, right: 2, top: 3, bottom: 3 })
      .backgroundColor(Materials.fallback(this.palette)).borderRadius(16)
      .backgroundBlurStyle(BlurStyle.COMPONENT_THIN, { colorMode: Materials.mode(this.palette) })
      .border({ width: this.dragged ? 1 : 0, color: this.palette.accent, style: BorderStyle.Dashed, radius: 16 })
  }
}
