import { WidgetFace } from './WidgetFace';

// 桌面入口持有系统绑定。预览只向同一套卡面传示例数据，不接触桌面存储。
@Component
export struct WidgetContent {
  transparentHost: boolean = true;
  @LocalStorageProp('cardTransparency') cardTransparency: number = 15;
  @LocalStorageProp('cardTransparent') cardTransparent: boolean = false;
  @LocalStorageProp('themeSystem') themeSystem: boolean = true;
  @LocalStorageProp('cardStyle') cardStyle: string = 'list';
  @LocalStorageProp('shortDate') shortDate: string = '';
  @LocalStorageProp('summary') summary: string = '';
  @LocalStorageProp('term') term: string = '';
  @LocalStorageProp('leadIndex') leadIndex: number = -1;
  @LocalStorageProp('otherIndices') otherIndices: number[] = [];
  @LocalStorageProp('size') cardSize: string = 'small';
  @LocalStorageProp('dateText') dateText: string = '';
  @LocalStorageProp('headline') headline: string = '';
  @LocalStorageProp('doneText') doneText: string = '0 / 0';
  @LocalStorageProp('progress') progress: number = 0;
  @LocalStorageProp('ids') ids: string[] = [];
  @LocalStorageProp('texts') texts: string[] = [];
  @LocalStorageProp('delays') delays: string[] = [];
  @LocalStorageProp('metas') metas: string[] = [];
  @LocalStorageProp('marks') marks: string[] = [];
  @LocalStorageProp('futureCount') futureCount: number = 0;
  @LocalStorageProp('futureIds') futureIds: string[] = [];
  @LocalStorageProp('futureMarks') futureMarks: string[] = [];
  @LocalStorageProp('retainCompletedFutureUntilDue') retainCompletedFutureUntilDue: boolean = false;
  @LocalStorageProp('futureTexts') futureTexts: string[] = [];
  @LocalStorageProp('futureRanges') futureRanges: string[] = [];
  @LocalStorageProp('futureText') futureText: string = '';
  @LocalStorageProp('isDark') isDark: boolean = false;
  @LocalStorageProp('preset') preset: string = 'seasalt';
  @LocalStorageProp('cPanel') cPanel: string = '#F2FFFFFF';
  @LocalStorageProp('cGradientStart') cGradientStart: string = '';
  @LocalStorageProp('cGradientMiddle') cGradientMiddle: string = '';
  @LocalStorageProp('cGradientEnd') cGradientEnd: string = '';
  @LocalStorageProp('cText') cText: string = '#1e2b45';
  @LocalStorageProp('cSoft') cSoft: string = '#5d6f90';
  @LocalStorageProp('cFaint') cFaint: string = '#97a6c2';
  @LocalStorageProp('cAccent') cAccent: string = '#2e7cf6';
  @LocalStorageProp('cAccentSoft') cAccentSoft: string = '#dce9ff';
  @LocalStorageProp('cSuccess') cSuccess: string = '#1fa971';
  @LocalStorageProp('cBorder') cBorder: string = '#dde6f2';

  build() {
    WidgetFace({
      transparentHost: this.transparentHost,
      cardTransparency: this.cardTransparency,
      cardTransparent: this.cardTransparent,
      themeSystem: this.themeSystem,
      cardStyle: this.cardStyle === 'dial' || this.cardStyle === 'season' ? this.cardStyle : 'list',
      shortDate: this.shortDate,
      summary: this.summary,
      term: this.term,
      leadIndex: this.leadIndex,
      otherIndices: this.otherIndices,
      cardSize: this.cardSize,
      dateText: this.dateText,
      headline: this.headline,
      doneText: this.doneText,
      progress: this.progress,
      ids: this.ids,
      texts: this.texts,
      delays: this.delays,
      metas: this.metas,
      marks: this.marks,
      futureCount: this.futureCount,
      futureIds: this.futureIds,
      futureMarks: this.futureMarks,
      retainCompletedFutureUntilDue: this.retainCompletedFutureUntilDue,
      futureTexts: this.futureTexts,
      futureRanges: this.futureRanges,
      futureText: this.futureText,
      isDark: this.isDark,
      preset: this.preset,
      cPanel: this.cPanel,
      cGradientStart: this.cGradientStart,
      cGradientMiddle: this.cGradientMiddle,
      cGradientEnd: this.cGradientEnd,
      cText: this.cText,
      cSoft: this.cSoft,
      cFaint: this.cFaint,
      cAccent: this.cAccent,
      cAccentSoft: this.cAccentSoft,
      cSuccess: this.cSuccess,
      cBorder: this.cBorder
    })
  }
}
