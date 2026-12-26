import { LensProfile } from './LensProfile';
import { DrawContext } from '@kit.ArkUI';
import { common2D, drawing } from '@kit.ArkGraphics2D';

// 沿胶囊轮廓排布一圈窄网格。只保留边缘的明暗和透射色，反光由真实的周边采样提供。
const STEPS = 20;
const DEPTHS: number[] = [0, 0.036, 0.061, 0.11, 0.205, 0.32];
const STRIDE = DEPTHS.length;

export class LensRim extends DrawModifier {
  private brush: drawing.Brush = new drawing.Brush();
  private points: common2D.Point[] = [];
  private indices: number[] = [];
  private colors: number[] = [];
  private dark: boolean = false;
  private clarity: number = 0;
  private lean: number = 0;
  private tint: number = 0;

  constructor() {
    super();
    this.brush.setAntiAlias(true);
    for (let i = 0; i < 4 * STEPS; i++) {
      for (let j = 0; j < STRIDE; j++) {
        this.points.push({ x: 0, y: 0 });
        this.colors.push(0);
        if (j === STRIDE - 1) continue;
        const a = i * STRIDE + j;
        const b = (i + 1) % (4 * STEPS) * STRIDE + j;
        this.indices.push(a, b, b + 1, a, b + 1, a + 1);
      }
    }
  }

  update(clarity: number, dark: boolean, tint: string, lean: number = 0): LensRim {
    this.lean = lean;
    this.clarity = clarity;
    this.dark = dark;
    this.tint = parseInt(tint.slice(-6), 16);
    this.invalidate();
    return this;
  }

  private rgba(color: number, alpha: number): number {
    return Math.round(255 * Math.min(1, alpha)) * 0x1000000 + color;
  }

  drawFront(ctx: DrawContext): void {
    const w = ctx.sizeInPixel.width;
    const h = ctx.sizeInPixel.height;
    if (w < h || h < 1) return;
    const r = h / 2;
    const profile = new LensProfile(w, h, this.lean, this.clarity);
    for (let i = 0; i < 4 * STEPS; i++) {
      // 两端的椭圆与上下曲面沿同一切线连接。
      const side = Math.floor(i / STEPS);
      const u = (i % STEPS) / STEPS;
      const atEnd = side === 1 || side === 3;
      const across = side === 0 ? u : 1 - u;
      const bridgeX = profile.left.join + (w - profile.left.join - profile.right.join) * across;
      const left = atEnd ? side === 3 : bridgeX < profile.apex;
      const cap = left ? profile.left : profile.right;
      const sign = left ? -1 : 1;
      const angle = cap.angle * (2 * u - 1) * sign;
      const reach = (left ? profile.apex : w - profile.apex) - cap.join;
      const dx = atEnd ? sign * cap.rx * Math.cos(angle) :
        (bridgeX - profile.apex) * (cap.rx - cap.join) / Math.max(0.0001, reach);
      const dy = atEnd ? cap.ry * Math.sin(angle) : (side === 0 ? -1 : 1) * profile.heightAt(bridgeX);
      const x = atEnd ? (left ? cap.rx : w - cap.rx) + dx : bridgeX;
      const nx = dx / cap.rx;
      const k = i * STRIDE;
      // 仅根据曲率产生轻微的边缘吸收，不设置光源方向、白描边或固定亮斑。
      const sideGain = (0.60 + 0.40 * Math.abs(nx)) * (1 + 0.24 * this.lean * nx);
      const ink = this.dark ? 0x050811 : 0x25344D;
      this.colors[k] = this.rgba(ink, (this.dark ? 0.27 : 0.17) * sideGain);
      this.colors[k + 1] = this.rgba(this.tint, (this.dark ? 0.22 : 0.065) * sideGain);
      this.colors[k + 2] = this.rgba(this.tint, (this.dark ? 0.13 : 0.025) * sideGain);
      this.colors[k + 3] = this.rgba(ink, (this.dark ? 0.10 : 0.037) * sideGain * this.clarity);
      this.colors[k + 4] = this.rgba(this.tint, 0.04 * sideGain * this.clarity);
      this.colors[k + 5] = 0;
      for (let j = 0; j < STRIDE; j++) {
        // 浮起时内侧色带随曲率向里展开，最外圈保持贴合。
        const depth = DEPTHS[j];
        const spread = Math.min(depth, (DEPTHS[STRIDE - 1] - depth) * 2);
        const inset = 1 - depth * (0.8 + 0.42 * Math.abs(nx)) * (1 + spread * this.clarity);
        this.points[k + j].x = x - dx * (1 - inset);
        this.points[k + j].y = r + dy * inset;
      }
    }
    ctx.canvas.attachBrush(this.brush);
    try {
      ctx.canvas.drawVertices(drawing.VertexMode.TRIANGLES_VERTEXMODE, this.points.length,
        this.points, null, this.colors, this.indices.length, this.indices, drawing.BlendMode.SRC_OVER);
    } catch (_) {
      // 设备拒绝绘制网格时略过本帧边缘，保留透镜文字与手势。
    } finally {
      ctx.canvas.detachBrush();
    }
  }
}
