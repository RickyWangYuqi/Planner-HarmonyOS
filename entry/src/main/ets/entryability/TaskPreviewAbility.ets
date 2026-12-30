import { UIAbility, Want } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { taskPreviewText } from '../services/TaskPreviewLink';

export default class TaskPreviewAbility extends UIAbility {
  onCreate(want: Want): void { this.showTask(want); }
  onNewWant(want: Want): void { this.showTask(want); }

  private showTask(want: Want): void {
    AppStorage.setOrCreate('gestureTaskPreview', taskPreviewText(want.uri ?? ''));
  }

  onWindowStageCreate(stage: window.WindowStage): void {
    stage.loadContent('pages/ReceivedTask', (error): void => {
      if (error.code) console.error('加载日程预览页失败，错误码 ' + error.code);
    });
  }
}
