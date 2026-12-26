import { LensProfile } from './LensProfile';
import { DrawContext } from '@kit.ArkUI';
import { drawing } from '@kit.ArkGraphics2D';
import { image } from '@kit.ImageKit';

const COLS = 28;
const ROWS = 12;
const MAX_FILTER_ALPHA = 198;
const ARC_COLS = 32;
// 奇数行让镜心两侧各有一个独立的边界顶点。
const ARC_ROWS = 17;
const ARC_POINTS = (ARC_COLS + 1) * (ARC_ROWS + 1);
const POINTS = (COLS + 1) * (ROWS + 1);

// 只缓存当前选择器的字形。镜面移动时变换网格顶点，不截图、不读取桌面或页面像素。
export class SizeLens extends DrawModifier {
  private brush: drawing.Brush = new drawing.Brush();
  private glyphs: image.PixelMap[] = [];
  private unit: number;
  private w: number;
  private h: number;
  private origin: number = 0;
  private width: number = 0;
  private height: number = 0;
  private tint: number = 0;
  private dark: boolean = false;
  private spectral: drawing.Brush = new drawing.Brush();
  private redFilter: number = 0;
  private blueFilter: number = 0;
  private core: number[] = [];
  private clarity: number = 0;
  private lean: number = 0;
  private vertices: number[] = new Array<number>(POINTS * 2);
  private blue: number[] = new Array<number>(POINTS * 2);
  private red: number[] = new Array<number>(POINTS * 2);
  private colors: number[] = new Array<number>(POINTS);
  private cold: number[] = new Array<number>(POINTS);
  private warm: number[] = new Array<number>(POINTS);
  private glintPoints: number[] = new Array<number>(ARC_POINTS * 2);
  private glintColors: number[] = new Array<number>(ARC_POINTS);
  private scatter: drawing.Brush = new drawing.Brush();

  constructor(labels: string[], density: number, font: number) {
    super();
    this.unit = density;
    // 沿长边柔化笔画间隙，径向保持细窄，不把倒像晕回文字区域。
    this.scatter.setImageFilter(drawing.ImageFilter.createBlurImageFilter(1.26 * density, 0.48 * density,
      drawing.TileMode.DECAL));
    // 四字中文标签需要整字宽度并留出抗锯齿边距，数字尺寸沿用原网格。
    let em = 3;
    for (const label of labels) {
      if (label.length > 3) em = Math.max(em, label.length + 0.5);
    }
    this.w = Math.ceil(font * em);
    this.h = Math.ceil(font * 1.8);
    this.brush.setAntiAlias(true);
    this.brush.setColor(0xFFFFFFFF);
    // 弧边会局部放大笔画，按两倍分辨率缓存以免折射时看到像素阶梯。
    const w = this.w * 2;
    const h = this.h * 2;
    const ctx = new OffscreenCanvasRenderingContext2D(w, h, new RenderingContextSettings(true));
    // 离屏画布尺寸按 vp 指定，字体字符串中的 px 则是实际像素。
    ctx.font = 'bold ' + Math.round(font * density * 2) + 'px sans-serif';
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.fillStyle = '#FFFFFF';
    for (const label of labels) {
      ctx.clearRect(0, 0, w, h);
      ctx.fillText(label, w / 2, h / 2);
      this.glyphs.push(ctx.getPixelMap(0, 0, w, h));
    }
  }

  // 浅色底按通道相乘，深色底用互补色做滤色。重合处还原主题文字色，分离处才有色差。
  private prepareChannels(tint: number, dark: boolean): void {
    this.tint = tint;
    this.dark = dark;
    this.spectral.setAntiAlias(true);
    this.spectral.setColor(0xFFFFFFFF);
    this.spectral.setBlendMode(dark ? drawing.BlendMode.SCREEN : drawing.BlendMode.MULTIPLY);
    const red = (tint >> 16) & 255;
    const blue = tint & 255;
    this.redFilter = (red << 16) | (dark ? 0 : 0x00FFFF);
    this.blueFilter = blue | (dark ? 0 : 0xFFFF00);
    for (let a = 0; a <= MAX_FILTER_ALPHA; a++) {
      const r = this.residual(red, a / 255);
      const b = this.residual(blue, a / 255);
      this.core[a] = 0xFF000000 + (r << 16) + (tint & 0xFF00) + b;
    }
  }

  private residual(channel: number, opacity: number): number {
    const base = this.dark ? 255 - channel : channel;
    const value = Math.round(base / (1 - opacity * (1 - base / 255)));
    return this.dark ? 255 - value : value;
  }

  update(clarity: number, x: number, width: number, height: number, color: string, dark: boolean = false, lean: number = 0): SizeLens {
    this.lean = lean;
    this.clarity = clarity;
    this.origin = x;
    this.width = width;
    this.height = height;
    const tint = parseInt('FF' + color.slice(-6), 16);
    if (this.tint !== tint || this.dark !== dark) this.prepareChannels(tint, dark);
    this.invalidate();
    return this;
  }

  // 以实际笔画为入射点。上、下半部各自折返到最近的内壁，进入圆角后改沿端面法线汇聚。
  private reflectInk(ctx: DrawContext, map: image.PixelMap, profile: LensProfile, dx: number,
    center: number, zoom: number): void {
    const half = this.width / 2;
    if (half < 1 || Math.abs(dx) - this.w / 2 >= half) return;
    const mid = ctx.sizeInPixel.height / 2;
    const scale = this.unit / zoom;
    const power = this.clarity * (this.dark ? 0.81 : 0.95);
    for (let col = 0; col <= ARC_COLS; col++) {
      const source = dx + (col / ARC_COLS - 0.5) * this.w;
      const side = source < 0 ? -1 : 1;
      const cap = side < 0 ? profile.left : profile.right;
      const shoulder = half - cap.join;
      const u = Math.max(0, (Math.abs(source) - shoulder) / cap.rx);
      const reach = (side < 0 ? profile.apex : this.width - profile.apex) - cap.join;
      const slope = (half + source - profile.apex) * (cap.rx - cap.join) / Math.max(1, reach);
      const arc = u > 0 ? cap.ry : profile.heightAt(half + source);
      for (let row = 0; row <= ARC_ROWS; row++) {
        const k = row * (ARC_COLS + 1) + col;
        const y = (row / ARC_ROWS - 0.5) * this.h;
        const v = Math.abs(y) / Math.max(1, arc);
        const depth = Math.min(1, Math.sqrt(u * u + v * v));
        // 内侧笔画压成紧贴镜缘的窄色带，随入射角增大向内展开，贴近原字处渐隐。
        const inset = 0.036 + depth * (0.34 - 0.095 * depth);
        const angle = u > 0 ? cap.angle * (2 / Math.PI) * Math.atan2(v + 0.065, u) : 0;
        const x = u > 0 ? side * (half - cap.rx + cap.rx * Math.cos(angle) * (1 - inset)) :
          source - slope * inset;
        const height = arc * (u > 0 ? Math.sin(angle) : 1);
        this.glintPoints[k * 2] = center * this.unit + x * scale;
        this.glintPoints[k * 2 + 1] = mid + Math.sign(y) * height * (1 - inset) * scale;
        // 中间两行全透明，避免上下两片网格之间的三角形穿越镜心。
        const fade = Math.min(1, (1 - depth) * 3) / (1 + 2.9 * u);
        const alpha = Math.abs(row * 2 - ARC_ROWS) === 1 ? 0 : power * fade;
        this.glintColors[k] = Math.round(255 * alpha) * 0x1000000 + (this.tint & 0xFFFFFF);
      }
    }
    const pad = this.unit * 4;
    ctx.canvas.saveLayer({ left: center * this.unit - half * scale - pad, top: 0,
      right: center * this.unit + half * scale + pad, bottom: ctx.sizeInPixel.height }, this.scatter);
    ctx.canvas.attachBrush(this.brush);
    try {
      ctx.canvas.drawPixelMapMesh(map, ARC_COLS, ARC_ROWS, this.glintPoints, 0, this.glintColors, 0);
    } finally {
      ctx.canvas.detachBrush();
      ctx.canvas.restore();
    }
  }

  drawFront(context: DrawContext): void {
    if (this.height <= 0) return;
    const segment = context.sizeInPixel.width / this.unit / this.glyphs.length;
    const midY = context.sizeInPixel.height / this.unit / 2;
    const half = Math.max(1, this.width / 2);
    const profile = new LensProfile(this.width, this.height, this.lean, this.clarity);
    const zoom = LensProfile.zoom(this.clarity);
    for (let i = 0; i < this.glyphs.length; i++) {
      const dx = i * segment - this.origin;
      // 吸附过程中只处理镜面覆盖的字形，落稳后恢复原始坐标。
      if (this.clarity > 0 && Math.abs(dx) > half + this.w / 2 + 4) continue;
      const strength = this.clarity;
      const midX = (i + 0.5) * segment;
      let edge = false;
      for (let row = 0; row <= ROWS; row++) {
        const y = (row / ROWS - 0.5) * this.h;
        for (let col = 0; col <= COLS; col++) {
          const k = row * (COLS + 1) + col;
          const x = (col / COLS - 0.5) * this.w;
          // 先让镜心放大，再把靠外的笔画带回所在位置，使镜片内外在裁切线衔接。
          const offset = dx + x;
          const distance = Math.abs(offset);
          const sign = Math.sign(offset);
          const cap = sign < 0 ? profile.left : profile.right;
          const radius = cap.rx;
          const ry = cap.ry;
          const flat = Math.max(0, half - radius);
          const p = Math.min(1, distance / Math.max(1, flat));
          const drift = offset * (zoom - 1) * p * p * (3 - 2 * p);
          const u = Math.max(0, (distance - flat) / Math.max(1, radius));
          const v = y * zoom / Math.max(1, ry);
          const radial = Math.sqrt(u * u + v * v);
          const t = Math.min(1, radial);
          // 中段先收束，越过肩部再沿弧面展开。边界位移归零，弯折量随两端曲率变化。
          const bend = strength * Math.min(1, u * u) * (1 - t);
          const pull = sign * radius * bend * (1.18 + 0.14 * this.lean * sign);
          const vx = (midX + x - (drift + pull) / zoom) * this.unit;
          const seam = Math.min(1, Math.max(0, (radial - 0.79) / 0.29));
          const scaleY = (1 + 1.32 * bend) / (1 + (zoom - 1) * seam * seam * (3 - 2 * seam));
          const vy = (midY + y * scaleY) * this.unit;
          this.vertices[2 * k] = vx;
          this.vertices[2 * k + 1] = vy;
          // 鼓面内侧也有轻微色散。镜心的通道完全重合，靠弧边逐渐沿法线分开。
          const slope = Math.min(1, Math.max(0, (t - 0.18) / 0.82));
          const interior = Math.min(1, distance / half);
          const nx = u + 0.32 * interior * (1 - Math.min(1, u));
          const arc = slope * (0.38 + 0.62 * slope) * Math.min(1, u * 1.8);
          const tilt = Math.min(1, Math.sqrt(interior * interior + v * v));
          const spread = strength * (arc + (1 - arc) * 0.36 * tilt * (2 - tilt));
          const normal = spread * this.unit / Math.max(0.01, Math.sqrt(nx * nx + v * v));
          const sx = sign * nx * normal;
          const sy = v * normal;
          this.red[2 * k] = vx + sx * 0.53;
          this.red[2 * k + 1] = vy + sy * 0.53;
          this.blue[2 * k] = vx - sx * 0.79;
          this.blue[2 * k + 1] = vy - sy * 0.79;
          const a = Math.round(MAX_FILTER_ALPHA * spread);
          this.colors[k] = this.core[a];
          this.warm[k] = a * 0x1000000 + this.redFilter;
          this.cold[k] = a * 0x1000000 + this.blueFilter;
          if (a > 0) edge = true;
        }
      }
      const map = this.glyphs[i];
      const canvas = context.canvas;
      if (edge) {
        this.reflectInk(context, map, profile, dx, midX - dx, zoom);
        // 通道只在字形的局部图层混合，避免对玻璃和倒影染色。
        const pad = this.w / 2 + 12 + (Math.abs(dx) + this.w / 2) * (zoom - 1);
        canvas.saveLayer({ left: (midX - pad) * this.unit, top: 0, right: (midX + pad) * this.unit,
          bottom: context.sizeInPixel.height }, null);
      }
      canvas.attachBrush(edge ? this.spectral : this.brush);
      try {
        canvas.drawPixelMapMesh(map, COLS, ROWS, this.vertices, 0, this.colors, 0);
        if (edge) {
          canvas.drawPixelMapMesh(map, COLS, ROWS, this.red, 0, this.warm, 0);
          canvas.drawPixelMapMesh(map, COLS, ROWS, this.blue, 0, this.cold, 0);
        }
      } finally {
        canvas.detachBrush();
        if (edge) canvas.restore();
      }
    }
  }
}
