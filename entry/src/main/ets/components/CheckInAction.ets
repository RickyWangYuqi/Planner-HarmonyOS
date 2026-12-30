import { Palette } from '../theme/Theme';
import { Materials, Motion } from '../theme/Appearance';
import { PlanerIcon } from './PlanerIcon';
import { ToggleGuard } from './ToggleGuard';

// 状态色在详情、月历和图例中保持一致，漏打可补，红色留给失败和结束计划。
export class CheckInInk {
  static missed(palette: Palette): string {
    return Materials.mode(palette) === ThemeColorMode.DARK ? '#F1B769' : '#98560A';
  }

  static completed(palette: Palette): string {
    return Materials.mode(palette) === ThemeColorMode.DARK ? '#72D7B2' : '#15755D';
  }
}

// 同一个位置从“打卡”变成“撤销”时共用防连点保护；按次数计划允许连续记录。
@Component
export struct CheckInAction {
  @Prop palette: Palette = new Palette();
  @Prop buttonId: string = '';
  @Prop label: string = '';
  @Prop icon: string = '';
  @Prop quiet: boolean = false;
  @Prop available: boolean = true;
  @Prop repeatable: boolean = false;
  @Prop dateKey: string = '';
  @State private pressed: boolean = false;
  guard: ToggleGuard = new ToggleGuard();
  onTap: () => void = () => {};

  private ink(): ResourceColor {
    if (this.quiet) return this.palette.textSoft;
    return Materials.mode(this.palette) === ThemeColorMode.DARK ? this.palette.bg : Color.White;
  }

  build() {
    Button({ type: ButtonType.Normal, stateEffect: false }) {
      Row({ space: 5 }) {
        if (this.icon) {
          PlanerIcon({ icon: this.icon, iconSize: 16, color: this.ink() })
        }
        Text(this.label).fontSize(15).minFontSize(12).maxFontSize(15).maxLines(1)
          .fontWeight(FontWeight.Medium).fontColor(this.ink())
      }.justifyContent(FlexAlign.Center).alignItems(VerticalAlign.Center)
    }.id(this.buttonId).height(44).constraintSize({ minWidth: 90, maxWidth: 128 }).borderRadius(14)
      .padding({ left: 14, right: 14 }).backgroundColor(this.quiet ? Materials.inset(this.palette) : this.palette.accentStrong)
      .linearGradient({ direction: GradientDirection.RightBottom, colors: [
        [this.quiet ? Color.Transparent : this.palette.accent, 0],
        [this.quiet ? Color.Transparent : this.palette.accentStrong, 0.82]
      ] })
      .borderWidth(this.quiet ? 1 : 0).borderColor(this.palette.border)
      .scale({ x: this.pressed ? 0.97 : 1, y: this.pressed ? 0.97 : 1 }).animation(Motion.quick())
      .enabled(this.available).opacity(this.available ? 1 : 0.45)
      .accessibilityText((this.dateKey ? this.dateKey + '，' : '') + this.label)
      .onTouch((event: TouchEvent) => {
        if (event.type === TouchType.Down) this.pressed = true;
        else if (event.type === TouchType.Up || event.type === TouchType.Cancel) this.pressed = false;
      })
      .onDisAppear(() => { this.pressed = false; })
      .onClick(() => {
        this.pressed = false;
        if (this.available && this.guard.accept(this.dateKey, Date.now(), this.repeatable)) this.onTap();
      })
  }
}
