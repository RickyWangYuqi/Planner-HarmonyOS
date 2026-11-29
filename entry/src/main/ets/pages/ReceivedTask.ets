@Entry
@Component
struct ReceivedTask {
  @StorageProp('gestureTaskPreview') text: string = '';

  build() {
    Column({ space: 16 }) {
      Text('收到的日程').fontSize(24).fontWeight(FontWeight.Bold)
      Scroll() {
        Text(this.text || '无法读取此日程').fontSize(18).width('100%')
      }.layoutWeight(1).align(Alignment.TopStart)
    }.alignItems(HorizontalAlign.Start).padding(24).width('100%').height('100%')
  }
}
