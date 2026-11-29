import { blendColor } from '../theme/CardAppearance';
import { AnimatorResult } from '@kit.ArkUI';
import { accessibility } from '@kit.AccessibilityKit';
import { AppData, Task } from '../model/PlanerModel';
import { addDays, fromKey, realDateOf } from '../model/PlanerEngine';
import { Palette } from '../theme/Theme';
import { Materials, Motion } from '../theme/Appearance';

@Component
export struct WeeklyOverview {
  @Prop @Watch('refresh') data: AppData = new AppData();
  @Prop @Watch('activeChanged') active: boolean = false;
  @Prop palette: Palette = new Palette();
  @State private total: number = 0;
  @State private done: number = 0;
  @State private level: number = 0;
  @State private entered: boolean = false;
  @State private mode: number = 0;
  @State private phase: number = 0;
  private orbit?: AnimatorResult;
  @State private overdue: number = 0;
  @State private upcoming: number = 0;
  @State private oldest: string = '';
  @State private nearest: string = '';
  private visible: boolean = false;
  private activeChanged(): void {
    this.refresh();
    if (!this.active) {
      this.stopOrbit();
      this.getUIContext().animateTo({ duration: 0 }, () => { this.entered = false; });
    } else { this.playEntrance(); }
  }

  private playEntrance(): void {
    if (!this.active || !this.visible || this.entered) return;
    if (this.reduceMotion()) { this.entered = true; return; }
    this.getUIContext().animateTo({ duration: 860, curve: Curve.EaseOut }, () => { this.entered = true; });
  }
  private initialized: boolean = false;

  aboutToAppear(): void { this.refresh(); }

  private reduceMotion(): boolean {
    try { return accessibility.isAnimationReduceEnabledSync(); } catch (_) { return false; }
  }

  private refresh(): void {
    if (!this.active) return;
    const today = realDateOf(this.data);
    if (!today) return;
    const start = addDays(today, -((fromKey(today).getDay() + 6) % 7));
    const end = addDays(start, 6);
    const ids = new Set<string>();
    let done = 0;
    const count = (task: Task, fallback: string): void => {
      const key = task.checkInKey || task.plannedDate || task.scheduledDate || task.dueDate || fallback;
      if (key < start || key > end || ids.has(task.id)) return;
      ids.add(task.id);
      if (task.completed) done++;
    };
    this.data.todayTasks.forEach((t: Task) => count(t, today));
    this.data.futureTasks.forEach((t: Task) => count(t, ''));
    this.data.history.forEach(entry => entry.tasks.forEach((t: Task) => count(t, entry.date)));
    let overdue = 0;
    let upcoming = 0;
    let oldest = '';
    let nearest = '';
    let oldestName = '';
    let nearestName = '';
    const horizon = addDays(today, 7);
    this.data.todayTasks.concat(this.data.futureTasks).forEach((task: Task) => {
      if (task.completed) return;
      const key = task.checkInKey || task.scheduledDate || task.dueDate;
      if (!key) return;
      if (key < today) {
        overdue++;
        if (!oldest || key < oldest) { oldest = key; oldestName = task.text; }
      } else if (key > today && key <= horizon) {
        upcoming++;
        if (!nearest || key < nearest) { nearest = key; nearestName = task.text; }
      }
    });
    this.overdue = overdue;
    this.upcoming = upcoming;
    this.oldest = oldestName;
    this.nearest = nearestName;
    this.done = done;
    this.total = ids.size;
    const next = ids.size ? done / ids.size : 0;
    if (this.initialized && next !== this.level && !this.reduceMotion()) {
      this.getUIContext().animateTo(Motion.spring(), () => { this.level = next; });
    } else { this.level = next; }
    this.initialized = true;
  }

  private tint(alpha: string): string { return '#' + alpha + this.palette.accent.slice(1); }

  private dark(): boolean { return Materials.mode(this.palette) === ThemeColorMode.DARK; }

  // 近侧投影略大，同时放大轨道投影，前后两段不再像同一平面上的匀速位移。
  private perspective(): number { return 1 / (1 - 0.25 * Math.sin(this.phase)); }

  private stopOrbit(): void {
    this.orbit?.cancel();
    this.orbit = undefined;
    this.phase = 0;
  }

  aboutToDisappear(): void { this.stopOrbit(); }

  private nextMode(): void {
    if (this.orbit || !this.active) return;
    const next = (this.mode + 1) % 3;
    if (this.reduceMotion()) { this.mode = next; return; }
    this.getUIContext().animateTo({ duration: 280, curve: Curve.EaseInOut }, () => { this.mode = next; });
    const orbit = this.getUIContext().createAnimator({ duration: 1720, easing: 'ease-in-out',
      delay: 0, fill: 'none', direction: 'normal', iterations: 1, begin: 0, end: 2 * Math.PI });
    this.orbit = orbit;
    orbit.onFrame = (phase: number) => { this.phase = phase - 0.18 * (1 - Math.cos(phase)); };
    orbit.onFinish = () => { this.phase = 0; this.orbit = undefined; };
    orbit.play();
  }

  @Builder
  private summary(index: number) {
      Column({ space: 8 }) {
        Text(index === 0 ? '本周日程' : (index === 1 ? '延期日程' : '未来七天')).fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette.textSoft)
        Row({ space: 6 }) {
          Text((index === 0 ? this.done : (index === 1 ? this.overdue : this.upcoming)).toString()).fontSize(46).fontWeight(FontWeight.Bold).fontColor(this.palette.text)
          Text(index === 0 ? '项已完成' : (index === 1 ? '项待处理' : '项已安排')).fontSize(14).fontColor(this.palette.textSoft)
        }
        Text(index === 1 ? (this.oldest || '没有延期日程') : index === 2 ? (this.nearest || '暂无待办安排') : this.total ? '共 ' + this.total + ' 项 · 待完成 ' + (this.total - this.done) + ' 项' : '本周暂无日程')
          .fontSize(13).fontColor(this.palette.textSoft).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      }.width('100%').padding({ left: 20, right: 116 }).alignItems(HorizontalAlign.Start)
  }

  build() {
    Stack({ alignContent: Alignment.End }) {
      Stack({ alignContent: Alignment.Center }) {
        Column() {}.width(62).height(62).borderRadius(31).clip(true)
          .radialGradient({ center: ['32%', '28%'], radius: 61, colors: this.dark() ? [[this.palette.text, 0], [this.palette.accentStrong, 0.22], [this.palette.accentSoft, 0.73], [this.palette.bg, 1]] : [[this.palette.panel, 0], [this.palette.accentSoft, 0.55], [this.tint('58'), 1]] })
          // 同一轨道相位驱动投影、远近大小和遮挡，在轨道两端切换前后层。
          .scale({ x: this.perspective(), y: this.perspective() })
          .opacity(0.88 + 0.12 * Math.sin(this.phase))
          .translate({ x: (this.entered ? 22 : 52) - 123 * Math.cos(this.phase) * this.perspective(),
            y: (this.entered ? 31 : 42) + (-38 * Math.cos(this.phase) + 32 * Math.sin(this.phase)) * this.perspective() })
          .zIndex(Math.sin(this.phase) > 0 ? 2 : 0)
        // 在同一球面上移动光心，避免额外几何面的上沿投出一条暗弧。
        Column() {}.width(186).height(186).borderRadius(93).clip(true)
          .radialGradient({ center: [this.dark() ? '31%' : '28%', (this.dark() ? 32 - this.level * 9 : 72 - this.level * 48) + '%'], radius: 172,
            // 光心混入带主题色的亮光，随后逐级过渡到球体本色和暗面。
            colors: this.dark() ? [[blendColor(this.palette.accentStrong, this.palette.text, 0.52), 0],
              [blendColor(this.palette.accentStrong, this.palette.text, 0.36), 0.10],
              [this.palette.accentStrong, 0.24], [blendColor(this.palette.accent, this.palette.panel, 0.19), 0.42],
              [this.palette.accentSoft, 0.78], [this.palette.panel, 1]] :
              [[this.palette.panel, 0], [this.palette.accentSoft, 0.32], [this.tint('AA'), 0.76], [this.palette.accentSoft, 1]] })
          .backgroundColor(this.palette.panel).zIndex(1)
          .scale({ x: this.entered ? 1 : 0.74, y: this.entered ? 1 : 0.74 })
          .translate({ x: (this.entered ? 22 : 108) - 5 * (1 - Math.cos(this.phase)), y: (this.entered ? 31 : 63) - 5 * Math.sin(this.phase) })
      }.width(180).height(168).translate({ y: -15 })
      ForEach([this.mode], (index: number) => {
        Column() { this.summary(index) }.width('100%')
          .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: 6 })))
      }, (index: number) => index.toString())
    }.width('100%').height(168).borderRadius(22).clip(true).id('weekly-overview')
      .onClick(() => this.nextMode()).accessibilityDescription('点击切换本周日程、延期日程和未来七天')
      .linearGradient({ angle: 105, colors: [[this.palette.panel, 0], [this.palette.panel2, 0.48], [this.palette.accentSoft, 1]] })
      .onVisibleAreaChange([0, 0.5], (visible: boolean, ratio: number) => {
        this.visible = visible && ratio >= 0.5;
        this.playEntrance();
      })
  }
}
