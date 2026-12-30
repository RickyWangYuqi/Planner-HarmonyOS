import { termImage } from './TermImage';

// 桌面日程卡片：三种规格共用一套数据，按尺寸递减信息量。
// 小卡（2*2）、中卡（2*4）、大卡（4*4）的日程列表都可滚动，条数不截断；大卡额外列出未来日程（可勾选完成）。
// 点按条目即勾选完成，条目保持用户原有排序，不会因完成而跳到末尾。
// 勾选与取消都走属性动画：√ 缩放淡入淡出、删除线渐显渐隐、文字颜色过渡；未来日程完成后淡出消失。
// 默认用不透明渐变遮住系统背板。毛玻璃模式只透出桌面模糊，不额外叠加滤镜。

// 卡片不可见时主题动画可能被冻结，返回源卡片后才续播。主题属性直接采用最终色，
// 保留勾选、删除线和未来条目淡出的操作反馈，不让返回桌面重放换色。

@Component
export struct WidgetFace {
  preview: boolean = false;
  transparentHost: boolean = false;
  @Prop cardTransparency: number = 15;
  @Prop cardTransparent: boolean = false;
  @Prop themeSystem: boolean = true;
  @Prop cardStyle: string = 'list';
  @Prop shortDate: string = '';
  @Prop summary: string = '';
  @Prop term: string = '';
  @Prop leadIndex: number = -1;
  @Prop otherIndices: number[] = [];
  @Prop cardSize: string = 'small';
  @Prop dateText: string = '';
  @Prop headline: string = '';
  @Prop doneText: string = '0 / 0';
  @Prop progress: number = 0;
  @Prop ids: string[] = [];
  @Prop texts: string[] = [];
  @Prop delays: string[] = [];
  @Prop metas: string[] = [];
  @Prop marks: string[] = [];
  @Prop futureCount: number = 0;
  @Prop @Watch('futureChanged') futureIds: string[] = [];
  @Prop futureMarks: string[] = [];
  @Prop retainCompletedFutureUntilDue: boolean = false;
  @Prop futureTexts: string[] = [];
  // 点击后先把该条淡出，再等卡片数据刷新把它移除：卡片内不依赖框架的移除转场也能看到消失过程。
  @State private removingFutureId: string = '';
  @Prop futureRanges: string[] = [];
  @Prop futureText: string = '';
  @Prop isDark: boolean = false;
  // 跟随系统主题时为 true：颜色改从 dark 资源目录解析，系统切换深浅色时由卡片渲染进程自动换色，
  // 不需要卡片提供方进程存活（onConfigurationUpdate 只在扩展存活时回调，进程退出后收不到）。
  @Prop preset: string = 'seasalt';
  @Prop cPanel: string = '#F2FFFFFF';
  // 空初值兼容升级前的卡片缓存：收到新渐变数据前保持原主题单色，不闪成默认配色。
  @Prop cGradientStart: string = '';
  @Prop cGradientMiddle: string = '';
  @Prop cGradientEnd: string = '';
  @Prop cText: string = '#1e2b45';
  @Prop cSoft: string = '#5d6f90';
  @Prop cFaint: string = '#97a6c2';
  @Prop cAccent: string = '#2e7cf6';
  @Prop cAccentSoft: string = '#dce9ff';
  @Prop cSuccess: string = '#1fa971';
  @Prop cBorder: string = '#dde6f2';

  // 跟随系统时按色板名取 dark 资源目录中的同名色；手动模式沿用推送的静态色值。
  // $r 需要编译期字面量，这里按色板与色位逐一分支。
  private sysColor(slot: string): ResourceColor {
    if (this.preset === 'forest') {
      switch (slot) {
        case 'panel': return $r('app.color.card_forest_panel');
        case 'gradient_start': return $r('app.color.card_forest_gradient_start');
        case 'gradient_middle': return $r('app.color.card_forest_gradient_middle');
        case 'gradient_end': return $r('app.color.card_forest_gradient_end');
        case 'text': return $r('app.color.card_forest_text');
        case 'soft': return $r('app.color.card_forest_soft');
        case 'faint': return $r('app.color.card_forest_faint');
        case 'accent': return $r('app.color.card_forest_accent');
        case 'success': return $r('app.color.card_forest_success');
        case 'border': return $r('app.color.card_forest_border');
        default: return $r('app.color.card_forest_accent_soft');
      }
    }
    if (this.preset === 'sunset') {
      switch (slot) {
        case 'panel': return $r('app.color.card_sunset_panel');
        case 'gradient_start': return $r('app.color.card_sunset_gradient_start');
        case 'gradient_middle': return $r('app.color.card_sunset_gradient_middle');
        case 'gradient_end': return $r('app.color.card_sunset_gradient_end');
        case 'text': return $r('app.color.card_sunset_text');
        case 'soft': return $r('app.color.card_sunset_soft');
        case 'faint': return $r('app.color.card_sunset_faint');
        case 'accent': return $r('app.color.card_sunset_accent');
        case 'success': return $r('app.color.card_sunset_success');
        case 'border': return $r('app.color.card_sunset_border');
        default: return $r('app.color.card_sunset_accent_soft');
      }
    }
    if (this.preset === 'ink') {
      switch (slot) {
        case 'panel': return $r('app.color.card_ink_panel');
        case 'gradient_start': return $r('app.color.card_ink_gradient_start');
        case 'gradient_middle': return $r('app.color.card_ink_gradient_middle');
        case 'gradient_end': return $r('app.color.card_ink_gradient_end');
        case 'text': return $r('app.color.card_ink_text');
        case 'soft': return $r('app.color.card_ink_soft');
        case 'faint': return $r('app.color.card_ink_faint');
        case 'accent': return $r('app.color.card_ink_accent');
        case 'success': return $r('app.color.card_ink_success');
        case 'border': return $r('app.color.card_ink_border');
        default: return $r('app.color.card_ink_accent_soft');
      }
    }
    switch (slot) {
      case 'panel': return $r('app.color.card_seasalt_panel');
      case 'gradient_start': return $r('app.color.card_seasalt_gradient_start');
      case 'gradient_middle': return $r('app.color.card_seasalt_gradient_middle');
      case 'gradient_end': return $r('app.color.card_seasalt_gradient_end');
      case 'text': return $r('app.color.card_seasalt_text');
      case 'soft': return $r('app.color.card_seasalt_soft');
      case 'faint': return $r('app.color.card_seasalt_faint');
      case 'accent': return $r('app.color.card_seasalt_accent');
      case 'success': return $r('app.color.card_seasalt_success');
      case 'border': return $r('app.color.card_seasalt_border');
      default: return $r('app.color.card_seasalt_accent_soft');
    }
  }

  // 实色卡用同色底贯穿两栏，只有透明面板保留透出壁纸的间隙。
  private splitGap(): number {
    return this.clearPanel() ? 6 : 0;
  }

  // 以立春、立夏、立秋、立冬为界，小寒和大寒仍属冬季。
  private seasonKey(): string {
    if (['立春', '雨水', '惊蛰', '春分', '清明', '谷雨'].includes(this.term)) return 'spring';
    if (['立夏', '小满', '芒种', '夏至', '小暑', '大暑'].includes(this.term)) return 'summer';
    if (['立秋', '处暑', '白露', '秋分', '寒露', '霜降'].includes(this.term)) return 'autumn';
    return 'winter';
  }

  private seasonColor(slot: string): ResourceColor {
    const season = this.seasonKey();
    if (season === 'spring') {
      if (slot === 'clear') return $r('app.color.season_spring_clear');
      if (slot === 'accent') return this.systemTheme() ? $r('app.color.season_spring_accent') : (this.isDark ? '#A4DC87' : '#326937');
      if (slot === 'ink') return this.systemTheme() ? $r('app.color.season_spring_ink') : (this.isDark ? '#EBFAE9' : '#193A28');
      if (slot === 'soft') return this.systemTheme() ? $r('app.color.season_spring_soft') : (this.isDark ? '#BAD1BF' : '#48654C');
      return this.systemTheme() ? $r('app.color.season_spring_surface') : (this.isDark ? '#172E25' : '#F1F9EC');
    }
    if (season === 'summer') {
      if (slot === 'clear') return $r('app.color.season_summer_clear');
      if (slot === 'accent') return this.systemTheme() ? $r('app.color.season_summer_accent') : (this.isDark ? '#5CE0D2' : '#006968');
      if (slot === 'ink') return this.systemTheme() ? $r('app.color.season_summer_ink') : (this.isDark ? '#E5FFFF' : '#12383D');
      if (slot === 'soft') return this.systemTheme() ? $r('app.color.season_summer_soft') : (this.isDark ? '#ABD3D6' : '#365F65');
      return this.systemTheme() ? $r('app.color.season_summer_surface') : (this.isDark ? '#0D3038' : '#E7FAF8');
    }
    if (season === 'autumn') {
      if (slot === 'clear') return $r('app.color.season_autumn_clear');
      if (slot === 'accent') return this.systemTheme() ? $r('app.color.season_autumn_accent') : (this.isDark ? '#FFB36B' : '#994213');
      if (slot === 'ink') return this.systemTheme() ? $r('app.color.season_autumn_ink') : (this.isDark ? '#FFF2DF' : '#402411');
      if (slot === 'soft') return this.systemTheme() ? $r('app.color.season_autumn_soft') : (this.isDark ? '#E5C4A4' : '#76502E');
      return this.systemTheme() ? $r('app.color.season_autumn_surface') : (this.isDark ? '#352419' : '#FFF5E7');
    }
    if (slot === 'clear') return $r('app.color.season_winter_clear');
    if (slot === 'accent') return this.systemTheme() ? $r('app.color.season_winter_accent') : (this.isDark ? '#9BC9FF' : '#2B5592');
    if (slot === 'ink') return this.systemTheme() ? $r('app.color.season_winter_ink') : (this.isDark ? '#EFF7FF' : '#192F50');
    if (slot === 'soft') return this.systemTheme() ? $r('app.color.season_winter_soft') : (this.isDark ? '#BED1EB' : '#456182');
    return this.systemTheme() ? $r('app.color.season_winter_surface') : (this.isDark ? '#18263F' : '#EFF6FF');
  }

  private dialColor(slot: string): ResourceColor {
    if (this.preset === 'forest') {
      if (slot === 'start') return '#155950';
      if (slot === 'end') return '#072F30';
      if (slot === 'ring') return '#FFE29D';
      if (this.clearPanel()) return $r('app.color.dial_forest_clear');
      return this.systemTheme() ? $r('app.color.dial_forest_surface') : (this.isDark ? '#112F2C' : '#F0FAF3');
    }
    if (this.preset === 'sunset') {
      if (slot === 'start') return '#984027';
      if (slot === 'end') return '#542334';
      if (slot === 'ring') return '#FFE099';
      if (this.clearPanel()) return $r('app.color.dial_sunset_clear');
      return this.systemTheme() ? $r('app.color.dial_sunset_surface') : (this.isDark ? '#352225' : '#FFF5EE');
    }
    if (this.preset === 'ink') {
      if (slot === 'start') return '#57478F';
      if (slot === 'end') return '#282345';
      if (slot === 'ring') return '#E0D2FF';
      if (this.clearPanel()) return $r('app.color.dial_ink_clear');
      return this.systemTheme() ? $r('app.color.dial_ink_surface') : (this.isDark ? '#242139' : '#F6F4FF');
    }
    if (slot === 'start') return '#215A93';
    if (slot === 'end') return '#102D54';
    if (slot === 'ring') return '#94E9FF';
    if (this.clearPanel()) return $r('app.color.dial_seasalt_clear');
    return this.systemTheme() ? $r('app.color.dial_seasalt_surface') : (this.isDark ? '#132840' : '#F1F8FF');
  }

  private text(): ResourceColor {
    if (this.highTransparency()) return '#FFFFFF';
    if (this.cardStyle === 'season' && !this.isGlass()) return this.seasonColor('ink');
    if (this.isGlass() || this.clearPanel()) return $r('app.color.card_glass_text');
    return this.systemTheme() ? this.sysColor('text') : this.cText;
  }

  private soft(): ResourceColor {
    if (this.highTransparency()) return '#FFFFFF';
    if (this.cardStyle === 'season' && !this.isGlass()) return this.seasonColor('soft');
    if (this.isGlass() || this.clearPanel()) return $r('app.color.card_glass_soft');
    return this.systemTheme() ? this.sysColor('soft') : this.cSoft;
  }

  private faint(): ResourceColor { return this.soft(); }

  private accent(): ResourceColor {
    if (this.cardStyle === 'season') return this.seasonColor('accent');
    return this.systemTheme() ? this.sysColor('accent') : this.cAccent;
  }

  private lineColor(): ResourceColor {
    if (this.isGlass() || this.clearPanel()) return $r('app.color.card_glass_line');
    return this.systemTheme() ? this.sysColor('border') : this.cBorder;
  }

  private futureChanged(): void {
    this.removingFutureId = '';
  }

  private rowHeight(): number {
    if (this.cardSize === 'small') {
      if (this.cardStyle === 'season') {
        if (this.leadIndex < 0) return 22;
        // 首项的延期提示多占一行，此时让列表完整露出两行，其余可滚动查看。
        if (this.delays[this.leadIndex]) return this.clearPanel() ? 26 : 29;
        return this.clearPanel() ? 21 : 23;
      }
      return this.clearPanel() ? 25 : 27;
    }
    return this.cardSize === 'large' ? 27 : (this.cardStyle === 'season' ? 21 : (this.cardStyle === 'list' ? 22 : 24));
  }

  private futureRowHeight(): number { return 25; }
  private checkSize(): number { return this.cardSize === 'small' ? 13 : 15; }
  private cellWidth(): number { return this.cardSize === 'small' ? 17 : 19; }

  private titleSize(): number {
    return this.cardSize === 'small' ? 12 : 13;
  }

  // 保持轨道和填充节点稳定，完成和撤销都从当前长度连续过渡。
  @Builder
  private bar(index: number) {
    Stack({ alignContent: Alignment.Start }) {
      Row().width('100%').height(3).borderRadius(2).backgroundColor(this.accent())
        .animation(undefined)
        .scale({ x: index < 0 ? this.progress / 100 : (this.marks[index] === '1' ? 1 : 0), y: 1, centerX: '0%' })
        .animation({ duration: 320, curve: Curve.EaseOut })
    }.width('100%').height(3).borderRadius(2).backgroundColor(this.lineColor()).clip(true)
  }

  // 动态文本按显示值复用，相同内容的卡片刷新不会重播入场。
  private textMotion(): TransitionEffect {
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: 3 }))
        .animation({ duration: 220, curve: Curve.EaseOut }),
      TransitionEffect.OPACITY.animation({ duration: 90, curve: Curve.EaseIn }));
  }

  // 勾选框与应用内同款：系统 checkmark 符号 + 成功色圆角方块。
  // 勾选/取消通过 √ 缩放淡入淡出反馈；底色与描边直接取最终色，避免返回时补播主题。
  // 这里只负责绘制，点击热区交给整行：16vp 的小方框在桌面手势环境下很难点中。
  @Builder
  private checkBox(index: number) {
    Stack() {
      SymbolGlyph($r('sys.symbol.checkmark'))
        .fontSize(this.checkSize() - 5)
        .fontColor([Color.White])
        .renderingStrategy(SymbolRenderingStrategy.SINGLE)
        .opacity(this.marks[index] === '1' ? 1 : 0)
        .scale({
          x: this.marks[index] === '1' ? 1 : 0.3,
          y: this.marks[index] === '1' ? 1 : 0.3
        })
        .animation({ duration: 170, curve: Curve.EaseOut })
    }
    .width(this.checkSize()).height(this.checkSize()).borderRadius(this.cardStyle === 'list' || this.cardStyle === 'season' ? 10 : 5)
    .backgroundColor(this.marks[index] === '1' ? this.accent() : (this.highTransparency() ? '#66152338' : '#00000000'))
    .border({
      width: this.marks[index] === '1' ? 0 : 1.5,
      color: this.marks[index] === '1' ? this.accent() : this.faint(),
      radius: this.cardStyle === 'list' || this.cardStyle === 'season' ? 10 : 5
    })
    .animation(undefined)
  }

  // 勾选格只负责占位与绘制，点击热区由整行承担（方框本身只有 16vp，桌面手感太差）。
  @Builder
  private checkCell(index: number) {
    Stack({ alignContent: Alignment.Start }) {
      this.checkBox(index)
    }
    .width(this.cellWidth())
    .height(this.rowHeight())
  }

  @Builder
  private taskRow(index: number) {
    Row({ space: 4 }) {
      this.checkCell(index)
      // 两层同文案叠放：未完成层正常色、完成层带删除线且为浅灰，靠透明度交叉淡入淡出。
      // 这样删除线只在已完成行出现，同时获得“线条渐显/渐隐”的过渡（decoration 类型本身不可动画）。
      Stack({ alignContent: Alignment.Start }) {
        ForEach([this.texts[index]], (label: string) => {
          Text(label).textShadow(this.readingShadow()).fontSize(this.titleSize()).lineHeight(this.rowHeight() - 2)
            .fontColor(this.text())
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
            .animation(undefined)
            .opacity(this.marks[index] === '1' ? 0 : 1)
            .animation({ duration: 200, curve: Curve.EaseOut })
            .transition(this.textMotion())
        }, (label: string) => label)
        ForEach([this.texts[index]], (label: string) => {
          Text(label).textShadow(this.readingShadow()).fontSize(this.titleSize()).lineHeight(this.rowHeight() - 2)
            .fontColor(this.faint())
            .decoration({ type: TextDecorationType.LineThrough, color: this.faint() })
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
            .animation(undefined)
            .opacity(this.marks[index] === '1' ? 1 : 0)
            .animation({ duration: 200, curve: Curve.EaseOut })
            .transition(this.textMotion())
        }, (label: string) => label)
      }
      .layoutWeight(1).height(this.rowHeight())
      if ((this.cardSize !== 'small' && this.metas[index]) || this.delays[index]) {
        ForEach([this.cardSize === 'small' ? this.delays[index] : this.metas[index]], (label: string) => {
          Text(label).textShadow(this.readingShadow()).fontSize(10).fontColor(this.soft()).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis }).constraintSize({ maxWidth: 78 })
            .transition(this.textMotion())
        }, (label: string) => label)
      }
    }.width('100%').height(this.rowHeight()).alignItems(VerticalAlign.Center)
    .accessibilityGroup(true).accessibilityText(this.todayActionLabel(index))
    .onClick(() => this.toggleTask(index))
  }

  @Builder
  private futureRow(index: number) {
    Row({ space: 6 }) {
      Stack() {
        SymbolGlyph($r('sys.symbol.checkmark')).fontSize(this.checkSize() - 5).fontColor([Color.White])
          .renderingStrategy(SymbolRenderingStrategy.SINGLE)
          .opacity(this.futureMarks[index] === '1' ? 1 : 0)
          .scale({ x: this.futureMarks[index] === '1' ? 1 : 0.3, y: this.futureMarks[index] === '1' ? 1 : 0.3 })
          .animation({ duration: 170, curve: Curve.EaseOut })
      }
      .width(this.checkSize()).height(this.checkSize()).borderRadius(this.cardStyle === 'list' || this.cardStyle === 'season' ? 10 : 5)
      .backgroundColor(this.futureMarks[index] === '1' ? this.accent() : (this.highTransparency() ? '#66152338' : '#00000000'))
      .border({ width: this.futureMarks[index] === '1' ? 0 : 1.5, color: this.faint(), radius: this.cardStyle === 'list' || this.cardStyle === 'season' ? 10 : 5 })
      .animation(undefined)
      Stack({ alignContent: Alignment.Start }) {
        ForEach([this.futureTexts[index]], (label: string) => {
          Text(label).textShadow(this.readingShadow()).fontSize(11).fontColor(this.soft()).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%').animation(undefined)
            .opacity(this.futureMarks[index] === '1' ? 0 : 1).animation({ duration: 200, curve: Curve.EaseOut })
            .transition(this.textMotion())
        }, (label: string) => label)
        ForEach([this.futureTexts[index]], (label: string) => {
          Text(label).textShadow(this.readingShadow()).fontSize(11).fontColor(this.faint()).maxLines(1)
            .decoration({ type: TextDecorationType.LineThrough, color: this.faint() })
            .textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%').animation(undefined)
            .opacity(this.futureMarks[index] === '1' ? 1 : 0).animation({ duration: 200, curve: Curve.EaseOut })
            .transition(this.textMotion())
        }, (label: string) => label)
      }.layoutWeight(1)
      ForEach([this.futureRanges[index]], (label: string) => {
        Text(label).textShadow(this.readingShadow()).fontSize(10).fontColor(this.faint()).maxLines(1)
          .constraintSize({ maxWidth: 120 })
          .transition(this.textMotion())
      }, (label: string) => label)
    }
    .width('100%').height(this.futureRowHeight()).alignItems(VerticalAlign.Center)
    .opacity(this.removingFutureId === this.futureIds[index] ? 0 : 1)
    .translate({ x: this.removingFutureId === this.futureIds[index] ? -16 : 0 })
    .animation({ duration: 180, curve: Curve.EaseIn })
    .accessibilityGroup(true).accessibilityText(this.futureActionLabel(index))
    .onClick(() => {
      if (this.preview || index < 0 || index >= this.futureIds.length) return;
      const id: string = this.futureIds[index];
      if (!id) return;
      if (!this.retainCompletedFutureUntilDue) this.removingFutureId = id;
      postCardAction(this, {
        action: 'message',
        params: { action: 'completeFuture', id: id, expectedMark: this.futureMarks[index],
          expectedRetention: this.retainCompletedFutureUntilDue ? '1' : '0' }
      });
    })
  }

  private isGlass(): boolean { return !this.transparentHost; }

  private clearPanel(): boolean { return this.transparentHost && this.cardTransparent; }

  private systemTheme(): boolean { return this.clearPanel() || this.isGlass() || this.themeSystem; }

  // 只淡化背板，正文、图案和交互控件保持完整的不透明度。
  private paperOpacity(): number {
    return this.clearPanel() ? 1 - Math.min(100, Math.max(10, this.cardTransparency)) / 100 : 1;
  }

  private highTransparency(): boolean {
    return this.clearPanel() && this.cardTransparency >= 55;
  }

  private readingShadow(): ShadowOptions {
    if (!this.clearPanel()) return { radius: 0, color: Color.Transparent };
    return { radius: this.highTransparency() ? 6 : 3, offsetY: 1,
      color: this.highTransparency() ? '#FF000000' : $r('app.color.card_reading_shadow') };
  }

  private paper(): ResourceColor {
    if (this.isGlass()) return Color.Transparent;
    if (this.cardStyle === 'season') return this.seasonColor(this.clearPanel() ? 'clear' : 'surface');
    if (this.cardStyle === 'dial') return this.dialColor('surface');
    if (this.clearPanel()) return $r('app.color.list_clear');
    return this.systemTheme() ? this.sysColor('gradient_start') : (this.cGradientStart || this.cPanel);
  }

  private meterSize(): number {
    return this.cardSize === 'small' ? 38 : (this.cardSize === 'large' ? 66 : 78);
  }

  private openApp(): void {
    if (this.preview) return;
    postCardAction(this, { action: 'router', abilityName: 'EntryAbility', params: { from: 'widget' } });
  }

  private openAdd(): void {
    if (this.preview) return;
    postCardAction(this, {
      action: 'router', abilityName: 'EntryAbility', params: { from: 'widget', widgetAdd: 'today' }
    });
  }

  @Builder
  private addButton() {
    Stack() {
      Text('+').textShadow(this.readingShadow()).fontSize(20).fontWeight(FontWeight.Medium).fontColor(Color.White).lineHeight(23)
        .transition(this.textMotion())
    }.width(24).height(24).borderRadius(12)
      .backgroundColor(this.cardStyle === 'dial' ? this.dialColor('start') : this.accent())
      .accessibilityText('添加日程').onClick(() => this.openAdd())
  }

  @Builder
  private addEmpty() {
    Column({ space: 5 }) {
      ForEach([this.headline], (label: string) => {
        Text(label).textShadow(this.readingShadow()).fontSize(12).fontColor(this.soft()).maxLines(1)
          .transition(this.textMotion())
      }, (label: string) => label)
      Text('＋ 添加日程').textShadow(this.readingShadow()).fontSize(12).fontWeight(FontWeight.Medium).fontColor(Color.White)
        .padding({ left: 12, right: 12, top: 6, bottom: 6 }).borderRadius(16)
        .backgroundColor(this.accent()).onClick(() => this.openAdd())
        .transition(this.textMotion())
    }.width('100%').height(this.cardSize === 'large' ? 78 : 60).justifyContent(FlexAlign.Center)
  }

  // 三种新布局共用原卡片行、完成动画和写回协议，大卡继续显示可滚动的未来日程。
  @Builder
  private agenda() {
    List({ space: 1 }) {
      if (this.texts.length === 0) {
        ListItem() {
          this.addEmpty()
        }
      } else if (this.cardStyle === 'season') {
        ForEach(this.otherIndices, (idx: number) => {
          ListItem() {
            this.taskRow(idx)
          }
        }, (idx: number) => 's-' + idx.toString() + '-' + this.ids[idx])
        if (this.texts.length === 1 && this.leadIndex >= 0) {
          ListItem() {
            Text('＋ 添加日程').textShadow(this.readingShadow()).fontSize(12).fontColor(this.soft()).height(28).onClick(() => this.openAdd())
              .transition(this.textMotion())
          }
        }
      } else {
        ForEach(this.texts, (text: string, index: number) => {
          ListItem() {
            this.taskRow(index)
          }
        }, (text: string, index: number) => index.toString() + ':' + this.ids[index])
      }
      if (this.cardSize === 'large' && this.futureCount > 0) {
        ListItem() {
          Column({ space: 6 }) {
            Divider().color(this.lineColor())
            Row() {
              Text('未来日程').textShadow(this.readingShadow()).fontSize(12).fontWeight(FontWeight.Bold).fontColor(this.text())
                .transition(this.textMotion())
              Blank()
              ForEach([this.futureCount.toString() + ' 项'], (label: string) => {
                Text(label).textShadow(this.readingShadow()).fontSize(11).fontColor(this.soft())
                  .transition(this.textMotion())
              }, (label: string) => label)
            }.width('100%')
          }.width('100%').padding({ top: 6, bottom: 2 })
        }
        ForEach(this.futureTexts, (text: string, index: number) => {
          ListItem() {
            this.futureRow(index)
          }
        }, (text: string, index: number) => 'f-' + index.toString() + ':' + this.futureIds[index])
      }
    }.width('100%').layoutWeight(1).scrollBar(BarState.Off)
  }

  @Builder
  private checklist() {
    Column({ space: 5 }) {
      Row({ space: 7 }) {
        if (this.cardSize !== 'small') {
          Image($r('app.media.calendar')).width(16).height(16).fillColor(this.accent())
        }
        ForEach([this.cardSize === 'small' ? this.shortDate : this.dateText], (label: string) => {
          Text(label).textShadow(this.readingShadow())
            .fontSize(this.cardSize === 'small' ? 14 : 16).fontWeight(FontWeight.Bold)
            .fontColor(this.isGlass() || this.highTransparency() ? this.text() : this.accent()).maxLines(1).layoutWeight(1)
            .transition(this.textMotion())
        }, (label: string) => label)
        ForEach([this.doneText], (label: string) => {
          Text(label).textShadow(this.readingShadow()).fontColor(this.soft()).fontSize(12).maxLines(1)
            .transition(this.textMotion())
        }, (label: string) => label)
        if (this.cardSize !== 'small' && this.texts.length > 0) {
          this.addButton()
        }
      }.width('100%')
      if (this.cardSize !== 'medium') {
        Row() {
          ForEach([this.summary], (label: string) => {
            Text(label).textShadow(this.readingShadow()).fontSize(12).fontWeight(FontWeight.Medium).fontColor(this.text())
              .transition(this.textMotion())
          }, (label: string) => label)
          Blank()
          ForEach([this.cardSize === 'large' ? this.futureText : this.dateText.slice(-2)], (label: string) => {
            Text(label).textShadow(this.readingShadow())
              .fontSize(11).fontColor(this.soft())
              .transition(this.textMotion())
          }, (label: string) => label)
        }.width('100%')
      }
      if (this.marks.length > 0 && this.marks.length <= 20) {
        Row({ space: 3 }) {
          ForEach(this.ids, (id: string, index: number) => {
            Stack() {
              this.bar(index)
            }.layoutWeight(1)
          }, (id: string, index: number) => index.toString() + ':' + id)
        }.width('100%')
      } else {
        this.bar(-1)
      }
      this.agenda()
    }.width('100%').height('100%').padding(this.cardSize === 'small' ? 10 : 12)
      .borderRadius(this.clearPanel() ? 22 : 0)
        .onClick(() => this.openApp())
  }

  @Builder
  private dial() {
    Stack() {
      // 为每根刻度单独描边，避免 Progress 的矩形投影遮住壁纸。
      if (this.highTransparency()) {
        Progress({ value: this.progress, total: 100, type: ProgressType.ScaleRing })
          .width(this.meterSize()).height(this.meterSize())
          .color('#E6101829').backgroundColor('#D9FFFFFF')
          .style({ strokeWidth: this.cardSize === 'small' ? 5 : 8, scaleCount: 40, scaleWidth: 3 })
      }
      Progress({ value: this.progress, total: 100, type: ProgressType.ScaleRing })
        .width(this.meterSize()).height(this.meterSize())
        .color(this.highTransparency() ? '#FFFFFF' : this.dialColor('ring'))
        .backgroundColor(this.highTransparency() ? '#BB35435B' : '#47FFFFFF')
        .style({ strokeWidth: this.cardSize === 'small' ? 4 : 7, scaleCount: 40, scaleWidth: 2 })
      Column() {
        ForEach([this.progress.toString() + '%'], (label: string) => {
          Text(label).textShadow(this.readingShadow()).fontSize(this.cardSize === 'small' ? 10 : 17)
            .fontColor('#F8FBFF').fontWeight(FontWeight.Bold)
            .transition(this.textMotion())
        }, (label: string) => label)
        if (this.cardSize !== 'small') {
          Text('已完成').textShadow(this.readingShadow()).fontSize(10).fontColor('#F8FBFF')
            .transition(this.textMotion())
        }
      }
    }.width(this.meterSize()).height(this.meterSize())
  }

  @Builder
  private dialBackdrop() {
    Row().width('100%').height('100%')
      .linearGradient({ angle: 145, colors: [[this.dialColor('start'), 0], [this.dialColor('end'), 1]] })
      .opacity(this.paperOpacity())
  }

  @Builder
  private paperBackdrop(radius: number) {
    Row().width('100%').height('100%').backgroundColor(this.paper())
      .borderRadius(this.clearPanel() ? radius : 0).opacity(this.paperOpacity())
  }

  @Builder
  private splitLayout() {
    if (this.cardSize === 'medium') {
      Row({ space: this.splitGap() }) {
        Stack() {
          this.dialBackdrop()
          Column() {
            ForEach([this.dateText], (label: string) => {
              Text(label).textShadow(this.readingShadow()).fontSize(11).fontColor('#F8FBFF').fontWeight(FontWeight.Bold).maxLines(1)
                .transition(this.textMotion())
            }, (label: string) => label)
            this.dial()
            ForEach([this.futureText], (label: string) => {
              Text(label).textShadow(this.readingShadow()).fontSize(11).fontColor('#F8FBFF').maxLines(1)
                .transition(this.textMotion())
            }, (label: string) => label)
          }.width('100%').height('100%').justifyContent(FlexAlign.SpaceBetween).padding({ top: 12, bottom: 12 })
        }.width('31%').height('100%').borderRadius(this.clearPanel() ? 19 : 0).clip(true)
            .onClick(() => this.openApp())
        Stack() {
          this.paperBackdrop(19)
          Column({ space: 4 }) {
            Row() {
              ForEach([this.summary], (label: string) => {
                Text(label).textShadow(this.readingShadow()).fontSize(15).fontWeight(FontWeight.Bold).fontColor(this.text()).layoutWeight(1)
                  .transition(this.textMotion())
              }, (label: string) => label)
              ForEach([this.doneText], (label: string) => {
                Text(label).textShadow(this.readingShadow()).fontSize(12).fontColor(this.soft())
                  .transition(this.textMotion())
              }, (label: string) => label)
            }.width('100%')
            this.agenda()
          }.width('100%').height('100%').padding(12)
        }.layoutWeight(1).height('100%')
          .onClick(() => this.openApp())
      }.width('100%').height('100%')
    } else {
      Column({ space: this.splitGap() }) {
        Stack() {
          this.dialBackdrop()
          Row({ space: 6 }) {
            if (this.cardSize === 'large') {
              this.dial()
            }
            Column({ space: 3 }) {
              ForEach([this.cardSize === 'small' ? this.shortDate : this.dateText], (label: string) => {
                Text(label).textShadow(this.readingShadow()).fontSize(this.cardSize === 'small' ? 12 : 16)
                  .fontWeight(FontWeight.Bold).fontColor('#F8FBFF').maxLines(1)
                  .transition(this.textMotion())
              }, (label: string) => label)
              ForEach(['已完成 ' + this.doneText], (label: string) => {
                Text(label).textShadow(this.readingShadow()).fontSize(11).fontColor('#F8FBFF').maxLines(1)
                  .transition(this.textMotion())
              }, (label: string) => label)
            }.layoutWeight(1).alignItems(HorizontalAlign.Start)
            if (this.cardSize === 'small') {
              this.dial()
            } else if (this.texts.length > 0) {
              this.addButton()
            }
          }.width('100%').height('100%').padding({ left: 12, right: 12 })
        }.width('100%').height(this.cardSize === 'small' ? 50 : 82).borderRadius(this.clearPanel() ? 17 : 0).clip(true)
            .onClick(() => this.openApp())
        Stack() {
          this.paperBackdrop(17)
          Column() {
            this.agenda()
          }.width('100%').height('100%').padding(this.cardSize === 'small' ? 9 : 14)
        }.layoutWeight(1).width('100%')
            .onClick(() => this.openApp())
      }.width('100%').height('100%')
    }
  }

  @Builder
  private seasonal() {
    Column({ space: 4 }) {
      Stack({ alignContent: Alignment.TopEnd }) {
        Image(termImage(this.term)).width(this.cardSize === 'small' ? 46 : 76)
          .height(this.cardSize === 'small' ? 36 : 57).objectFit(ImageFit.Contain)
        Column({ space: 3 }) {
          Row({ space: 7 }) {
            ForEach([this.term], (label: string) => {
              Text(label).textShadow(this.readingShadow()).fontSize(this.cardSize === 'small' ? 12 : 14)
                .fontColor(this.isGlass() || this.highTransparency() ? this.text() : this.accent()).fontWeight(FontWeight.Bold)
                .transition(this.textMotion())
            }, (label: string) => label)
            ForEach([this.cardSize === 'small' ? this.shortDate : this.dateText], (label: string) => {
              Text(label).textShadow(this.readingShadow())
                .fontSize(this.cardSize === 'small' ? 10 : 11).fontColor(this.soft()).maxLines(1)
                .transition(this.textMotion())
            }, (label: string) => label)
            if (this.cardSize !== 'small') {
              ForEach([this.doneText], (label: string) => {
                Text(label).textShadow(this.readingShadow()).fontSize(11).fontColor(this.soft()).maxLines(1)
                  .transition(this.textMotion())
              }, (label: string) => label)
            }
          }.width('100%')
          if (this.cardSize === 'small') {
            ForEach(['已完成 ' + this.doneText], (label: string) => {
              Text(label).textShadow(this.readingShadow()).fontSize(11).fontColor(this.soft()).maxLines(1)
                .transition(this.textMotion())
            }, (label: string) => label)
          }
          if (this.leadIndex >= 0) {
            Row({ space: 6 }) {
              this.checkBox(this.leadIndex)
              ForEach([this.texts[this.leadIndex]], (label: string) => {
                Text(label).textShadow(this.readingShadow()).fontSize(this.cardSize === 'small' ? 15 : 19)
                  .fontWeight(FontWeight.Bold).fontColor(this.text()).maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
                  .transition(this.textMotion())
              }, (label: string) => label)
            }.width('100%').height(this.cardSize === 'small' ? 22 : 26)
              .accessibilityGroup(true).accessibilityText(this.todayActionLabel(this.leadIndex))
              .onClick(() => this.toggleTask(this.leadIndex))
            if (this.cardSize !== 'small' && this.metas[this.leadIndex]) {
              ForEach([this.metas[this.leadIndex]], (label: string) => {
                Text(label).textShadow(this.readingShadow()).fontSize(10).lineHeight(11).fontColor(this.soft()).maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .transition(this.textMotion())
              }, (label: string) => label)
            } else if (this.cardSize === 'small' && this.delays[this.leadIndex]) {
              ForEach([this.delays[this.leadIndex]], (label: string) => {
                Text(label).textShadow(this.readingShadow()).fontSize(10).fontColor(this.soft()).maxLines(1)
                  .transition(this.textMotion())
              }, (label: string) => label)
            }
          } else if (this.texts.length > 0 && this.cardSize !== 'small') {
            ForEach([this.summary], (label: string) => {
              Text(label).textShadow(this.readingShadow()).fontSize(17).fontWeight(FontWeight.Bold).fontColor(this.text())
                .transition(this.textMotion())
            }, (label: string) => label)
          }
        }.alignItems(HorizontalAlign.Start).width('100%')
          .padding({ right: this.cardSize === 'small' ? 0 : 76 })
      }.width('100%')
      Divider().color(this.lineColor())
      this.agenda()
    }.width('100%').height('100%').padding({ left: 12, right: 12, top: 9, bottom: 7 })
      .borderRadius(this.clearPanel() ? 22 : 0)
        .onClick(() => this.openApp())
  }

  private todayActionLabel(index: number): string {
    return (this.marks[index] === '1' ? '取消完成，' : '标记为完成，') + this.texts[index] +
      (this.metas[index] ? '，' + this.metas[index] : '');
  }

  private futureActionLabel(index: number): string {
    const done = this.futureMarks[index] === '1';
    const label = this.retainCompletedFutureUntilDue ? (done ? '取消完成' : '标记为完成') :
      (done ? '归入历史' : '完成并归入历史');
    return label + '，' + this.futureTexts[index] + '，' + this.futureRanges[index];
  }

  private toggleTask(index: number): void {
    if (this.preview || index < 0 || index >= this.ids.length) return;
    const id: string = this.ids[index];
    if (!id) return;
    postCardAction(this, { action: 'message', params: { action: 'toggle', id: id, expectedMark: this.marks[index] } });
  }

  build() {
    Stack() {
      if (this.cardStyle !== 'dial') {
        this.paperBackdrop(22)
      }
      if (this.cardStyle === 'dial') {
        this.splitLayout()
      } else if (this.cardStyle === 'season') {
        this.seasonal()
      } else {
        this.checklist()
      }
    }.width('100%').height('100%').padding(this.clearPanel() ? 3 : 0)
      .backgroundColor(this.cardStyle === 'dial' && !this.clearPanel() ? this.paper() : Color.Transparent)
      .animation(undefined)
  }
}
