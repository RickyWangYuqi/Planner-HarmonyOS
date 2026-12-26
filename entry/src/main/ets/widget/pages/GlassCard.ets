import { WidgetContent } from '../WidgetContent';

let storage = new LocalStorage();

@Entry(storage)
@Component
struct GlassCard {
  build() {
    Column() {
      WidgetContent({ transparentHost: false })
    }.width('100%').height('100%')
  }
}
