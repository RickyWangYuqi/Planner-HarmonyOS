import { uiMaterial } from '@kit.ArkUI';
import { deviceInfo } from '@kit.BasicServicesKit';
import { Palette } from '../theme/Theme';
import { Materials } from '../theme/Appearance';

// 原生 TitleBar 另有内部裁切，单独关闭 Navigation.clip 不足以容纳材质形变。
// 仅扩大透明绘制宿主；外部占位、真实按钮及触摸区域仍保持调用方给出的尺寸。
const MATERIAL_DRAW_OVERFLOW: number = 20;

@Component
export struct MaterialButtonScope {
  @BuilderParam content: () => void;
  @Prop palette: Palette = new Palette();
  @Prop controlHeight: number = 44;
  @Prop radius: number = 12;
  // 只转交调用方原有的扩展热区；透明绘制余量本身不参与点击。
  @Prop touchExpansion: number = 0;

  private contentRegion(): Rectangle {
    return { x: -this.touchExpansion, y: -this.touchExpansion,
      width: 'calc(100% + ' + (2 * this.touchExpansion) + 'vp)',
      height: this.controlHeight + 2 * this.touchExpansion };
  }

  private titleOptions(): NavigationTitleOptions {
    const options: NavigationTitleOptions = {
      backgroundColor: Color.Transparent, backgroundBlurStyle: BlurStyle.NONE
    };
    if (deviceInfo.apiAvailable('26.0.0')) options.systemMaterial = uiMaterial.Material.empty;
    return options;
  }

  @Builder private titleContent() {
    Stack({ alignContent: Alignment.Center }) {
      Row() { this.content() }
        .width('calc(100% - ' + (2 * MATERIAL_DRAW_OVERFLOW) + 'vp)').height(this.controlHeight)
        .backgroundColor(Color.Transparent).clip(false).responseRegion(this.contentRegion())
    }.width('100%').height(this.controlHeight + 2 * MATERIAL_DRAW_OVERFLOW)
      .backgroundColor(Color.Transparent).clip(false)
  }

  build() {
    if (Materials.supported()) {
      WithTheme({ colorMode: Materials.mode(this.palette) }) {
        Stack({ alignContent: Alignment.TopStart }) {
          Navigation() {}
            .title({ builder: () => { this.titleContent(); }, height: this.controlHeight + 2 * MATERIAL_DRAW_OVERFLOW }, this.titleOptions())
            .titleMode(NavigationTitleMode.Mini).hideBackButton(true).hideToolBar(true)
            .mode(NavigationMode.Stack)
            .width('calc(100% + ' + (2 * MATERIAL_DRAW_OVERFLOW) + 'vp)')
            .height(this.controlHeight + 2 * MATERIAL_DRAW_OVERFLOW)
            .position({ x: -MATERIAL_DRAW_OVERFLOW, y: -MATERIAL_DRAW_OVERFLOW })
            .backgroundColor(Color.Transparent).borderRadius(this.radius + MATERIAL_DRAW_OVERFLOW).clip(true)
            .responseRegion({ x: MATERIAL_DRAW_OVERFLOW - this.touchExpansion, y: MATERIAL_DRAW_OVERFLOW - this.touchExpansion,
              width: 'calc(100% - ' + (2 * (MATERIAL_DRAW_OVERFLOW - this.touchExpansion)) + 'vp)',
              height: this.controlHeight + 2 * this.touchExpansion })
            // 不继承键盘安全区，否则表单上抬时按钮可能留在键盘后面。
            .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
            .accessibilityLevel('no')
        }.width('100%').height(this.controlHeight).backgroundColor(Color.Transparent).clip(false)
          .responseRegion(this.contentRegion())
      }
    } else {
      this.content()
    }
  }
}
