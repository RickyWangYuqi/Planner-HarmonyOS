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
    stage.loadContent('pages/ReceivedTask');
  }
}
