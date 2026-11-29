import { Palette } from '../theme/Theme';
import { Motion, PlanerControlModifier } from '../theme/Appearance';
import { MaterialButtonScope } from './MaterialButtonScope';

// 标题行上的固定尺寸文字按钮（如“清空历史”）。
// 材质仍由 MaterialButtonScope 的标题作用域承载，避免各页面各写一套按钮与降级方式。
@Component
export struct MaterialTextButton {
  @Prop title: string = '';
  @Prop palette: Palette = new Palette();
  @Prop danger: boolean = false;
  @Prop buttonWidth: number = 88;
  @Prop buttonHeight: number = 44;
  @Prop fontSize: number = 13;
  @State private pressed: boolean = false;
  onTap: () => void = (): void => {};

  private updatePressed(value: boolean): void {
    if (this.pressed === value) return;
    this.getUIContext().animateTo(Motion.quick(), (): void => { this.pressed = value; });
  }

  @Builder
  private buttonContent() {
    Button(this.title, { type: ButtonType.Normal, stateEffect: false })
      .width('100%').height(this.buttonHeight).padding(0).fontSize(this.fontSize).fontWeight(FontWeight.Medium)
      .fontColor(this.danger ? this.palette.danger : this.palette.text).borderRadius(12)
      .attributeModifier(new PlanerControlModifier(this.palette, false, this.danger))
      .scale({ x: this.pressed ? 0.97 : 1, y: this.pressed ? 0.97 : 1 })
      .onTouch((event: TouchEvent): void => {
        if (event.type === TouchType.Down) this.updatePressed(true);
        else if (event.type === TouchType.Up || event.type === TouchType.Cancel) this.updatePressed(false);
      })
      .onDisAppear((): void => { this.pressed = false; })
      .onClick((): void => { this.pressed = false; this.onTap(); })
  }

  build() {
    MaterialButtonScope({ palette: this.palette, controlHeight: this.buttonHeight, content: () => {
      this.buttonContent()
    } }).width(this.buttonWidth).height(this.buttonHeight)
  }
}
