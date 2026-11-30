import { LengthMetrics } from '@kit.ArkUI';
import { Task } from '../model/PlanerModel';
import { CheckInItem } from '../model/CheckInModel';
import { formatFull } from '../model/PlanerEngine';
import { Materials } from '../theme/Appearance';
import { ScrollHeaderMotion } from '../theme/ScrollHeaderMotion';
import { ResponsiveLayout } from '../theme/ResponsiveLayout';
import { Palette } from '../theme/Theme';

export interface ArchiveRow {
  key: string;
  date: string;
  count: number;
  first: boolean;
  last: boolean;
  task?: Task;
  plan?: CheckInItem;
}

// 只将首个可见条目和行内偏移交给宿主，离场后即可释放其余数据与节点。
export class ArchivePosition {
  key: string = '';
  inset: number = 0;
}

@Component
export struct ArchiveList {
  @Prop rows: ArchiveRow[] = [];
  @Prop palette: Palette = new Palette();
  @Prop windowWidth: number = 0;
  @StorageProp('planerSafeTop') safeTop: number = 0;
  @State private viewport: number = 500;
  motion: ScrollHeaderMotion = new ScrollHeaderMotion();
  readingPosition: ArchivePosition = new ArchivePosition();
  private scroller: Scroller = new Scroller();
  private firstVisible: number = 0;
  private restored: boolean = false;
  @BuilderParam record: (row: ArchiveRow) => void;
  @BuilderParam empty: () => void;
  datePrefix: string = '';
  scrollId: string = '';

  private startIndex(): number {
    return this.rows.findIndex((row: ArchiveRow) => row.key === this.readingPosition.key) + 1;
  }

  private restoreReadingPosition(): void {
    if (!this.restored) {
      this.restored = true;
      const index = this.startIndex();
      if (this.readingPosition.inset > 0 && (index > 0 || !this.readingPosition.key)) {
        this.scroller.scrollToIndex(index, false, ScrollAlign.START, { extraOffset: LengthMetrics.vp(this.readingPosition.inset) });
      }
    }
    this.readPosition();
  }

  private itemRect(index: number): RectResult | undefined {
    try { return this.scroller.getItemRect(index); } catch (_) { return undefined; }
  }

  private readPosition(): void {
    if (!this.restored) return;
    const offset = this.scroller.currentOffset()?.yOffset ?? 0;
    const end = this.itemRect(this.rows.length ? this.rows.length + 1 : 0);
    // 末行进入测量范围后使用实际底边，以支持变高行和短列表的原生回弹。
    this.motion.setContent(end && end.height > 0 ? offset + end.y + end.height : Math.max(0, offset) + this.viewport + 1);
    this.motion.read(this.scroller);
  }

  private remember(): void {
    if (!this.rows.length) return;
    const row = this.rows[this.firstVisible - 1];
    const rect = this.itemRect(this.firstVisible);
    if ((row || this.firstVisible === 0) && rect && rect.height > 0) {
      this.readingPosition.key = row ? row.key : '';
      this.readingPosition.inset = Math.max(0, -rect.y);
    }
  }

  @Builder private line(entry: RepeatItem<ArchiveRow>) {
    Column({ space: 8 }) {
      if (entry.item.first) {
        Row({ space: 8 }) {
          Text(this.datePrefix + formatFull(entry.item.date)).fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.palette.textSoft)
          Text(entry.item.count.toString()).fontSize(12).fontColor(this.palette.accent)
            .padding({ left: 8, right: 8, top: 3, bottom: 3 }).backgroundColor(this.palette.accentSoft).borderRadius(8)
        }.width('100%')
      }
      Column() { this.record(entry.item) }.width('100%')
        .borderRadius({ topLeft: entry.item.first ? 16 : 0, topRight: entry.item.first ? 16 : 0,
          bottomLeft: entry.item.last ? 16 : 0, bottomRight: entry.item.last ? 16 : 0 })
        .backgroundColor(Materials.fallback(this.palette))
        .backgroundBlurStyle(BlurStyle.COMPONENT_THIN, { colorMode: Materials.mode(this.palette) })
    }.width('100%').constraintSize({ maxWidth: 960 })
      .padding({ left: ResponsiveLayout.gutter(this.windowWidth), right: ResponsiveLayout.gutter(this.windowWidth),
        top: entry.item.first ? 20 : 0 })
  }

  @Builder private archiveItem(entry: RepeatItem<ArchiveRow>) {
    ListItem() { this.line(entry) }.width('100%')
  }

  build() {
    List({ scroller: this.scroller, initialIndex: this.startIndex() }) {
      if (this.rows.length === 0) {
        ListItem() {
          Column() { this.empty() }.width('100%').constraintSize({ minHeight: Math.max(260, this.viewport - this.safeTop - 112) })
            .justifyContent(FlexAlign.Center).margin({ top: this.safeTop + 72, bottom: 40 })
        }
      } else {
        // 首尾留白属于列表，不能让被复用的记录行决定滚动边界。首个日期组自身另有 20vp 间距。
        ListItem() { Row().width('100%').height(this.safeTop + 52) }.accessibilityLevel('no')
        Repeat<ArchiveRow>(this.rows)
          // 按分组位置分开复用池，防止滚动时上一个分组的材质圆角留在中间行。
          .each((entry: RepeatItem<ArchiveRow>) => { this.archiveItem(entry); })
          .template('first', (entry: RepeatItem<ArchiveRow>) => { this.archiveItem(entry); })
          .template('last', (entry: RepeatItem<ArchiveRow>) => { this.archiveItem(entry); })
          .template('single', (entry: RepeatItem<ArchiveRow>) => { this.archiveItem(entry); })
          .templateId((row: ArchiveRow) => row.first ? (row.last ? 'single' : 'first') : (row.last ? 'last' : ''))
          .key((row: ArchiveRow) => row.key)
          .virtualScroll()
        ListItem() { Row().width('100%').height(40) }.accessibilityLevel('no')
      }
    }.id(this.scrollId).width('100%').height('100%').alignListItem(ListItemAlign.Center)
      .scrollBar(BarState.Auto).clip(false).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      .onAreaChange((_old: Area, area: Area) => {
        this.viewport = Number(area.height); this.motion.setViewport(this.viewport); this.restoreReadingPosition();
      })
      .onScrollIndex((first: number) => { this.firstVisible = first; if (this.restored) this.remember(); })
      .onTouch((event: TouchEvent) => this.motion.touch(event.type))
      .onWillScroll((_offset: number, _state: ScrollState, source: ScrollSource) => { this.motion.source(source); })
      .onDidScroll(() => { this.readPosition(); this.remember(); })
      .onScrollStop(() => { this.motion.stop(); this.remember(); })
      .onDisAppear(() => this.motion.disappear())
  }
}
