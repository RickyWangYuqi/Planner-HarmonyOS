// 一侧由椭圆端面和通向最高点的抛物线组成，两段在接点处等高、同斜率。
class LensCap {
  rx: number;
  ry: number;
  join: number;
  height: number;
  angle: number;

  constructor(rx: number, radius: number, apex: number, sag: number) {
    this.rx = rx;
    // 求出椭圆上应提前转入抛物线的位置。收回到胶囊时，两端恢复为半圆。
    const ratio = sag / (1 - sag);
    const span = Math.max(0, apex / rx - 1);
    const cosine = ratio > 0 ? 4 * ratio / (span + Math.sqrt(span * span + 8 * ratio * (1 + 2 * ratio))) : 0;
    this.angle = Math.acos(cosine);
    this.join = rx * (1 - cosine);
    this.height = radius * (1 - sag);
    this.ry = this.height / Math.sqrt(1 - cosine * cosine);
  }
}

// 轮廓、文字遮罩、侧壁和倒影共用这一截面，长度沿用调用方的 vp 或物理像素。
export class LensProfile {
  left: LensCap;
  right: LensCap;
  radius: number;
  width: number;
  apex: number;

  static zoom(clarity: number): number { return 1 + clarity * 0.245; }

  constructor(width: number, height: number, lean: number, clarity: number = 0) {
    this.width = width;
    this.radius = height / 2;
    const bend = Math.max(-1, Math.min(1, lean));
    const tail = Math.abs(bend) * 0.32;
    const r = Math.min(this.radius, width * (1 - 0.14 * Math.abs(bend)) / (2 + tail));
    const a = r * (bend > 0 ? 1 + tail : 1);
    const b = r * (bend < 0 ? 1 + tail : 1);
    this.apex = a + (width - a - b) * (0.5 + 0.22 * bend);
    // 浮起时中部微鼓，最高点随惯性向前移动，身后留下更长的缓弧。
    const crown = 0.058 * clarity * (1 - 0.62 * Math.abs(bend));
    this.left = new LensCap(a, this.radius, this.apex, crown + 0.158 * Math.max(0, bend));
    this.right = new LensCap(b, this.radius, width - this.apex, crown + 0.158 * Math.max(0, -bend));
  }

  heightAt(x: number): number {
    const left = x < this.apex;
    const cap = left ? this.left : this.right;
    const distance = left ? x : this.width - x;
    if (distance < cap.join) {
      const u = 1 - distance / cap.rx;
      return cap.ry * Math.sqrt(Math.max(0, 1 - u * u));
    }
    const reach = (left ? this.apex : this.width - this.apex) - cap.join;
    const t = Math.abs(this.apex - x) / Math.max(0.0001, reach);
    return this.radius - (this.radius - cap.height) * t * t;
  }

  commands(): string {
    const w = this.width;
    const c = this.radius;
    const a = this.left.join;
    const b = w - this.right.join;
    const l = this.left.height;
    const r = this.right.height;
    const leftArc = ' A' + this.left.rx + ' ' + this.left.ry + ' 0 0 1 ';
    const rightArc = ' A' + this.right.rx + ' ' + this.right.ry + ' 0 0 1 ';
    const u = (a + this.apex) / 2;
    const v = (b + this.apex) / 2;
    return 'M' + a + ' ' + (c - l) +
      ' Q' + u + ' 0 ' + this.apex + ' 0 Q' + v + ' 0 ' + b + ' ' + (c - r) +
      rightArc + w + ' ' + c + rightArc + b + ' ' + (c + r) +
      ' Q' + v + ' ' + (2 * c) + ' ' + this.apex + ' ' + (2 * c) +
      ' Q' + u + ' ' + (2 * c) + ' ' + a + ' ' + (c + l) +
      leftArc + '0 ' + c + leftArc + a + ' ' + (c - l) + ' Z';
  }
}
