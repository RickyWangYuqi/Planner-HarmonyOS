import { LensProfile } from './LensProfile';
import { AnimatorResult, DrawContext, UIContext } from '@kit.ArkUI';
import { drawing } from '@kit.ArkGraphics2D';
import { image } from '@kit.ImageKit';

const COLUMNS = 36;
const ROWS = 6;
const COUNT = (COLUMNS + 1) * (ROWS + 1);

// 只取滑块附近的局部内容，不含滑块本身。拖动过程中只变换缓存的网格。
export class LensReflection extends DrawModifier {
  private brush: drawing.Brush = new drawing.Brush();
  private blurLayer: drawing.Brush = new drawing.Brush();
  private points: number[] = new Array<number>(COUNT * 2);
  private colors: number[] = new Array<number>(COUNT);
  private upper?: image.PixelMap;
  private lower?: image.PixelMap;
  private ambient?: image.PixelMap;
  private previousUpper?: image.PixelMap;
  private previous?: image.PixelMap;
  private previousTint?: image.PixelMap;
  private fade?: AnimatorResult;
  private mix: number = 1;
  private position: number = 0.5;
  private clarity: number = 0;
  private lean: number = 0;
  private aspect: number = 0;
  private crown: number = 0;
  private timer: number = -1;
  private revision: number = 0;

  constructor(density: number) {
    super();
    // 投影后统一做高斯模糊，按屏幕密度换算标准差，避免每帧重建滤镜。
    const sigma = Math.max(1, 1.16 * density);
    try {
      this.blurLayer.setImageFilter(drawing.ImageFilter.createBlurImageFilter(sigma, sigma, drawing.TileMode.DECAL));
    } catch (_) {
      // 极少数设备不支持滤镜时仍可绘制倒影。
    }
    this.brush.setAntiAlias(true);
    this.brush.setColor(0xFFFFFFFF);
  }

  clear(): void {
    this.revision++;
    clearTimeout(this.timer);
    this.fade?.cancel();
    this.fade = undefined;
    this.previousUpper = undefined;
    this.previous = undefined;
    this.previousTint = undefined;
    this.ambient = undefined;
    this.upper = undefined;
    this.lower = undefined;
  }

  refresh(ui: UIContext, style: string): void {
    const version = ++this.revision;
    clearTimeout(this.timer);
    // 等待尺寸切换、透明度或主题过渡稳定，多次连续调整只取最后一次。
    this.timer = setTimeout(async () => {
      const maps = await Promise.all([this.sample(ui, 'lens-title-' + style, 48),
        // 打卡只采样分节标题所在的顶部窄条，避开下方的个人计划。
        style === 'checkin' ? this.sample(ui, 'checkin-plan-lists', 28) :
          this.sample(ui, 'lens-preview-' + style, 68)]);
      if (version !== this.revision) return;
      const tint = maps[1] ? await this.averageColor(maps[1]) : undefined;
      if (version !== this.revision) return;
      this.previousTint = this.ambient;
      this.ambient = tint;
      this.previousUpper = this.upper;
      this.upper = maps[0];
      this.previous = this.lower;
      this.lower = maps[1];
      this.fade?.cancel();
      this.mix = 0;
      const fade = ui.createAnimator({ duration: 180, easing: 'ease-in-out', delay: 0,
        fill: 'forwards', direction: 'normal', iterations: 1, begin: 0, end: 1 });
      this.fade = fade;
      fade.onFrame = (value: number) => {
        if (this.fade !== fade) return;
        this.mix = value;
        this.invalidate();
      };
      fade.onFinish = () => {
        if (this.fade !== fade) return;
        this.mix = 1;
        this.previousUpper = undefined;
        this.previous = undefined;
        this.previousTint = undefined;
        this.fade = undefined;
        this.invalidate();
      };
      fade.play();
    }, 460);
  }

  // 静止时只保留一个色点，避免卡片内容在松手后仍可辨认。
  private async averageColor(map: image.PixelMap): Promise<image.PixelMap | undefined> {
    try {
      const size = map.getImageInfoSync().size;
      return await map.createScaledPixelMap(1 / size.width, 1 / size.height, image.AntiAliasingLevel.HIGH);
    } catch (_) {
      return undefined;
    }
  }

  private async sample(ui: UIContext, id: string, depth: number): Promise<image.PixelMap | undefined> {
    try {
      const size = ui.getFrameNodeById(id)?.getMeasuredSize();
      if (!size || size.width < 1 || size.height < 1) return undefined;
      return await ui.getComponentSnapshot().get(id, { scale: 0.32, waitUntilRenderFinished: true,
        region: { left: 0, top: 0, right: Math.floor(size.width),
          bottom: Math.floor(Math.min(size.height, ui.vp2px(depth))) } });
    } catch (_) {
      // 预览被收起或系统暂时不能采样时保留材质和字形。
      return undefined;
    }
  }

  update(position: number, clarity: number, lean: number = 0, aspect: number = 0, crown: number = clarity): LensReflection {
    this.crown = crown;
    this.aspect = aspect;
    this.lean = lean;
    this.position = position;
    this.clarity = clarity;
    this.invalidate();
    return this;
  }

  drawFront(ctx: DrawContext): void {
    if (!this.upper && !this.lower && !this.previous && !this.previousUpper) return;
    ctx.canvas.attachBrush(this.brush);
    if (this.previousTint) this.tint(ctx, this.previousTint, 1 - this.mix);
    if (this.ambient) this.tint(ctx, this.ambient, this.mix);
    ctx.canvas.detachBrush();
    if (this.clarity <= 0) return;
    // 渐变交接的两组环境采样共用实际宽高比，避免加速时倒影错开轮廓。
    const w = ctx.sizeInPixel.width;
    const h = ctx.sizeInPixel.height;
    if (w <= 0 || h <= 0) return;
    const profile = new LensProfile(w, this.aspect > 0 ? w / this.aspect : h, this.lean, this.crown);
    ctx.canvas.saveLayer({ left: 0, top: 0, right: ctx.sizeInPixel.width, bottom: ctx.sizeInPixel.height }, this.blurLayer);
    ctx.canvas.attachBrush(this.brush);
    try {
      if (this.previousUpper) this.surface(ctx, profile, this.previousUpper, true, 1 - this.mix);
      if (this.upper) this.surface(ctx, profile, this.upper, true, this.mix);
      if (this.previous) this.surface(ctx, profile, this.previous, false, 1 - this.mix);
      if (this.lower) this.surface(ctx, profile, this.lower, false, this.mix);
    } finally {
      ctx.canvas.detachBrush();
      ctx.canvas.restore();
    }
  }

  private tint(ctx: DrawContext, map: image.PixelMap, opacity: number): void {
    const w = ctx.sizeInPixel.width;
    const h = ctx.sizeInPixel.height;
    const low = Math.round(14 * opacity) * 0x1000000 + 0xFFFFFF;
    ctx.canvas.drawPixelMapMesh(map, 1, 1, [0, 0, w, 0, 0, h, w, h], 0,
      [0x00FFFFFF, 0x00FFFFFF, low, low], 0);
  }

  // 每侧只投影离它最近的一条环境采样。把远处细节压到内壁并渐隐，给中间的文字留出净空。
  private surface(ctx: DrawContext, profile: LensProfile, map: image.PixelMap, top: boolean, opacity: number): void {
    if (opacity <= 0) return;
    const w = ctx.sizeInPixel.width;
    const h = ctx.sizeInPixel.height;
    const radius = h / 2;
    const alpha = opacity * this.clarity * (top ? 0.38 : 0.48);
    for (let row = 0; row <= ROWS; row++) {
      const v = row / ROWS;
      const depth = top ? 1 - v : v;
      // 越接近外缘，光线越贴着曲面。横向视差随入射方向和深度变化。
      const sine = 1 - depth;
      const cosine = Math.sqrt(Math.max(0, 1 - sine * sine));
      const transmitted = sine / 1.56;
      const shift = sine - transmitted * cosine / Math.sqrt(1 - transmitted * transmitted);
      const focus = this.position + (0.5 - this.position) * (0.12 + 0.23 * depth) + this.lean * 0.04 * shift;
      const span = (top ? 1.54 : 1.72) + 0.30 * depth;
      const gain = (1 - depth * depth) * (0.80 + 0.20 * shift);
      for (let col = 0; col <= COLUMNS; col++) {
        const k = row * (COLUMNS + 1) + col;
        const local = (col / COLUMNS - focus) * span;
        const axis = Math.max(-1, Math.min(1, Math.tanh(2.25 * local) / 0.90));
        const x = (1 + axis) * w / 2;
        const arc = profile.heightAt(x) * radius / profile.radius;
        const side = axis * axis;
        const bevel = (0.165 + 0.104 * side) * (0.76 + 0.24 * this.clarity) * (1 + 0.17 * axis * this.lean);
        const inset = radius - arc + arc * (0.018 + bevel * depth);
        this.points[2 * k] = x;
        this.points[2 * k + 1] = top ? inset : h - inset;
        const margin = Math.min(1, Math.min(col, COLUMNS - col) / 3);
        const taper = margin * margin * (3 - 2 * margin);
        const edge = taper * Math.min(1, arc / (radius * 0.55));
        this.colors[k] = Math.round(255 * alpha * edge * gain) * 0x1000000 + 0xFFFFFF;
      }
    }
    ctx.canvas.drawPixelMapMesh(map, COLUMNS, ROWS, this.points, 0, this.colors, 0);
  }
}
