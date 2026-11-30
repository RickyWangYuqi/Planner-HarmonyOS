import { HdsNavigation, HdsNavigationTitleMode, HdsNavigationTitleBarStyle, ScrollEffectType, hdsMaterial } from '@kit.UIDesignKit';
import { Palette } from '../theme/Theme';
import { Materials } from '../theme/Appearance';

// 留白以getter传递，使正文布局读取真实State而不是Builder首次调用的数值快照。
// 半模态共用的下穿标题区域。正文仍由原页面持有 Scroller，底部操作区放在本组件外。
@Component
export struct SheetScrollFrame {
  @Prop palette: Palette = new Palette();
  @Prop fadeTail: number = 24;
  @Prop viewportId: string = '';
  @State private headerHeight: number = 80;
  @BuilderParam header: () => void = this.emptyHeader;
  @BuilderParam content: (topInset: () => number) => void = this.emptyContent;

  @Builder private emptyHeader() {}
  @Builder private emptyContent(_topInset: () => number) {}

  private headerTint(alpha: string): string {
    // 透明端保留相同RGB，避免浅色渐变末端插值出灰黑色。
    return '#' + alpha + (Materials.mode(this.palette) === ThemeColorMode.DARK ? '000000' : 'FFFFFF');
  }

  private headerStyle(): HdsNavigationTitleBarStyle {
    return { backgroundStyle: { backgroundColor: Color.Transparent,
      maskExtraHeight: Math.max(this.fadeTail, this.headerHeight - 56 + this.fadeTail) },
      contentStyle: { titleStyle: { mainTitleColor: this.palette.text } } };
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      HdsNavigation() {
        Column() { this.content(() => this.headerHeight + this.fadeTail) }.width('100%').height('100%')
      }.width('100%').height('100%').backgroundColor(Color.Transparent)
        .mode(NavigationMode.Stack).hideBackButton(true).hideToolBar(true)
        .titleBar({
          // 半模态已经由系统避让安全区，不再加一份状态栏高度。
          avoidLayoutSafeArea: false, enableComponentSafeArea: false,
          style: {
            systemMaterialEffect: { materialType: hdsMaterial.MaterialType.ADAPTIVE, materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
            scrollEffectOpts: { enableScrollEffect: false, scrollEffectType: ScrollEffectType.GRADIENT_BLUR },
            originalStyle: this.headerStyle(), scrollEffectStyle: this.headerStyle()
          }, content: { title: { mainTitle: '' } }
        }).withTheme({ enableThemeColorMode: true }).titleMode(HdsNavigationTitleMode.MINI)
      // 仅半模态标题使用轻色可读性叠层，位于原生模糊之上、文字和按钮之下。
      Column() {}.width('100%').height(this.headerHeight + this.fadeTail)
        .linearGradient({ direction: GradientDirection.Bottom,
          colors: [[this.headerTint('80'), 0], [this.headerTint('38'), 0.55], [this.headerTint('00'), 1]] })
        .hitTestBehavior(HitTestMode.None).accessibilityLevel('no-hide-descendants')
      Column() { this.header() }.id(this.viewportId + '-header').width('100%').clip(false)
        // 仅拦截标题范围，按钮继续接收触摸；不让被遮住的正文误响应。
        .hitTestBehavior(HitTestMode.Default)
        .onAreaChange((_old: Area, area: Area) => {
          const height = Number(area.height);
          if (Number.isFinite(height) && height > 0 && Math.abs(height - this.headerHeight) > 0.5) this.headerHeight = height;
        })
    }.width('100%').height('100%').clip(true)
  }
}
