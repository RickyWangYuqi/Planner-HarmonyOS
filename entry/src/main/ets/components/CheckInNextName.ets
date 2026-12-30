import { parseCheckInName } from '../model/CheckInEngine';
import { Palette } from '../theme/Theme';

// 只给会变化的编号或区间着色。保留原始字符串里的前导零、间隔和连接符。
@Component
export struct CheckInNextName {
  @Prop name: string = '';
  @Prop palette: Palette = new Palette();
  @Prop compact: boolean = false;
  @Prop current: boolean = false;
  nodeId: string = '';

  private parts(): string[] {
    const pattern = parseCheckInName(this.name);
    if (!pattern.valid) return [this.name, '', ''];
    const digits = this.name.substring(pattern.prefix.length, this.name.length - pattern.suffix.length);
    return [pattern.prefix, digits, pattern.suffix];
  }

  build() {
    Text() {
      Span(this.parts()[0])
      Span(this.parts()[1]).fontColor(this.current ? this.palette.text : this.palette.accentStrong)
        .fontWeight(this.current ? FontWeight.Medium : FontWeight.Bold)
      Span(this.parts()[2])
    }.id(this.nodeId).width('100%').textAlign(TextAlign.Start).fontSize(this.compact ? 14 : 16)
      .fontWeight(this.compact ? FontWeight.Regular : (this.current ? FontWeight.Medium : FontWeight.Bold))
      .fontColor(this.parts()[1] ? this.palette.text : this.palette.danger)
      .maxLines(this.compact ? 2 : undefined).textOverflow({ overflow: TextOverflow.Ellipsis })
  }
}
