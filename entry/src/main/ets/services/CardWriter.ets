import { common } from '@kit.AbilityKit';
import { AppAction } from '../model/PlanerModel';
import { dataForToday, reduce } from '../model/PlanerEngine';
import { CardSnapshot } from './CardSnapshot';
import { ScheduleFile } from './ScheduleFile';

export class CardWriter {
  static toggleToday(context: common.Context, id: string, expectedMark: string = ''): Promise<boolean> {
    return CardWriter.apply(context, id, 'TOGGLE_TODAY', expectedMark);
  }

  static completeFuture(context: common.Context, id: string, expectedMark: string = '',
    expectedRetention: string = ''): Promise<boolean> {
    return CardWriter.apply(context, id, 'COMPLETE_FUTURE', expectedMark, expectedRetention);
  }

  private static apply(context: common.Context, id: string, type: string, expectedMark: string,
    expectedRetention: string = ''): Promise<boolean> {
    const path = context.filesDir + '/data.json';
    return ScheduleFile.run(path, async (): Promise<boolean> => {
      const source = CardSnapshot.readSource(context);
      if (!source) return false;
      const data = dataForToday(source);
      const tasks = type === 'TOGGLE_TODAY' ? data.todayTasks : data.futureTasks;
      // 同一画面发出的两次点击不得把首次完成再撤销。旧版消息没有状态字段，沿用原规则。
      const target = tasks.find(item => item.id === id);
      if (!target || (expectedMark && expectedMark !== (target.completed ? '1' : '0'))) return false;
      if (expectedRetention && expectedRetention !== (data.settings.retainCompletedFutureUntilDue ? '1' : '0')) return false;
      const action = new AppAction(type);
      action.id = id;
      let next = reduce(data, action);
      if (source.currentDate > next.currentDate) {
        const preview = new AppAction('SELECT_DATE');
        preview.key = source.currentDate;
        next = reduce(next, preview);
      }
      await ScheduleFile.replace(path, JSON.stringify(next), '.card.tmp');
      return true;
    });
  }
}
