import { LensMotion } from './LensMotion';
import { LensProfile } from './LensProfile';
import { LensRim } from './LensRim';
import { LensReflection } from './LensReflection';
import { SizeLens } from './SizeLens';
import { blendColor } from '../theme/CardAppearance';
import { deviceInfo } from '@kit.BasicServicesKit';
import { AnimatorResult, curves, FrameCallback, PathShape } from '@kit.ArkUI';
import { Palette } from '../theme/Theme';
import { Materials } from '../theme/Appearance';

class LensFrame extends FrameCallback {
  private run: () => void;
  constructor(run: () => void) { super(); this.run = run; }
  onFrame(): void { this.run(); }
}

// 只维护滑块几何与手势草稿；选择结果和持久化由页面回调负责。
@Component
export struct ThemeModePicker {
  @Prop @Watch('selectionChanged') selectedMode: string = 'system';
  @Prop @Watch('paletteChanged') palette: Palette = new Palette();
  onSelect: (mode: string) => void = (_mode: string): void => {};
  @State private trackWidth: number = 1;
  @State private sliderX: number = 0;
  @State private dragging: boolean = false;
  @State private stretch: number = 0;
  private lifted: boolean = false;
  @State private elevation: number = 0;
  @State private carryStretch: number = 0;
  @State private clarity: number = 0;
  @State private compression: number = 0;
  @State private reflectionLight: number = 0;
  @State private reflectionTravel: number = 1;
  private reflectionStart: number = 0.5;
  private opticalMotion?: AnimatorResult;
  private pendingTheme: string = '';
  private darkSurface: boolean = false;
  private inkTimer: number = -1;
  @State private maskingInk: boolean = false;
  @State private transitionInk: string = '';
  // 仅尺寸选择器直接铺在卡面预览背景上，其余保留原有的中性轨道。
  sizePicker: boolean = false;
  private lens?: SizeLens;
  reflectionStyle: string = 'theme';
  @Prop @Watch('refreshReflection') reflectionKey: string = '';
  private reflection?: LensReflection;
  private rim: LensRim = new LensRim();
  idPrefix: string = 'theme-';
  indicatorId: string = '';
  notifyReselect: boolean = false;
  defaultIndex: number = 2;
  modes: string[] = ['light', 'dark', 'system'];
  labels: string[] = ['浅色', '深色', '跟随系统'];
  private dragOriginX: number = 0;
  private lastOffset: number = 0;
  private fluid: LensMotion = new LensMotion();
  private fluidFrame?: LensFrame;
  @State private lean: number = 0;
  @State private lag: number = 0;
  @State private momentum: number = 0;
  @State private carryLean: number = 0;
  private density: number = 1;
  private disposed: boolean = true;

  aboutToAppear(): void {
    this.disposed = false;
    this.darkSurface = Materials.mode(this.palette) === ThemeColorMode.DARK;
    const ui = this.getUIContext();
    this.density = ui.vp2px(1);
    this.reflection = new LensReflection(this.density);
    this.lens = new SizeLens(this.labels, ui.vp2px(1), ui.px2vp(ui.fp2px(13)));
    this.sliderX = this.selectedIndex() * this.segmentWidth();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.stopOptics();
    this.finishTheme();
    this.stopInk();
    this.elevation = 0;
    this.carryStretch = 0;
    this.dragging = false;
    this.stretch = 0;
    this.clarity = 0;
    this.compression = 0;
    this.reflectionLight = 0;
    this.reflectionTravel = 1;
    this.lens = undefined;
    this.reflection?.clear();
    this.reflection = undefined;
    this.lifted = false;
    this.fluidFrame = undefined;
    this.lean = 0;
    this.lag = 0;
    this.momentum = 0;
    this.carryLean = 0;
  }

  private stopOptics(): void {
    const motion = this.opticalMotion;
    this.opticalMotion = undefined;
    motion?.cancel();
  }

  // sliderX 是吸附目标，外框、遮罩、字形和倒影都取当前帧的镜心。
  private reflectionPosition(): number {
    const x = this.freePosition() * this.trackWidth;
    const half = this.segmentWidth() / 2;
    const stop = Math.max(half, Math.min(this.trackWidth - half, x));
    // 在两端给镜心留出少量滑行空间。只对显示位置施加阻力，手势选择仍按原来的分档。
    const over = x - stop;
    return (stop + over / Math.sqrt(1 + over * over / 100)) / this.trackWidth;
  }

  private freePosition(): number {
    const lag = this.dragging ? this.lag : 0;
    const x = Math.max(0, Math.min(this.trackWidth - this.segmentWidth(), this.sliderX - lag));
    const center = (x + this.segmentWidth() / 2) / this.trackWidth;
    return this.reflectionStart + (center - this.reflectionStart) * this.reflectionTravel + this.momentum / this.trackWidth;
  }

  private smooth(value: number): number {
    const t = Math.max(0, Math.min(1, value));
    return t * t * (3 - 2 * t);
  }

  // 欠阻尼阶跃响应。末段平滑收敛，不让最后一帧留下残余位移。
  private envelope(t: number, decay: number): number {
    return Math.exp(-decay * t) * (1 - this.smooth((t - 0.72) / 0.28));
  }

  private spring(phase: number, decay: number = 6.5): number {
    const t = Math.max(0, Math.min(1, phase));
    return 1 - this.envelope(t, decay) * (Math.cos(7 * t) + decay / 7 * Math.sin(7 * t));
  }

  // 三个状态共用同一片玻璃。重新按下或中途转为拖动时从当前帧接续。
  private transitionGlass(target: number, delay: number, speed: number): void {
    this.stopOptics();
    const from = this.clarity;
    const dip = this.compression;
    const light = this.reflectionLight;
    const returning = target === 0;
    const height = this.elevation;
    const endHeight = returning ? 0 : 1;
    const resume = this.reflectionTravel !== 1;
    const stretch = returning ? this.visibleStretch() : this.carryStretch;
    const lean = returning ? this.visibleLean() : this.carryLean;
    const strainRate = returning && this.dragging ? this.fluid.strainRate : 0;
    const leanRate = returning && this.dragging ? this.fluid.leanRate : 0;
    if (target === from && dip === 0 && light === target && height === endHeight && !resume && !stretch && !lean &&
      !(returning && this.dragging)) return;
    // 快甩时减小阻尼，镜心继续前行再回摆。重新抓取时从限幅前的位置接续，避免重复压缩。
    const glide = this.smooth(Math.abs(speed) / 540);
    const travelMs = returning ? 275 + 100 * glide : 110;
    const decay = 6.5 - 1.95 * glide;
    this.reflectionStart = this.freePosition();
    this.momentum = 0;
    this.reflectionTravel = returning || resume ? 0 : 1;
    if (returning) {
      this.fluidFrame = undefined;
      this.carryStretch = stretch;
      this.stretch = 0;
      this.carryLean = lean;
      this.lean = 0;
      this.lag = 0;
    }
    const pressing = target > 0 && from === 0 && dip === 0 && !resume;
    const duration = returning ? 285 : (pressing ? 275 : 155);
    const motion = this.getUIContext().createAnimator({
      duration: duration + delay, easing: 'linear',
      delay: 0, fill: 'forwards', direction: 'normal', iterations: 1, begin: 0, end: 1
    });
    this.opticalMotion = motion;
    motion.onFrame = (phase: number) => {
      if (this.opticalMotion !== motion) return;
      const elapsed = phase * (duration + delay);
      const t = this.smooth((elapsed - delay) / duration);
      // 先压扁，再向上弹起。松手时几何可以过冲，清晰度和倒影仍然单调收敛。
      const start = pressing && !this.dragging ? 36 : 0;
      const phaseHeight = this.smooth((elapsed - start) / (duration + delay - start));
      const rise = returning ? phaseHeight : this.spring(phaseHeight * 0.82 + phase * 0.18);
      this.elevation = height + (endHeight - height) * rise;
      this.reflectionLight = returning ? light * (1 - this.smooth(elapsed / (duration * 0.79 + delay * 0.55))) :
        light + (target - light) * t;
      if (returning || resume) {
        const travel = Math.min(1, elapsed / travelMs);
        this.reflectionTravel = this.spring(travel, decay);
        // 同一弹簧的初位移项和初速度项分别计算，镜心速度不依赖形变或跟手滞后量。
        this.momentum = speed * travelMs / 7000 * this.envelope(travel, decay) * Math.sin(7 * travel);
      }
      const blend = 1 - this.smooth(elapsed / 115);
      this.carryStretch = returning ? this.rebound(phase, stretch, height, strainRate) : stretch * blend;
      this.carryLean = returning ? this.rebound(phase, lean, 0, leanRate) : lean * blend;
      this.clarity = from + (target - from) * (returning ? this.smooth(phase) : t);
      this.compression = pressing ? Math.sin(Math.PI * Math.min(1, phase * 3.2)) :
        dip * Math.max(0, 1 - phase * 3);
    };
    motion.onFinish = () => {
      if (this.opticalMotion !== motion) return;
      this.reflectionTravel = 1;
      this.momentum = 0;
      this.elevation = endHeight;
      this.carryStretch = 0;
      this.carryLean = 0;
      this.reflectionLight = target;
      this.clarity = target;
      this.compression = 0;
      this.opticalMotion = undefined;
      if (returning) this.finishTheme();
    };
    motion.play();
  }

  // 保持静止时的雾面，浮起后只留少量底色，拖动时镜心近乎全透。
  private frostOpacity(): number {
    const remaining = 1 - this.clarity;
    return 0.015 + 0.365 * remaining * remaining;
  }

  private selectedIndex(): number {
    const index = this.modes.indexOf(this.pendingTheme || this.selectedMode);
    return index < 0 ? this.clampIndex(this.defaultIndex) : index;
  }

  private segmentWidth(): number { return this.trackWidth / this.modes.length; }
  private clampIndex(index: number): number { return Math.max(0, Math.min(this.modes.length - 1, Math.round(index))); }
  private readonly liftExtra: number = 14;
  private readonly rise: number = 16;
  private readonly restHeight: number = 34;
  private reflectionWidth(): number { return this.segmentWidth() + this.liftExtra; }
  private reflectionHeight(): number { return this.restHeight + this.rise; }
  // 落位时横向先收短、纵向回鼓，再小幅展宽。按释放时的拉伸量和浮起高度控制振幅。
  private rebound(phase: number, stretch: number, height: number, speed: number): number {
    const t = phase * Math.PI * 4;
    const amplitude = 0.034 * height + 0.2 * stretch + Math.max(-1.4, Math.min(1.4, speed)) * 0.024;
    const envelope = Math.exp(-1.85 * phase) * (1 - this.smooth((phase - 0.65) / 0.35));
    return (stretch * Math.cos(t) + amplitude * Math.sin(t)) * envelope;
  }

  private visibleStretch(): number {
    return Math.max(-0.095, Math.min(0.14, this.stretch + this.carryStretch));
  }

  private pillWidth(): number {
    // 宽轨道按实际距离限制两端外扩，避免打卡双档滑块超出面板。
    const extra = Math.min(this.segmentWidth(), 130) *
      (this.visibleStretch() + 0.036 * this.compression) + this.elevation * this.liftExtra;
    const center = this.reflectionPosition() * this.trackWidth;
    // 进入末档前逐渐收窄，给前缘留出与镜心一起滑行的距离，避免前端突然钉在轨道边界。
    const remaining = Math.min(center, this.trackWidth - center) - this.segmentWidth() / 2;
    const limit = 12 + remaining;
    const blend = Math.max(0, 1 - Math.abs(extra - limit) / 6);
    return this.segmentWidth() + Math.min(extra, limit) - 1.5 * blend * blend;
  }
  private pillHeight(): number {
    const strain = this.visibleStretch();
    // 拉长时同步变薄，尾端收窄的体积补到前端。
    return (this.restHeight + this.elevation * this.rise) * (1 + 0.065 * Math.abs(this.visibleLean())) *
      (1 - this.compression * 0.10) / (1 + 0.92 * strain);
  }

  private visibleLean(): number { return Math.max(-1, Math.min(1, this.lean + this.carryLean)); }

  private contour(): PathShape {
    const shape = new LensProfile(this.pillWidth() * this.density, this.pillHeight() * this.density, this.visibleLean(), this.clarity);
    return new PathShape({ commands: shape.commands() });
  }
  private pillX(): number { return this.reflectionPosition() * this.trackWidth - this.pillWidth() / 2; }
  private pillY(): number { return (44 - this.pillHeight()) / 2; }

  // 按下不提交选择，放手与手势取消都回到原来的悬浮高度。
  private lift(active: boolean, speed: number = 0): void {
    const settling = !active && this.dragging;
    if (this.lifted === active && !(active && this.dragging)) return;
    this.transitionGlass(active ? (this.dragging ? 1 : 5 / 7) : 0, settling ? 90 : 0, speed);
    this.lifted = active;
  }

  private lensScale(): number { return LensProfile.zoom(this.clarity); }
  private snap(index: number): void {
    this.fluidFrame = undefined;
    const x = this.clampIndex(index) * this.segmentWidth();
    if (this.opticalMotion && !this.lifted) {
      this.sliderX = x;
      return;
    }
    this.getUIContext().animateTo({ curve: curves.springMotion(0.46, 0.64) }, () => {
      this.sliderX = x;
      this.stretch = 0;
    });
  }

  private refreshReflection(): void {
    if (this.reflection && !this.disposed) {
      this.reflection.refresh(this.getUIContext(), this.reflectionStyle);
    }
  }

  private selectionChanged(): void {
    this.refreshReflection();
    if (!this.dragging) this.snap(this.selectedIndex());
  }

  // 同一帧内直接提交位移、曲面和遮罩。手指停下后仍逐帧解算流动，直到回稳。
  private follow(event: GestureEvent): void {
    const max = this.trackWidth - this.segmentWidth();
    const travel = event.offsetX - this.lastOffset;
    const previous = Math.max(0, Math.min(max, this.dragOriginX + this.lastOffset));
    this.sliderX = Math.max(0, Math.min(max, this.dragOriginX + event.offsetX));
    this.lastOffset = event.offsetX;
    this.fluid.move(Date.now(), this.sliderX - previous, event.velocityX, travel);
    this.applyFluid();
    if (this.fluidFrame) return;
    const frame: LensFrame = new LensFrame((): void => {
      if (this.disposed || this.fluidFrame !== frame || !this.dragging) return;
      const moving = this.fluid.advance(Date.now());
      this.applyFluid();
      if (moving) this.getUIContext().postFrameCallback(frame);
      else this.fluidFrame = undefined;
    });
    this.fluidFrame = frame;
    this.getUIContext().postFrameCallback(frame);
  }

  private applyFluid(): void {
    this.stretch = this.fluid.strain;
    this.lean = this.fluid.lean;
    this.lag = this.fluid.lag;
  }

  private select(index: number): void {
    const selected = this.clampIndex(index);
    const wasDragging = this.dragging;
    this.lift(false, wasDragging ? this.fluid.releaseSpeed(Date.now()) : 0);
    this.dragging = false;
    this.snap(selected);
    // 改变全局明暗会重绘整页。横拖时先让玻璃落稳，再提交最后一次主题选择。
    this.pendingTheme = '';
    if (wasDragging && this.reflectionStyle === 'theme' && !this.sizePicker && this.opticalMotion) {
      this.pendingTheme = this.modes[selected];
      return;
    }
    // 打卡列表切页期间父级可能还未回传，连续点击应以最后一次为准。
    if (this.notifyReselect || this.modes[selected] !== this.selectedMode) this.onSelect(this.modes[selected]);
  }

  private finishTheme(): void {
    const mode = this.pendingTheme;
    this.pendingTheme = '';
    if (mode && mode !== this.selectedMode) this.onSelect(mode);
  }

  private resize(size: SizeOptions): void {
    const width = Number(size.width);
    if (!Number.isFinite(width) || width <= 0 || Math.abs(width - this.trackWidth) < 0.1) return;
    this.refreshReflection();
    const fraction = this.sliderX / this.segmentWidth();
    this.getUIContext().animateTo({ duration: 0 }, () => {
      this.trackWidth = width;
      this.sliderX = (this.dragging ? fraction : this.selectedIndex()) * this.segmentWidth();
      if (this.dragging) this.dragOriginX = this.sliderX - this.lastOffset;
    });
  }

  private stopInk(): void {
    clearTimeout(this.inkTimer);
    this.inkTimer = -1;
    this.transitionInk = '';
    this.maskingInk = false;
  }

  // 换色时先保留适合旧底色的字色。渲染线程在底板越过中灰时翻转字色，最后淡回预设。
  private paletteChanged(): void {
    if (this.disposed) return;
    const nextDark = Materials.mode(this.palette) === ThemeColorMode.DARK;
    if (nextDark === this.darkSurface) return;
    this.darkSurface = nextDark;
    this.stopInk();
    this.maskingInk = true;
    this.transitionInk = nextDark ? '#13141f' : '#fafaff';
    this.inkTimer = setTimeout(() => {
      this.transitionInk = '';
      // 字色恢复后撤掉离屏合成，平时拖动无需为换色额外绘制。
      this.inkTimer = setTimeout(() => this.stopInk(), 135);
    }, 250);
  }

  private contrastTint(): string {
    if (!this.transitionInk) return this.darkSurface ? '#00fafaff' : '#0013141f';
    return this.darkSurface ? '#fafaff' : '#13141f';
  }

  private contrastTiming(): AnimateParam {
    // Motion.theme 的 360 ms 曲线上，浅转深和深转浅分别约在 110 ms 和 80 ms 经过中灰。
    return this.transitionInk ? { duration: 1, delay: this.darkSurface ? 110 : 80 } : { duration: 110 };
  }

  private labelColor(): string {
    if (this.sizePicker) return this.palette.accentStrong;
    // 浅底加深橙、绿等亮色，深底稍提亮，保留预设的色相。
    const dark = Materials.mode(this.palette) === ThemeColorMode.DARK;
    return blendColor(this.palette.accentStrong, this.palette.text, dark ? 0.18 : 0.32);
  }

  @Builder
  private inkMask() {
    Column().backgroundColor(this.contrastTint()).animation(this.contrastTiming())
      .width('100%').height('100%')
      .blendMode(this.maskingInk ? BlendMode.SRC_ATOP : BlendMode.NONE, BlendApplyType.OFFSCREEN)
      .hitTestBehavior(HitTestMode.None).accessibilityLevel('no-hide-descendants')
  }

  @Builder
  private label(index: number, selected: boolean) {
    Text(this.labels[index]).fontSize(13).fontWeight(selected ? FontWeight.Bold : FontWeight.Medium)
      .fontColor(selected ? this.labelColor() : (this.transitionInk || this.palette.textSoft))
      .animation({ duration: 1 })
      .width('100%').height(44).textAlign(TextAlign.Center).maxLines(1)
      .hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
  }

  @Builder
  private lensSurface() {
    if (deviceInfo.apiAvailable('26.0.0')) {
      Column().width('100%').height('100%').borderRadius(this.pillHeight() / 2)
        .systemMaterial(Materials.button(this.palette, false))
        .opacity(1 - 0.93 * this.clarity)
    }
    Column().width('100%').height('100%')
      .backgroundColor(this.sizePicker && Materials.mode(this.palette) !== ThemeColorMode.DARK ?
        this.palette.panel : this.palette.accentSoft)
      .opacity(this.frostOpacity() * (this.sizePicker ? 0.62 : 1))
    // 自绘画布的布局尺寸会先于弹簧到达终点。固定网格坐标，只让合成层跟随外框缩放。
    Column().width(this.reflectionWidth()).height(this.reflectionHeight())
      .drawModifier(this.reflection?.update(this.reflectionPosition(), this.reflectionLight, this.visibleLean(),
        this.pillWidth() / this.pillHeight(), this.clarity))
      .scale({ x: this.pillWidth() / this.reflectionWidth(), y: this.pillHeight() / this.reflectionHeight(),
        centerX: 0, centerY: 0 })
    // 高斯模糊仅在倒影图层内合成，轮廓与文字独立绘制。
    Column().width('100%').height('100%')
      .drawModifier(this.rim.update(this.clarity,
        Materials.mode(this.palette) === ThemeColorMode.DARK, this.palette.accent, this.visibleLean()))
  }

  build() {
    Column() {
      Stack({ alignContent: Alignment.TopStart }) {
        // 只挖去透镜内的原字，背景与触控区域都保留。遮罩与玻璃共用位移、形变和压缩。
        Stack({ alignContent: Alignment.TopStart }) {
          Row() {
            ForEach(this.modes, (mode: string, index: number) => {
              Button({ type: ButtonType.Normal, stateEffect: false }) {
                this.label(index, false)
              }.id(this.idPrefix + mode).width((100 / this.modes.length) + '%').height(44).padding(0).borderRadius(12)
                .backgroundColor(Color.Transparent)
                .accessibilityText(this.labels[index] + (this.selectedMode === mode ? '，已选中' : ''))
                .onClick(() => this.select(index))
            }, (mode: string) => mode)
          }.width('100%').height(44)
          this.inkMask()
          Column().width(this.pillWidth()).height(this.pillHeight()).clipShape(this.contour())
            .backgroundColor(Color.White)
            .position({ x: this.pillX(), y: this.pillY() })
            .blendMode(BlendMode.DST_OUT, BlendApplyType.OFFSCREEN)
            .hitTestBehavior(HitTestMode.None).accessibilityLevel('no-hide-descendants')
        }.width('100%').height(44).blendMode(BlendMode.SRC_OVER, BlendApplyType.OFFSCREEN)
        // 仅重复不可交互的文字前景；原始按钮、标签位置和无障碍节点保持固定。
        Stack({ alignContent: Alignment.TopStart }) {
          this.lensSurface()
          // 镜心缩放独立于跟手位移，调节清晰度时不重置横向弹簧。
          Stack({ alignContent: Alignment.TopStart }) {
            Row() {
              if (!this.lens) {
                ForEach(this.modes, (_mode: string, index: number) => {
                  Column() { this.label(index, true) }.width((100 / this.modes.length) + '%')
                }, (mode: string) => mode)
              }
            }.width(this.trackWidth).height(44)
              .drawModifier(this.lens?.update(this.clarity,
                this.reflectionPosition() * this.trackWidth - this.segmentWidth() / 2, this.pillWidth(), this.pillHeight(),
                this.transitionInk || this.labelColor(), Materials.mode(this.palette) === ThemeColorMode.DARK, this.visibleLean()))
              .position({ x: -this.pillX(), y: -this.pillY() })
            this.inkMask()
          }.width('100%').height('100%')
            // 拖动时不向子画布传入 SRC_OVER，以免覆盖色散笔画使用的正片叠底和滤色。
            .blendMode(this.maskingInk ? BlendMode.SRC_OVER : BlendMode.NONE, BlendApplyType.OFFSCREEN)
            .scale({ x: this.lensScale(), y: this.lensScale() })
        }.width(this.pillWidth()).height(this.pillHeight()).clipShape(this.contour())
          .shadow({ radius: 9 + 7 * this.elevation, offsetY: 2 + 4 * this.elevation, color: '#33101C34', fill: false })
          .position({ x: this.pillX(), y: this.pillY() })
          // 透镜内的文字行和倒影也要穿透，轻点始终由下层固定按钮处理。
          .hitTestBehavior(HitTestMode.BLOCK_DESCENDANTS).accessibilityLevel('no-hide-descendants')
          .id(this.indicatorId || this.idPrefix + 'selection-indicator')
      }.width('100%').height(44)
        .onSizeChange((_old: SizeOptions, size: SizeOptions) => this.resize(size))
        .onTouch((event: TouchEvent) => {
          if (event.type === TouchType.Down) {
            this.lift(true);
            this.dragOriginX = this.reflectionPosition() * this.trackWidth - this.segmentWidth() / 2;
            this.lastOffset = 0;
            this.fluid.reset(Date.now());
            this.fluidFrame = undefined;
          } else if (!this.dragging && (event.type === TouchType.Up || event.type === TouchType.Cancel)) {
            this.lift(false);
          }
        })
        .priorityGesture(PanGesture({ fingers: 1, direction: PanDirection.Horizontal, distance: 6 })
          .onActionStart((event: GestureEvent) => {
            this.dragging = true;
            this.lift(true);
            this.follow(event);
          })
          .onActionUpdate((event: GestureEvent) => { if (this.dragging) this.follow(event); })
          .onActionEnd(() => {
            if (this.dragging) this.select(this.sliderX / this.segmentWidth());
          })
          .onActionCancel(() => {
            this.lift(false);
            this.dragging = false;
            this.snap(this.selectedIndex());
          }))
    }.width('100%').padding(this.sizePicker ? 0 : 3).borderRadius(14)
      .backgroundColor(this.sizePicker ? Color.Transparent : Materials.fallback(this.palette))
  }
}
