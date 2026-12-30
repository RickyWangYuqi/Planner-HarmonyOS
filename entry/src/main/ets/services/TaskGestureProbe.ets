import { common } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { uniformTypeDescriptor } from '@kit.ArkData';
import { harmonyShare, systemShare } from '@kit.ShareKit';

// 握拳时才生成快照，避免详情打开后进度变化导致发送旧记录。
export class TaskGestureProbe {
  private generation: number = 0;
  private windowId?: number;

  stop(): void {
    this.generation++;
    if (this.windowId === undefined) return;
    try {
      harmonyShare.off('gesturesShare', { windowId: this.windowId });
    } catch (error) { console.warn('TaskGestureProbe off ' + String(error)); }
    this.windowId = undefined;
  }

  async start(context: common.UIAbilityContext, makeLink: () => string | Promise<string>, title: string, feedback: (text: string) => void): Promise<void> {
    return this.listen(context, async () => new systemShare.SharedData({ utd: uniformTypeDescriptor.UniformDataType.HYPERLINK,
      content: await Promise.resolve(makeLink()), title: title }), feedback);
  }

  async listen(context: common.UIAbilityContext, makePayload: () => Promise<systemShare.SharedData>,
    feedback: (text: string) => void): Promise<void> {
    this.stop();
    if (!canIUse('SystemCapability.Collaboration.HarmonyShare')) return;
    const generation = this.generation;
    try {
      const win = await window.getLastWindow(context);
      if (generation !== this.generation) return;
      const id = win.getWindowProperties().id;
      harmonyShare.on('gesturesShare', { windowId: id }, async (target: harmonyShare.SharableTarget) => {
        if (generation !== this.generation) return;
        try {
          let payload: systemShare.SharedData;
          try { payload = await makePayload(); } catch (error) {
            if (generation === this.generation) feedback(String(error));
            return;
          }
          if (generation !== this.generation) return;
          await target.share(payload);
          console.info('TaskGestureProbe handed to Share Kit');
        } catch (error) {
          console.warn('TaskGestureProbe share ' + String(error));
          if (generation === this.generation) feedback('隔空传送未能提交');
        }
      });
      this.windowId = id;
      console.info('TaskGestureProbe ready');
    } catch (error) {
      console.warn('TaskGestureProbe on ' + String(error));
      if (generation === this.generation) feedback('当前窗口无法启用隔空传送');
    }
  }
}
