// 以 vp/s 输入有方向的手势速度。表层先跟手，内部流动稍慢，二者的差决定拉伸和回涌。
export class LensMotion {
  // lag 只影响视觉位置，永远不用它决定停在哪一档。
  lag: number = 0;
  strain: number = 0;
  lean: number = 0;
  strainRate: number = 0;
  leanRate: number = 0;
  private surface: number = 0;
  private bulk: number = 0;
  private drive: number = 0;
  private time: number = 0;
  private sampledAt: number = 0;
  private velocity: number = 0;

  reset(now: number): void {
    this.lag = 0;
    this.strain = 0;
    this.lean = 0;
    this.strainRate = 0;
    this.leanRate = 0;
    this.surface = 0;
    this.bulk = 0;
    this.drive = 0;
    this.velocity = 0;
    this.time = now;
    this.sampledAt = now;
  }

  // 记录手指的实际速度。即使滑块已抵达末档，仍保留最后一小段甩动的方向。
  releaseSpeed(now: number): number {
    const age = Math.max(0, now - this.sampledAt - 24);
    if (age >= 120) return 0;
    return this.velocity * Math.exp(-age / 28) * (1 - age / 120);
  }

  move(now: number, delta: number, velocity: number, travel: number = delta): void {
    const elapsed = Math.max(5, Math.min(34, now - this.sampledAt));
    const measured = travel * 1000 / elapsed;
    // 刚换向时系统报告的速度可能仍指向上一侧，以实际位移为准。
    const speed = Number.isFinite(velocity) && velocity * measured > 0 ?
      0.6 * measured + 0.4 * velocity : measured;
    if (now - this.time > 34) this.advance(now - 12);
    const previous = this.releaseSpeed(now);
    const response = 1 - Math.exp(-elapsed / (previous * speed < 0 ? 9 : 22));
    this.velocity = previous + (1050 * Math.tanh(speed / 1050) - previous) * response;
    // 形变和跟手滞后只看轨道内的位移，手指越过端点后不继续拉长。
    this.drive = delta === 0 ? 0 : Math.tanh(speed / 490);
    this.sampledAt = now;
    this.advance(now);
    // 对两次触点间的线性位移作指数跟随。换向时先消耗上一段滞后，不让轮廓倒着抖动。
    const fraction = elapsed / 15;
    this.lag = Math.max(-9, Math.min(9, this.lag + delta * (1 - Math.exp(-fraction)) / fraction));
  }

  advance(now: number): boolean {
    if (now - this.sampledAt > 460 || now < this.time) {
      this.reset(now);
      return false;
    }
    this.lag *= Math.exp(-(now - this.time) / 15);
    // 限制积分步长，避免高刷、手势合帧或主线程短暂停顿改变回弹强度。
    while (this.time < now) {
      const dt = Math.min(now - this.time, 4) / 1000;
      this.time = Math.min(now, this.time + dt * 1000);
      const drive = this.time - this.sampledAt < 26 ? this.drive : 0;
      this.surface += (drive - this.surface) * (1 - Math.exp(-dt / 0.016));
      this.bulk += (this.surface - this.bulk) * (1 - Math.exp(-dt / 0.085));
      const speed = Math.abs(this.surface);
      const change = speed - Math.abs(this.bulk);
      const reversal = Math.max(0, -this.surface * this.bulk);
      const pull = 0.074 * speed + 0.10 * change - 0.27 * reversal;
      const bias = Math.tanh(0.52 * this.surface + 1.35 * (this.surface - this.bulk));
      this.strainRate += (1580 * (pull - this.strain) - 40 * this.strainRate) * dt;
      this.strain += this.strainRate * dt;
      this.leanRate += (1510 * (bias - this.lean) - 42 * this.leanRate) * dt;
      this.lean += this.leanRate * dt;
    }
    return true;
  }
}
