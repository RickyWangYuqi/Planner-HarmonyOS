// Scroll 页面标题的跟手缩放与原生回弹；每个页面持有独立实例。
@Observed
export class ScrollHeaderMotion {
  offset: number = 0;
  overscroll: number = 0;
  minimumScale: number = 1;
  private minimumArmed: boolean = true;
  private minimumActive: boolean = false;
  private minimumVersion: number = 0;
  private minimumContext?: UIContext;
  private userScroll: boolean = false;
  private viewport: number = 0;
  private content: number = 0;
  private position: number = 0;
  private feedbackActive: boolean = false;
  private touching: boolean = false;

  setViewport(height: number): void {
    this.viewport = Math.max(0, height);
    this.sample(this.position);
  }

  setContent(height: number): void {
    this.content = Math.max(0, height);
    this.sample(this.position);
  }

  source(source: ScrollSource): void {
    this.userScroll = source === ScrollSource.DRAG || source === ScrollSource.FLING;
    if (source === ScrollSource.DRAG || source === ScrollSource.FLING) this.feedbackActive = true;
    else if (source !== ScrollSource.EDGE_EFFECT) this.resetFeedback();
  }

  touch(type: TouchType): void {
    if (type === TouchType.Down) { this.cancelMinimum(); this.touching = true; this.feedbackActive = true; }
    else if (type === TouchType.Up) this.touching = false;
    else if (type === TouchType.Cancel) { this.touching = false; this.resetFeedback(); }
  }

  read(scroller: Scroller, uiContext?: UIContext, settle?: AnimateParam): void {
    const previous = this.offset;
    try {
      this.sample(scroller.currentOffset().yOffset);
      // 仅真实用户滚动跨过最小字号时触发；布局测量、程序定位和历史页不传动画上下文。
      const allowed = this.userScroll && this.viewport > 0 && this.content - this.viewport >= 60 && this.overscroll === 0;
      this.minimumAt(previous, this.offset, allowed ? uiContext : undefined, settle, this.content - this.viewport - this.offset);
    } catch (error) { this.resetFeedback(); }
  }

  // 普通Scroll与首页自行分配的标题收放共用端点反馈；不把首页伪装成Scroll视口。
  minimumAt(previous: number, current: number, uiContext?: UIContext, settle?: AnimateParam, remaining: number = Infinity): void {
    if (current < 60) this.cancelMinimum();
    if (previous <= 48 || current <= 48) this.minimumArmed = true;
    // 最小字号与底边之间至少留出一个标题行的距离，短页将回弹留给物理底边。
    if (remaining >= 56 && uiContext && settle && this.minimumArmed && previous < 60 && current >= 60) this.playMinimum(uiContext, settle);
  }

  private playMinimum(uiContext: UIContext, settle: AnimateParam): void {
    this.minimumArmed = false;
    this.minimumActive = true;
    this.minimumContext = uiContext;
    const version = ++this.minimumVersion;
    // 独立外层先轻压4%，再用欠阻尼弹簧归位；不改变逐帧跟手的基础字号。
    uiContext.animateTo({ duration: 70, curve: Curve.EaseOut, onFinish: () => {
      if (!this.minimumActive || version !== this.minimumVersion) return;
      const animation: AnimateParam = { curve: settle.curve, onFinish: () => {
        if (version === this.minimumVersion) this.minimumActive = false;
      } };
      uiContext.animateTo(animation, () => { this.minimumScale = 1; });
    } }, () => { this.minimumScale = 0.96; });
  }

  private cancelMinimum(): void {
    if (!this.minimumActive) return;
    this.minimumVersion++;
    this.minimumActive = false;
    if (this.minimumContext) this.minimumContext.animateTo({ duration: 0 }, () => { this.minimumScale = 1; });
    else this.minimumScale = 1;
  }

  sample(position: number): void {
    if (!Number.isFinite(position)) { this.resetFeedback(); return; }
    this.position = position;
    const valid = this.viewport > 0 && this.content > 0;
    const end = Math.max(0, this.content - this.viewport);
    this.offset = valid ? Math.max(0, Math.min(end, position)) : Math.max(0, position);
    if (this.offset < 60) this.cancelMinimum();
    // 留出重新触发距离，防止在60vp附近轻微抖动时连续弹跳。
    if (this.offset <= 48) this.minimumArmed = true;
    this.overscroll = !valid || !this.feedbackActive ? 0 :
      (position < 0 ? -position : -Math.max(0, position - end));
  }

  titleScale(fontSize: number = 24): number {
    // 前60vp逐步从原字号缩到17fp；只改变渲染比例，不逐帧重排字号。
    const progress = Math.min(1, this.offset / 60);
    return (1 - (fontSize - 17) / fontSize * progress) * this.bounceScale();
  }

  bounceScale(): number {
    return 1 + Math.max(-72, Math.min(72, this.overscroll)) / 900;
  }

  translateY(): number {
    return 12 * this.overscroll / (60 + Math.abs(this.overscroll));
  }

  stop(): void {
    if (!this.touching) this.resetFeedback(false);
  }

  resetFeedback(cancelMinimum: boolean = true): void {
    if (cancelMinimum) this.cancelMinimum();
    this.userScroll = false;
    this.feedbackActive = false;
    this.overscroll = 0;
  }

  disappear(): void {
    this.touching = false;
    this.resetFeedback();
    this.minimumContext = undefined;
  }
}
