import { Palette } from '../theme/Theme';
import { ThemeModePicker } from './ThemeModePicker';

@Component
export struct CheckInFilter {
  @Prop selectedMode: string = 'today';
  @Prop palette: Palette = new Palette();
  onSelect: (mode: string) => void = (_mode: string): void => {};

  build() {
    ThemeModePicker({
      selectedMode: this.selectedMode, palette: this.palette, onSelect: this.onSelect,
      modes: ['today', 'all'], labels: ['今天', '全部计划'], defaultIndex: 0, notifyReselect: true,
      idPrefix: 'checkin-filter-', indicatorId: 'checkin-selection-indicator',
      reflectionStyle: 'checkin', reflectionKey: this.palette.bg
    })
  }
}
