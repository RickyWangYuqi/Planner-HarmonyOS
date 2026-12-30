import { Materials } from '../theme/Appearance';
import { Palette } from '../theme/Theme';

// 编辑器掌握草稿，弹层掌握关闭手势。只在离开时比较内容，展开选项、切换焦点不会触发确认。
export class DraftGuard {
  private dirty: (() => boolean) | undefined = undefined;
  private revision: number = 0;
  private prompting: boolean = false;

  watch(check: () => boolean): () => void {
    this.reset();
    this.dirty = check;
    return (): void => {
      if (this.dirty === check) this.reset();
    };
  }

  reset(): void {
    this.revision++;
    this.dirty = undefined;
    this.prompting = false;
  }

  async request(context: UIContext, palette: Palette, leave: () => void, extraDraft: boolean = false): Promise<void> {
    if (this.prompting) return;
    if (!extraDraft && !this.dirty?.()) { leave(); return; }
    const revision = this.revision;
    this.prompting = true;
    let accepted = false;
    try {
      const result = await context.getPromptAction().showDialog(Materials.confirmation(palette, {
        title: '放弃未保存的修改？', message: '离开后，本页未保存的内容会丢失。',
        buttons: [{ text: '继续编辑', color: palette.accent }, { text: '放弃修改', color: palette.danger }]
      }));
      accepted = result.index === 1;
    } catch (_) {
      // 系统取消、返回或无法展示确认框时保留输入。
    } finally {
      if (revision === this.revision) this.prompting = false;
    }
    if (accepted && revision === this.revision) leave();
  }
}
