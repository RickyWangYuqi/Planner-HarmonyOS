// 卡片侧的只读快照：直接读取应用沙箱的 data.json，不写回、不加锁。
// 卡片扩展与主应用同属一个应用沙箱，读取失败时回落到空数据，避免展示过期内容。
import { common } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';
import { AppData } from '../model/PlanerModel';
import { freshData, parseStoredData, dataForToday } from '../model/PlanerEngine';

export class CardSnapshot {
  static readSource(context: common.Context): AppData | undefined {
    const dataPath = context.filesDir + '/data.json';
    try {
      return fileIo.accessSync(dataPath) ? parseStoredData(fileIo.readTextSync(dataPath)) : undefined;
    } catch (_) {
      throw new Error('卡片无法读取本地日程。');
    }
  }

  static load(context: common.Context): AppData {
    try {
      const source = CardSnapshot.readSource(context);
      return source ? dataForToday(source) : freshData();
    } catch (error) {
      console.warn('卡片读取日程失败：' + String(error));
      return freshData();
    }
  }
}
