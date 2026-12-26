import { ScrollHeaderMotion } from '../theme/ScrollHeaderMotion';
import { ArchiveList, ArchivePosition, ArchiveRow } from './ArchiveList';
import { HdsNavigation, HdsNavigationTitleMode, HdsNavigationTitleBarStyle, ScrollEffectType, hdsMaterial } from '@kit.UIDesignKit';
import { AppData } from '../model/PlanerModel';
import { CheckInItem, CheckInStats } from '../model/CheckInModel';
import { checkInStats } from '../model/CheckInEngine';
import { formatFull } from '../model/PlanerEngine';
import { Palette } from '../theme/Theme';
import { IconButton } from './IconButton';
import { PlanerIcon } from './PlanerIcon';
import { HistoryBackButton } from './HistoryBackButton';
import { MaterialTextButton } from './MaterialTextButton';

// 历史打卡：只展示已结束的计划，可恢复或永久删除；结构与历史日程页保持一致。
@Component
export struct CheckInHistoryView {
  @State private headerMotion: ScrollHeaderMotion = new ScrollHeaderMotion();
  @Prop windowWidth: number = 0;
  @Prop @Watch('rebuild') data: AppData = new AppData();
  @Prop palette: Palette = new Palette();
  @State private rows: ArchiveRow[] = [];
  readingPosition: ArchivePosition = new ArchivePosition();
  onBack: () => void = () => {};
  onRestore: (item: CheckInItem) => void = () => {};
  onDelete: (item: CheckInItem) => void = () => {};
  onClear: () => void = () => {};

  private endedItems(): CheckInItem[] {
    return this.data.checkIns.filter((item: CheckInItem): boolean => !!item.endedDate)
      .sort((a: CheckInItem, b: CheckInItem): number => {
        if (a.endedDate !== b.endedDate) return a.endedDate < b.endedDate ? 1 : -1;
        return a.createdAt < b.createdAt ? 1 : -1;
      });
  }

  aboutToAppear(): void { this.rebuild(); }

  private rebuild(): void {
    const items = this.endedItems();
    const counts = new Map<string, number>();
    items.forEach((item: CheckInItem) => counts.set(item.endedDate, (counts.get(item.endedDate) ?? 0) + 1));
    this.rows = items.map((item: CheckInItem, index: number): ArchiveRow => {
      return { key: item.id, date: item.endedDate, count: counts.get(item.endedDate) ?? 0,
        first: index === 0 || items[index - 1].endedDate !== item.endedDate,
        last: index === items.length - 1 || items[index + 1].endedDate !== item.endedDate, plan: item };
    });
  }

  private frequencyLabel(item: CheckInItem): string {
    if (item.quota > 0) return (item.frequency === 'weekly' ? '每周 ' : '每月 ') + item.quota + ' 次';
    if (item.frequency === 'daily') return '每天';
    if (item.frequency === 'weekly') return '每周' + item.weekdays.slice().sort((a: number, b: number): number => (a || 7) - (b || 7))
      .map((day: number): string => ['日', '一', '二', '三', '四', '五', '六'][day]).join('、');
    return '每月 ' + item.monthDays.slice().sort((a: number, b: number): number => a - b).join('、') + ' 日';
  }

  private statsOf(item: CheckInItem): CheckInStats {
    return checkInStats(this.data, item.id);
  }

  private summary(item: CheckInItem): string {
    const stats = this.statsOf(item);
    if (stats.total <= 0) return '尚无打卡周期 · ' + this.frequencyLabel(item);
    return '累计 ' + stats.total.toString() + ' 期 · 完成 ' + stats.completed.toString() +
      ' 次 · 完成率 ' + Math.round(stats.rate).toString() + '%';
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
      Text('历史打卡').fontSize(22).fontWeight(FontWeight.Bold).fontColor(this.palette.text).layoutWeight(1)
        .id('checkin-history-title')
        .scale({ x: this.headerMotion.bounceScale(), y: this.headerMotion.bounceScale(), centerX: 0 })
        .translate({ y: this.headerMotion.translateY() })
      if (this.data.checkIns.some((item: CheckInItem): boolean => !!item.endedDate)) {
        Stack() {
          MaterialTextButton({ title: '清空历史', palette: this.palette, danger: true,
          onTap: () => this.onClear() }).id('clear-checkin-history')
        }.width(88).height(44).clip(false)
          .scale({ x: this.headerMotion.bounceScale(), y: this.headerMotion.bounceScale() })
          .translate({ y: this.headerMotion.translateY() })
      }
    }.width('100%').height(56).padding({ left: 16, right: 16 })
  }

  @Builder
  private planCard(item: CheckInItem) {
    Row({ space: 10 }) {
      PlanerIcon({ icon: 'archive', color: this.palette.textSoft, iconSize: 20 })
      Column({ space: 5 }) {
        // 名称和元信息允许换行，先把开始日期放在最前，窄屏也不会只显示“开始于”而丢掉日期。
        Text(item.name).fontSize(15).fontColor(this.palette.text).width('100%')
          .maxLines(3).textOverflow({ overflow: TextOverflow.Ellipsis })
        Text('开始于 ' + item.startDate + ' · ' + this.frequencyLabel(item) + (item.autoIncrement ? ' · 自动递增' : ''))
          .fontSize(12).fontColor(this.palette.textSoft).width('100%')
        Text(this.summary(item)).fontSize(12).fontColor(this.palette.textSoft).width('100%')
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Row() {
        IconButton({ icon: 'restore', label: '恢复打卡', palette: this.palette,
          onTap: () => this.onRestore(item) }).id('checkin-history-restore-' + item.id)
      }
      IconButton({ icon: 'trash', label: '永久删除历史打卡', palette: this.palette,
        onTap: () => this.onDelete(item) }).id('checkin-history-delete-' + item.id)
    }.width('100%').padding({ left: 12, right: 6, top: 12, bottom: 12 })
  }

  @Builder private record(row: ArchiveRow) {
    if (row.plan) { this.planCard(row.plan) }
  }

  @Builder private empty() {
    Column({ space: 12 }) {
      Text('暂无历史打卡').fontSize(18).fontWeight(FontWeight.Medium).fontColor(this.palette.text)
      Text('在打卡详情中结束的计划会收入这里\n可随时恢复，恢复后从当天继续').fontSize(13)
        .fontColor(this.palette.textSoft).textAlign(TextAlign.Center).lineHeight(22)
    }.width('100%').padding({ left: 16, right: 16 })
  }

  build() {
    HdsNavigation() {
      ArchiveList({ rows: $rows, palette: this.palette, windowWidth: this.windowWidth, readingPosition: this.readingPosition,
        motion: this.headerMotion, scrollId: 'checkin-history-scroll', datePrefix: '结束于 ',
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
      .titleMode(HdsNavigationTitleMode.MINI)
  }
}
