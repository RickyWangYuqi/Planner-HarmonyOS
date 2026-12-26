import { WidgetContent } from '../WidgetContent';

let storage = new LocalStorage();

@Entry(storage)
@Component
struct TransparentCard {
  build() {
    Column() {
      WidgetContent({ transparentHost: true })
    }.width('100%').height('100%')
  }
}
