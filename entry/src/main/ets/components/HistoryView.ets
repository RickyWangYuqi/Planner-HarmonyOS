import { ScrollHeaderMotion } from '../theme/ScrollHeaderMotion';
import { ArchiveList, ArchivePosition, ArchiveRow } from './ArchiveList';
import { HdsNavigation, HdsNavigationTitleMode, HdsNavigationTitleBarStyle, ScrollEffectType, hdsMaterial } from '@kit.UIDesignKit';
import { Task, HistoryEntry } from '../model/PlanerModel';
import { formatFull } from '../model/PlanerEngine';
import { Palette } from '../theme/Theme';
import { IconButton } from './IconButton';
import { PlanerIcon } from './PlanerIcon';
import { HistoryBackButton } from './HistoryBackButton';
import { MaterialTextButton } from './MaterialTextButton';

@Component
export struct HistoryView {
  @State private headerMotion: ScrollHeaderMotion = new ScrollHeaderMotion();
  @Prop windowWidth: number = 0;
  @Prop @Watch('rebuild') history: HistoryEntry[] = [];
  @Prop palette: Palette = new Palette();
  @State private rows: ArchiveRow[] = [];
  readingPosition: ArchivePosition = new ArchivePosition();
  onBack: () => void = () => {};
  onRestore: (task: Task, date: string) => void = () => {};
  onDelete: (task: Task, date: string) => void = () => {};
  onClear: () => void = () => {};

  aboutToAppear(): void { this.rebuild(); }

  private rebuild(): void {
    const rows: ArchiveRow[] = [];
    const entries = this.history.slice().sort((a: HistoryEntry, b: HistoryEntry) => b.date.localeCompare(a.date));
    entries.forEach((entry: HistoryEntry) => {
      entry.tasks.forEach((task: Task, index: number) => {
        rows.push({ key: entry.date + '/' + task.id, date: entry.date, count: entry.tasks.length,
          first: index === 0, last: index === entry.tasks.length - 1, task: task });
      });
    });
    this.rows = rows;
  }

  private headerStyle(): HdsNavigationTitleBarStyle {
    return {
      backgroundStyle: { backgroundColor: Color.Transparent },
      contentStyle: { titleStyle: { mainTitleColor: this.palette.text } }
    };
  }

  @Builder
  private fixedHeader() {
    Row({ space: 10 }) {
      Stack() {
        HistoryBackButton({ palette: this.palette, onBack: () => this.onBack() })
      }.width(44).height(44).clip(false)
        .scale({ x: this.headerMotion.bounceScale(), y: this.headerMotion.bounceScale() })
        .translate({ y: this.headerMotion.translateY() })
      Text('历史日程').fontSize(22).fontWeight(FontWeight.Bold).fontColor(this.palette.text).layoutWeight(1)
        .id('history-title')
        .scale({ x: this.headerMotion.bounceScale(), y: this.headerMotion.bounceScale(), centerX: 0 })
        .translate({ y: this.headerMotion.translateY() })
      if (this.history.some((entry: HistoryEntry): boolean => entry.tasks.length > 0)) {
        // 标题行操作与表单按钮共用同一套超薄沉浸材质，不支持材质时回退为普通底色。
        Stack() {
          MaterialTextButton({ title: '清空历史', palette: this.palette, danger: true,
          onTap: () => this.onClear() }).id('clear-history')
        }.width(88).height(44).clip(false)
          .scale({ x: this.headerMotion.bounceScale(), y: this.headerMotion.bounceScale() })
          .translate({ y: this.headerMotion.translateY() })
      }
    }.width('100%').height(56).padding({ left: 16, right: 16 })
  }

  @Builder private taskCard(task: Task, date: string) {
    Row({ space: 10 }) {
      PlanerIcon({ icon: 'check', color: this.palette.success, iconSize: 20 })
      Column({ space: 5 }) {
        Text(task.text).fontSize(15).fontColor(this.palette.text).width('100%')
        if (task.plannedDate) {
          Text('计划 ' + formatFull(task.plannedDate)).fontSize(12).fontColor(this.palette.textSoft).width('100%')
        }
      }.layoutWeight(1)
      Row() {
      IconButton({ icon: 'restore', label: '恢复日程', palette: this.palette,
        onTap: () => this.onRestore(task, date) })
      }.id('history-restore-' + task.id)
      IconButton({ icon: 'trash', label: '永久删除历史日程', palette: this.palette,
        onTap: () => this.onDelete(task, date) })
    }.width('100%').padding({ left: 12, right: 6, top: 12, bottom: 12 })
  }

  @Builder private record(row: ArchiveRow) {
    if (row.task) { this.taskCard(row.task, row.date) }
  }

  @Builder private empty() {
    Column({ space: 12 }) {
      Text('暂无历史日程').fontSize(18).fontWeight(FontWeight.Medium).fontColor(this.palette.text)
      Text('当日已完成的日程在次日自动归档\n未来日程完成后将根据您的选择立即归档或者保留至截止日再归档').fontSize(13)
        .fontColor(this.palette.textSoft).textAlign(TextAlign.Center).lineHeight(22)
    }.width('100%').padding({ left: 16, right: 16 })
  }

  build() {
    HdsNavigation() {
      ArchiveList({ rows: this.rows, palette: this.palette, windowWidth: this.windowWidth, readingPosition: this.readingPosition,
        motion: this.headerMotion, scrollId: 'history-scroll', datePrefix: '',
        record: (row: ArchiveRow) => { this.record(row); }, empty: () => { this.empty(); } })
    }.width('100%').height('100%').backgroundColor(this.palette.bg)
      .mode(NavigationMode.Stack).hideBackButton(true).hideToolBar(true)
      .titleBar({
        // 全屏内容穿过状态栏，固定标题由 HDS 主动避让系统安全区。
        avoidLayoutSafeArea: true,
        // 内容不避让标题，初始间距放在 Scroll 内，滚动时连同安全区一并滑出。
        enableComponentSafeArea: false,
        style: {
          systemMaterialEffect: {
            materialType: hdsMaterial.MaterialType.ADAPTIVE,
            materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE
          },
          // 固定的原生渐变独立于列表的滑动状态，滚动回调仅驱动标题动效。
          scrollEffectOpts: {
            enableScrollEffect: false,
            scrollEffectType: ScrollEffectType.GRADIENT_BLUR
          },
          originalStyle: this.headerStyle()
        },
        content: { title: { mainTitle: '' }, stackBuilder: () => { this.fixedHeader(); } }
      }).withTheme({ enableThemeColorMode: true })
      // 紧凑标题为 56vp，历史内容在安全区下另留 16vp 间距。
      .titleMode(HdsNavigationTitleMode.MINI)
  }
}
