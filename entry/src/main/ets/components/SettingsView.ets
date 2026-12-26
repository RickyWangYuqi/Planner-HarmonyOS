import { CardStylePicker } from './CardStylePicker';
import { WeeklyOverview } from './WeeklyOverview';
import { HistoryBackButton } from './HistoryBackButton';
import { ScrollHeaderMotion } from '../theme/ScrollHeaderMotion';
import { ResponsiveLayout } from '../theme/ResponsiveLayout';
import { HdsNavigation, HdsNavigationTitleMode, HdsNavigationTitleBarStyle, ScrollEffectType, hdsMaterial } from '@kit.UIDesignKit';
import { AppAction, AppData, HistoryEntry, Settings } from '../model/PlanerModel';
import { CheckInItem } from '../model/CheckInModel';
import { Palette, paletteFor } from '../theme/Theme';
import { MaterialButtonScope } from './MaterialButtonScope';
import { Materials, Motion, PlanerControlModifier } from '../theme/Appearance';
import { PlanerIcon } from './PlanerIcon';
import { ThemeModePicker } from './ThemeModePicker';

@Component
export struct SettingsView {
  @State private headerMotion: ScrollHeaderMotion = new ScrollHeaderMotion();
  @StorageProp('planerSafeTop') safeTop: number = 0;
  @Prop windowWidth: number = 0;
  @Prop data: AppData = new AppData();
  @Prop palette: Palette = new Palette();
  @Prop active: boolean = false;
  @Prop section: string = '';
  onSection: (section: string) => void = () => {};
  scroller: Scroller = new Scroller();
  onAction: (action: AppAction) => void = (_action: AppAction): void => {};
  onOpenBackup: () => void = () => {};
  onBackup: (restore: boolean) => void = () => {};
  onHistory: () => void = (): void => {};
  onCheckInHistory: () => void = (): void => {};
  onTutorial: () => void = (): void => {};
  @State private transparencyDraft: number = -1;
  // 收起时保留当前可见范围，防止 Scroll 把底部拉回，从而带动标题反向移动。
  @State private previewFloor: number = 0;
  private viewportHeight: number = 0;
  private viewportBottom: number = 0;
  private presets: string[] = ['seasalt', 'forest', 'sunset', 'ink'];
  private rows: number[] = [0, 1];

  private headerStyle(): HdsNavigationTitleBarStyle {
    return {
      backgroundStyle: { backgroundColor: Color.Transparent },
      contentStyle: { titleStyle: { mainTitleColor: this.palette.text } }
    };
  }
  private toggleValue(key: string): boolean {
    if (key === 'retainCompletedFutureUntilDue') return this.data.settings.retainCompletedFutureUntilDue;
    if (key === 'sendScheduleHistory') return this.data.settings.sendScheduleHistory;
    if (key === 'shareCheckInProgress') return this.data.settings.shareCheckInProgress;
    if (key === 'cardTransparent') return this.data.settings.cardTransparent;
    if (key === 'autoNumber') return this.data.settings.autoNumber;
    if (key === 'progressDefaultZero') return this.data.settings.progressDefaultZero;
    if (key === 'autoScrollNextOnComplete') return this.data.settings.autoScrollNextOnComplete;
    return this.data.settings.showGroups;
  }

  private updateToggle(key: string, value: boolean): void {
    if (this.toggleValue(key) === value) return;
    const settings = Settings.copy(this.data.settings);
    if (key === 'sendScheduleHistory') settings.sendScheduleHistory = value;
    if (key === 'shareCheckInProgress') settings.shareCheckInProgress = value;
    if (key === 'cardTransparent') settings.cardTransparent = value;
    if (key === 'autoNumber') settings.autoNumber = value;
    if (key === 'progressDefaultZero') settings.progressDefaultZero = value;
    if (key === 'autoScrollNextOnComplete') settings.autoScrollNextOnComplete = value;
    if (key === 'showGroups') settings.showGroups = value;
    if (key === 'retainCompletedFutureUntilDue') settings.retainCompletedFutureUntilDue = value;
    this.save(settings);
  }

  private save(settings: Settings): void {
    const action = new AppAction('SET_SETTINGS');
    action.settings = settings;
    this.onAction(action);
  }

  private theme(mode: string): void {
    const settings = Settings.copy(this.data.settings);
    settings.themeMode = mode;
    this.save(settings);
  }

  private preset(id: string): void {
    const settings = Settings.copy(this.data.settings);
    settings.colorPreset = id;
    this.save(settings);
  }

  private presetName(id: string): string {
    if (id === 'forest') return '森林';
    if (id === 'sunset') return '日落';
    if (id === 'ink') return '墨影';
    return '海盐';
  }

  private presetDescription(id: string): string {
    if (id === 'forest') return '自然绿意';
    if (id === 'sunset') return '温暖橘橙';
    if (id === 'ink') return '石墨紫调';
    return '清爽蓝调';
  }

  private historyCount(): number {
    return this.data.history.reduce((count: number, entry: HistoryEntry): number => count + entry.tasks.length, 0);
  }

  @Builder
  private heading(text: string) {
    Text(text).fontSize(13).fontWeight(FontWeight.Bold).fontColor(this.palette.textFaint)
      .width('100%').padding({ left: 4, top: 6 })
  }

  @Builder
  private toggleRow(key: string, title: string, description: string) {
    Row({ space: 12 }) {
      Column({ space: 4 }) {
        Text(title).fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette.text).width('100%')
        Text(description).fontSize(12).fontColor(this.palette.textSoft).width('100%').lineHeight(18)
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      // 在构建回调内读取当前设置，避免按值传入 Builder 后捕获旧开关状态。
      Toggle({ type: ToggleType.Switch, isOn: this.toggleValue(key) }).id('setting-' + key).selectedColor(this.palette.accent)
        .accessibilityText(title).onChange((checked: boolean) => this.updateToggle(key, checked))
    }.width('100%').padding({ top: 8, bottom: 8 })
  }

  @Builder
  private presetCard(id: string) {
    Button({ type: ButtonType.Normal }) {
      Column({ space: 9 }) {
        Row({ space: 6 }) {
          Row().width(34).height(24).borderRadius(8).backgroundColor(paletteFor(id, false).accentSoft)
            .border({ width: 1, radius: 8, color: '#55' + paletteFor(id, false).accent.substring(1) })
          Row().width(34).height(24).borderRadius(8).backgroundColor(paletteFor(id, true).accent)
          Blank()
          if (this.data.settings.colorPreset === id) {
            PlanerIcon({ icon: 'check', color: this.palette.accent, iconSize: 18 })
          }
        }.width('100%')
        Text(this.presetName(id)).fontSize(15).fontWeight(FontWeight.Bold).fontColor(this.palette.text)
        Text(this.presetDescription(id)).fontSize(12).fontColor(this.palette.textSoft)
      }.width('100%').alignItems(HorizontalAlign.Start)
    }.layoutWeight(1).padding(14).borderRadius(14)
      .backgroundColor(this.data.settings.colorPreset === id ? this.palette.accentSoft : Color.Transparent)
      .accessibilityText(`配色${this.presetName(id)}`).id('preset-' + id).onClick(() => this.preset(id))
  }

  @Builder
  private displaySettings() {
    Column({ space: 14 }) {
        this.heading('隔空传送')
        Column() {
          this.toggleRow('sendScheduleHistory', '发送历史记录', '从首页隔空传送时，附上本机已归档的历史日程。')
          Divider().color(this.palette.border)
          this.toggleRow('shareCheckInProgress', '接受时携带进度', '开启后，本机接续收到的打卡进度；关闭后，仅接受计划规则。')
        }.padding(16).width('100%').borderRadius(16)
          .backgroundColor(Materials.fallback(this.palette)).backgroundBlurStyle(BlurStyle.COMPONENT_THIN, { colorMode: Materials.mode(this.palette) })
        this.heading('日程显示设置')
        Column({ space: 6 }) {
          this.toggleRow('autoNumber', '自动编号', '当日与未来日程各自从 1 开始编号')
          Divider().color(this.palette.border)
          this.toggleRow('progressDefaultZero', '未设进度默认显示 0%', '未设置完成百分比的日程也显示 0% 进度条')
          Divider().color(this.palette.border)
          this.toggleRow('autoScrollNextOnComplete', '完成后自动定位下一项', '完成第一个未完成日程后，定位并记住下一项')
          Divider().color(this.palette.border)
          this.toggleRow('showGroups', '按分组显示日程', '关闭仅隐藏分组，保留已设置的分组信息')
          Divider().color(this.palette.border)
          this.toggleRow('retainCompletedFutureUntilDue', '未来日程完成后保留至截止日', '开启后，已完成项保留至截止日结束，可取消完成；关闭会立即归档已完成项。桌面卡片同步生效。')
        }.padding(16).width('100%').borderRadius(16)
          .backgroundColor(Materials.fallback(this.palette)).backgroundBlurStyle(BlurStyle.COMPONENT_THIN, { colorMode: Materials.mode(this.palette) })
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  private transparency(): number {
    return this.transparencyDraft < 0 ? this.data.settings.cardTransparency : this.transparencyDraft;
  }

  private changeTransparency(value: number, mode: SliderChangeMode): void {
    this.transparencyDraft = Math.round(value);
    if (mode !== SliderChangeMode.End && mode !== SliderChangeMode.Click) return;
    if (this.data.settings.cardTransparency !== this.transparencyDraft) {
      const settings = Settings.copy(this.data.settings);
      settings.cardTransparency = this.transparencyDraft;
      this.save(settings);
    }
    this.transparencyDraft = -1;
  }

  @Builder
  private appearanceSettings() {
    Column({ space: 14 }) {
        Column({ space: 14 }) {
          Text('主题模式').id('lens-title-theme').fontSize(13).fontColor(this.palette.textSoft).width('100%')
          ThemeModePicker({ selectedMode: this.data.settings.themeMode, palette: this.palette, reflectionKey: this.palette.bg,
            onSelect: (mode: string) => this.theme(mode) }).id('theme-modes')
          Divider().color(this.palette.border)
          Text('配色预设').fontSize(13).fontColor(this.palette.textSoft).width('100%')
          ForEach(this.rows, (row: number) => {
            Row({ space: 8 }) {
              this.presetCard(this.presets[row * 2])
              this.presetCard(this.presets[row * 2 + 1])
            }.width('100%').id(row === 0 ? 'lens-preview-theme' : 'preset-row-' + row.toString())
          }, (row: number) => row.toString())
        }.padding(16).width('100%').borderRadius(16).id('theme-presets')
          .backgroundColor(Materials.fallback(this.palette)).backgroundBlurStyle(BlurStyle.COMPONENT_THIN, { colorMode: Materials.mode(this.palette) })
        this.heading('桌面卡片样式')
        CardStylePicker({
          onWillFold: () => {
            // 再次展开前不清空占位，否则 Scroll 会在新行布局前先跳回底部。
            this.previewFloor = this.viewportHeight + Math.max(0, this.scroller.currentOffset().yOffset);
          },
          onReveal: (top: number, bottom: number) => {
            if (this.viewportHeight <= 0) return;
            // 只在新展开的卡面超出屏幕时补滚。上方预览收起后也要保住新行的标题。
            const headerSpace = this.viewportBottom - this.viewportHeight + this.safeTop + 56 + 66;
            const delta = Math.min(top - headerSpace, Math.max(0, bottom + 42 - this.viewportBottom));
            if (Math.abs(delta) > 1) {
              this.scroller.scrollTo({ xOffset: 0, yOffset: Math.max(0, this.scroller.currentOffset().yOffset + delta),
                animation: { duration: 360, curve: Curve.EaseOut } });
            }
          },
          transparency: this.transparency(), selected: this.data.settings.cardStyle, transparent: this.data.settings.cardTransparent,
          palette: this.palette, preset: this.data.settings.colorPreset, windowWidth: this.windowWidth,
          onSelect: (style: string) => {
            const settings = Settings.copy(this.data.settings);
            settings.cardStyle = style;
            this.save(settings);
          }
        })
        this.heading('实验性UI')
        Column() {
          Row() {
            Text('透明卡片背景').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette.text)
            Blank()
            Toggle({ type: ToggleType.Switch, isOn: this.data.settings.cardTransparent })
              .id('setting-cardTransparent').selectedColor(this.palette.accent).accessibilityText('透明卡片背景')
              .onChange((checked: boolean) => {
                this.getUIContext().animateTo({ duration: 300, curve: Curve.EaseInOut }, () => {
                  this.transparencyDraft = -1;
                  this.updateToggle('cardTransparent', checked);
                });
              })
          }.width('100%').height(48)
          if (this.data.settings.cardTransparent) {
            Row({ space: 8 }) {
              Text('透明度').fontSize(13).fontColor(this.palette.textSoft)
              Slider({ value: this.transparency(), min: 10, max: 100, step: 5 })
                .layoutWeight(1).selectedColor(this.palette.accent).id('card-transparency')
                .accessibilityText('卡片背景透明度')
                .onChange((value: number, mode: SliderChangeMode) => this.changeTransparency(value, mode))
              Text(this.transparency() + '%').width(46).textAlign(TextAlign.End)
                .fontSize(13).fontColor(this.palette.text)
            }.width('100%').height(44).transition(TransitionEffect.OPACITY)
          }
        }.padding({ left: 16, right: 16, top: 8, bottom: 8 }).width('100%').borderRadius(16)
          .backgroundColor(Materials.fallback(this.palette)).backgroundBlurStyle(BlurStyle.COMPONENT_THIN, { colorMode: Materials.mode(this.palette) })
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  private endedCheckInCount(): number {
    return this.data.checkIns.filter((item: CheckInItem): boolean => !!item.endedDate).length;
  }

  private historyDescription(id: string): string {
    if (id === 'backup-center') return '保存或恢复本地 JSON 备份';
    if (id === 'personal-display') return '显示、分组与归档';
    if (id === 'personal-theme') return (this.data.settings.themeMode === 'dark' ? '深色' : (this.data.settings.themeMode === 'light' ? '浅色' : '跟随系统')) + ' · ' + this.presetName(this.data.settings.colorPreset);
    if (id === 'settings-checkin-history') {
      const count = this.endedCheckInCount();
      return count > 0 ? `已结束 ${count} 个计划，支持恢复或删除` : '暂无已结束的打卡';
    }
    const count = this.historyCount();
    return count > 0 ? `共 ${count} 条记录，支持恢复或删除` : '暂无历史记录';
  }

  @Builder
  private historyRow(icon: string, title: string, id: string, tap: () => void) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 12 }) {
        PlanerIcon({ icon: icon, color: this.palette.accent, iconSize: 25 })
        Column({ space: 4 }) {
          Text(title).fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette.text)
          // 在Text更新闭包中读取@Prop，不能把动态计数预先拼成Builder按值字符串。
          Text(this.historyDescription(id)).fontSize(12).fontColor(this.palette.textSoft)
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        PlanerIcon({ icon: 'right', color: this.palette.textFaint, iconSize: 18 })
      }.width('100%')
    }.padding(16).width('100%').borderRadius(16)
      .backgroundColor(Materials.fallback(this.palette)).backgroundBlurStyle(BlurStyle.COMPONENT_THIN, { colorMode: Materials.mode(this.palette) })
      .onClick(() => tap()).id(id)
  }

  @Builder
  private backupPickerButton(restore: boolean) {
    Button({ type: ButtonType.Normal, stateEffect: false }) {
      Text(restore ? '选择备份文件…' : '选择保存位置…')
        .fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette.accent)
    }.width('100%').height(46).padding({ left: 12, right: 12 }).borderRadius(14)
      .attributeModifier(new PlanerControlModifier(this.palette, true))
      .accessibilityText(restore ? '选择备份文件' : '选择保存位置')
      .id(restore ? 'backup-import' : 'backup-export').onClick(() => this.onBackup(restore))
  }

  @Builder
  private backupAction(restore: boolean) {
    Column({ space: 18 }) {
      Row({ space: 12 }) {
        Stack() {
          if (restore) {
            SymbolGlyph($r('sys.symbol.doc')).fontSize(23).fontColor([this.palette.accent])
          } else {
            PlanerIcon({ icon: 'group', color: this.palette.accent, iconSize: 24 })
          }
        }.width(44).height(44).borderRadius(14).backgroundColor(this.palette.accentSoft)
        Text(restore ? '导入数据' : '导出数据').fontSize(19).fontWeight(FontWeight.Bold)
          .fontColor(this.palette.text).layoutWeight(1)
      }.width('100%')
      Text(restore ? '从本地备份恢复。确认后将替换本机数据。' : '将日程、打卡、分组和偏好保存为 JSON 备份。')
        .fontSize(14).lineHeight(22).fontColor(this.palette.textSoft)
      MaterialButtonScope({ palette: this.palette, controlHeight: 46, radius: 14,
        content: () => { this.backupPickerButton(restore); } }).width('100%').height(46)
    }.alignItems(HorizontalAlign.Start).padding(20).width('100%').borderRadius(22)
      .backgroundColor(this.palette.panel)
  }

  @Builder
  private historySettings() {
    Column({ space: 14 }) {
        this.heading('数据与历史')
        Column({ space: 10 }) {
          this.historyRow('history', '历史日程',
            'settings-history', () => this.onHistory())
          this.historyRow('archive', '历史打卡',
            'settings-checkin-history', () => this.onCheckInHistory())
          this.historyRow('group', '数据导出与导入', 'backup-center', () => this.onOpenBackup())
        }.width('100%')
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder
  private helpSettings() {
    Column({ space: 14 }) {
        this.heading('帮助与使用')
        Button({ type: ButtonType.Normal }) {
          Row({ space: 12 }) {
            PlanerIcon({ icon: 'history', color: this.palette.accent, iconSize: 25 })
            Column({ space: 4 }) {
              Text('新手教程').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette.text)
              Text('一页了解核心功能，随时回看').fontSize(12).fontColor(this.palette.textSoft)
            }.layoutWeight(1).alignItems(HorizontalAlign.Start)
            PlanerIcon({ icon: 'right', color: this.palette.textFaint, iconSize: 18 })
          }.width('100%')
        }.padding(16).width('100%').borderRadius(16)
          .backgroundColor(Materials.fallback(this.palette)).backgroundBlurStyle(BlurStyle.COMPONENT_THIN, { colorMode: Materials.mode(this.palette) })
          .onClick(() => this.onTutorial()).id('settings-tutorial')
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder
  private fixedHeader() {
    Row({ space: 10 }) {
      if (this.section) {
        Stack() {
          HistoryBackButton({ palette: this.palette, label: '返回我的', buttonId: 'preferences-back', onBack: () => this.onSection('') })
        }.width(44).height(44).clip(false)
          .scale({ x: this.headerMotion.bounceScale(), y: this.headerMotion.bounceScale() })
          .translate({ y: this.headerMotion.translateY() })
      }
      Column() {
      Text(this.section || '我的').id('settings-title').fontSize(24).fontWeight(FontWeight.Bold).fontColor(this.palette.text)
        .scale({ x: this.headerMotion.titleScale(), y: this.headerMotion.titleScale(), centerX: 0 })
        .translate({ y: this.headerMotion.translateY() })
      }.alignItems(HorizontalAlign.Start).clip(false)
        .scale({ x: this.headerMotion.minimumScale, y: this.headerMotion.minimumScale, centerX: 0 })
    }.width('100%').height(56).padding({ left: ResponsiveLayout.gutter(this.windowWidth), right: ResponsiveLayout.gutter(this.windowWidth) }).clip(false)
  }

  build() {
    HdsNavigation() {
      Scroll(this.scroller) {
      Column({ space: 14 }) {

        if (this.section === '数据导出与导入') {
          GridRow({ columns: this.windowWidth >= 720 ? 2 : 1, gutter: { x: 16, y: 16 } }) {
            GridCol() { this.backupAction(false) }
            GridCol() { this.backupAction(true) }
          }.width('100%')
        } else if (this.section === '日程偏好') {
          this.displaySettings()
        } else if (this.section === '外观主题') {
          this.appearanceSettings()
        } else {
          WeeklyOverview({ data: this.data, active: this.active, palette: this.palette })
          this.historySettings()
          Column({ space: 10 }) {
            this.heading('偏好')
            this.historyRow('settings', '日程偏好', 'personal-display', () => this.onSection('日程偏好'))
            this.historyRow('widget', '外观主题', 'personal-theme', () => this.onSection('外观主题'))
          }.width('100%')
          this.helpSettings()
        }
      }.padding({ left: ResponsiveLayout.gutter(this.windowWidth), right: ResponsiveLayout.gutter(this.windowWidth), top: this.safeTop + 56 + (this.section === '日程偏好' || this.section === '外观主题' ? 20 : 0), bottom: 100 }).width('100%')
        .constraintSize({ maxWidth: 1184, minHeight: this.section === '外观主题' ? this.previewFloor : 0 })
        .onAreaChange((_old: Area, area: Area) => { this.headerMotion.setContent(Number(area.height)); this.headerMotion.read(this.scroller); })
    }.id('settings-scroll').width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Auto)
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).backgroundColor(Color.Transparent).clip(false)
        .onAreaChange((_old: Area, area: Area) => {
          this.viewportHeight = Number(area.height);
          this.viewportBottom = Number(area.globalPosition.y) + Number(area.height);
          this.headerMotion.setViewport(Number(area.height));
          this.headerMotion.read(this.scroller);
        })
        .onTouch((event: TouchEvent) => this.headerMotion.touch(event.type))
        .onWillScroll((_x: number, _y: number, _state: ScrollState, source: ScrollSource) => { this.headerMotion.source(source); })
        .onDidScroll(() => { this.headerMotion.read(this.scroller, this.getUIContext(), Motion.titleMinimum()); })
        .onScrollStop(() => {
          this.headerMotion.stop();
          if (this.previewFloor > 0) {
            this.previewFloor = Math.min(this.previewFloor, this.viewportHeight + Math.max(0, this.scroller.currentOffset().yOffset));
          }
        })
        .onDisAppear(() => this.headerMotion.disappear())
        .onVisibleAreaChange([0], (visible: boolean) => { if (!visible) this.headerMotion.disappear(); })
    }.width('100%').height('100%').backgroundColor(Color.Transparent)
      .mode(NavigationMode.Stack).hideBackButton(true).hideToolBar(true)
      .titleBar({
        // 全屏内容穿过状态栏，固定标题由 HDS 主动避让系统安全区。
        avoidLayoutSafeArea: true,
        // 内容不避让标题，初始间距放在 Scroll 内，滚动时连同安全区一并滑出。
        enableComponentSafeArea: false,
        style: {
          systemMaterialEffect: {
            materialType: hdsMaterial.MaterialType.ADAPTIVE,
            materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE
          },
          // 固定的原生渐变独立于列表的滑动状态，滚动回调仅驱动标题动效。
          scrollEffectOpts: {
            enableScrollEffect: false,
            scrollEffectType: ScrollEffectType.GRADIENT_BLUR
          },
          originalStyle: this.headerStyle()
        },
        content: { title: { mainTitle: '' }, stackBuilder: () => { this.fixedHeader(); } }
      }).withTheme({ enableThemeColorMode: true })
      // 紧凑标题为 56vp；首节不再叠加额外 16vp 空白。
      .titleMode(HdsNavigationTitleMode.MINI)
  }
}