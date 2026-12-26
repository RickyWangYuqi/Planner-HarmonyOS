import { ThemeModePicker } from './ThemeModePicker';
import { curves } from '@kit.ArkUI';
import { termImage } from '../widget/TermImage';
import { WidgetFace } from '../widget/WidgetFace';
import { solarTerm } from '../services/SolarTerm';
import { addDays, formatFull, formatMonthDay, todayKey } from '../model/PlanerEngine';
import { Palette } from '../theme/Theme';
import { Materials } from '../theme/Appearance';
import { cardGradient, cardSecondaryColor } from '../theme/CardAppearance';
import { PlanerIcon } from './PlanerIcon';

// 与桌面共用卡面。所有选项使用相同的只读样例，点击样式应用，尺寸仅控制预览。
@Component
export struct CardStylePicker {
  @Prop selected: string = 'list';
  @Prop transparent: boolean = false;
  @Prop palette: Palette = new Palette();
  @Prop preset: string = 'seasalt';
  @Prop windowWidth: number = 0;
  onSelect: (style: string) => void = () => {};
  onWillFold: () => void = () => {};
  onReveal: (top: number, bottom: number) => void = () => {};
  @Prop transparency: number = 15;
  @State private expanded: string = '';
  @State private previewSize: string = 'medium';
  private date: string = todayKey();

  private cardWidth(size: string): number {
    return size === 'small' ? 158 : 344;
  }

  private cardHeight(size: string): number {
    return size === 'large' ? 344 : 158;
  }

  private toggle(id: string): void {
    const closing = this.expanded === id;
    if (this.expanded !== '') this.onWillFold();
    if (!closing && this.selected !== id) this.onSelect(id);
    this.getUIContext().animateTo({ curve: curves.springMotion(0.42, 0.78) }, () => {
      this.expanded = closing ? '' : id;
    });
  }

  private changeSize(size: string): void {
    if (size === this.previewSize) return;
    // 缩小时保留当前滚动范围，避免页面在动画结束前回弹。
    if (this.previewHeight(size) < this.previewHeight(this.previewSize)) this.onWillFold();
    this.getUIContext().animateTo({ curve: curves.springMotion(0.43, 0.83) }, () => {
      this.previewSize = size;
    });
  }

  private scaleFactor(size: string): number {
    const outer = this.windowWidth >= 600 ? 48 : 32;
    return Math.min(1, Math.max(0.45, ((this.windowWidth || 360) - outer - 24) / this.cardWidth(size)));
  }

  private previewHeight(size: string): number {
    return this.cardHeight(size) * this.scaleFactor(size);
  }

  private pageIndex(size: string): number {
    return size === 'small' ? 0 : (size === 'medium' ? 1 : 2);
  }

  private dark(): boolean {
    return Materials.mode(this.palette) === ThemeColorMode.DARK;
  }

  @Builder
  private example(id: string, size: string, clear: boolean) {
    Stack() {
      if (clear) {
        Image($r('app.media.card_preview_landscape')).width('100%').height('100%').objectFit(ImageFit.Cover)
      }
      WidgetFace({
        preview: true, transparentHost: true, cardTransparent: clear, cardTransparency: this.transparency,
        cardStyle: id, cardSize: size, isDark: this.dark(), themeSystem: false,
        preset: this.preset, dateText: formatFull(this.date), shortDate: formatMonthDay(this.date),
        term: solarTerm(this.date), headline: size === 'small' ? '今天还有 2 项待完成' : '今天还有 3 项待完成',
        summary: size === 'small' ? '还剩 2 项' : '还剩 3 项',
        doneText: size === 'small' ? '1 / 3' : '1 / 4',
        progress: size === 'small' ? 33 : 25, leadIndex: 1,
        otherIndices: size === 'small' ? [0, 2] : [0, 2, 3],
        ids: size === 'small' ? ['1', '2', '3'] : ['1', '2', '3', '4'],
        texts: size === 'small' ? ['晨跑三公里', '整理读书笔记', '取洗好的大衣'] :
          ['晨跑三公里', '整理读书笔记', '取洗好的大衣', '给绿植浇水'],
        marks: size === 'small' ? ['1', '0', '0'] : ['1', '0', '0', '0'],
        delays: ['', '', '', ''], metas: ['已完成', '60%', '', ''],
        futureCount: 2, futureText: '未来 2 项', futureIds: ['5', '6'], futureMarks: ['0', '0'],
        futureTexts: ['预约体检', '准备旅行清单'],
        futureRanges: [formatMonthDay(addDays(this.date, 1)), formatMonthDay(addDays(this.date, 2))],
        cGradientStart: cardGradient(this.palette, this.dark()).start,
        cGradientMiddle: cardGradient(this.palette, this.dark()).middle,
        cGradientEnd: cardGradient(this.palette, this.dark()).end, cPanel: this.palette.panel,
        cText: this.palette.text, cSoft: cardSecondaryColor(this.palette, this.dark()),
        cFaint: this.palette.textFaint, cAccent: this.palette.accent, cBorder: this.palette.border
      })
    }.width(this.cardWidth(size)).height(this.cardHeight(size)).borderRadius(22).clip(true)
      .scale({ x: this.scaleFactor(size), y: this.scaleFactor(size) })
      .hitTestBehavior(HitTestMode.None).accessibilityLevel('no-hide-descendants')
  }

  @Builder
  private styleIcon(id: string) {
    Stack() {
      if (id === 'season') {
        Image(termImage(solarTerm(this.date))).width(28).height(24).objectFit(ImageFit.Contain)
      } else if (id === 'dial') {
        Progress({ value: 65, total: 100, type: ProgressType.Ring })
          .width(24).height(24).color('#FFCE73').backgroundColor('#165E55').style({ strokeWidth: 5 })
      } else {
        Column({ space: 4 }) {
          Row().width(26).height(4).borderRadius(2).backgroundColor('#397DDD')
          Row().width(26).height(4).borderRadius(2).backgroundColor('#397DDD')
          Row().width(19).height(4).borderRadius(2).backgroundColor('#397DDD')
        }
      }
      // 角标叠在图标右下角，不参与标题排版，预览收起后仍保留选中状态。
      Stack() {
        PlanerIcon({ icon: 'check', iconSize: 11.5, color: this.dark() ? this.palette.bg : Color.White })
      }.width(17).height(17).borderRadius(8.5).backgroundColor(this.palette.accentStrong)
        .border({ width: 1.5, color: this.palette.accentSoft })
        .position({ x: 15.5, y: 13.5 })
        .opacity(this.selected === id ? 1 : 0)
        .animation({ duration: this.selected === id ? 180 : 120, curve: Curve.EaseOut })
        .scale({ x: this.selected === id ? 1 : 0.65, y: this.selected === id ? 1 : 0.65 })
        .animation(this.selected === id ? { curve: curves.springMotion(0.3, 0.72) } :
          { duration: 120, curve: Curve.EaseIn })
        .hitTestBehavior(HitTestMode.None)
    }.width(28).height(26).accessibilityLevel('no-hide-descendants')
  }

  @Builder
  private sizePage(id: string, size: string) {
    Stack() {
      this.example(id, size, false)
      Stack() {
        this.example(id, size, true)
      }.opacity(this.transparent ? 1 : 0).animation({ duration: 300, curve: Curve.EaseInOut })
    }.width('100%').height(this.previewHeight(size))
      .translate({ x: ((this.pageIndex(size) - this.pageIndex(this.previewSize)) * 100).toString() + '%' })
      .opacity(this.previewSize === size ? 1 : 0)
  }

  @Builder
  private preview(id: string) {
    Column({ space: 8 }) {
      ThemeModePicker({
        selectedMode: this.previewSize, palette: this.palette, idPrefix: 'card-preview-',
        sizePicker: true, reflectionStyle: id,
        reflectionKey: this.palette.bg + '-' + this.transparent.toString() + '-' + this.transparency.toString(),
        modes: ['small', 'medium', 'large'], labels: ['2×2', '2×4', '4×4'],
        onSelect: (size: string) => this.changeSize(size)
      })
      // 每个尺寸保持自身布局，仅移动卡面。弹簧高度从滑块下方向下展开。
      Stack({ alignContent: Alignment.Top }) {
        this.sizePage(id, 'small')
        this.sizePage(id, 'medium')
        this.sizePage(id, 'large')
      }.id('lens-preview-' + id).width('100%').height(this.previewHeight(this.previewSize)).clip(true)
        .enabled(false).hitTestBehavior(HitTestMode.None).accessibilityLevel('no-hide-descendants')
    }.width('100%').padding({ left: 12, right: 12, bottom: 12 })
      .onAreaChange((before: Area, area: Area) => {
        if (this.expanded === id && Number(before.height) <= 0 && Number(area.height) > 0) {
          const top = Number(area.globalPosition.y);
          this.onReveal(top, top + Number(area.height));
        }
      })
      .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: -10 })))
  }

  @Builder
  private option(id: string, title: string, detail: string) {
    Column() {
      Button({ type: ButtonType.Normal }) {
        Row({ space: 12 }) {
          this.styleIcon(id)
          Column({ space: 3 }) {
            Text(title).fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette.text)
            Text(detail).fontSize(12).fontColor(this.palette.textSoft).maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          PlanerIcon({ icon: 'down', iconSize: 14, color: this.palette.textSoft })
            .rotate({ angle: this.expanded === id ? 180 : 0 })
        }.width('100%').id('lens-title-' + id)
      }.width('100%').padding(16).backgroundColor(Color.Transparent)
        .accessibilityText(title + '，' + detail + (this.selected === id ? '，已使用' : '') +
          (this.expanded === id ? '，收起预览' : '，展开预览'))
        .id('card-style-' + id).onClick(() => this.toggle(id))
      if (this.expanded === id) {
        this.preview(id)
      }
    }.width('100%').borderRadius(18).clip(true)
      .backgroundColor(this.selected === id ? this.palette.accentSoft : Materials.fallback(this.palette))
  }

  build() {
    Column({ space: 10 }) {
      this.option('list', '一页清单', '按顺序查看日程和进度')
      this.option('dial', '双页进度', '进度环与清单分区显示')
      this.option('season', '节气', '随四季换色，突出下一件事')
    }.width('100%')
  }
}
