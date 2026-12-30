import { AppData } from './PlanerModel';
import { normalizeStoredData } from './PlanerEngine';

class BackupDocument {
  format: string = 'planerharmony-backup';
  version: number = 1;
  exportedAt: string = new Date().toISOString();
  data: AppData;
  constructor(data: AppData) { this.data = data; }
}

export function encodeBackup(data: AppData): string {
  return JSON.stringify(new BackupDocument(data), null, 2);
}

export function decodeBackup(text: string): AppData {
  const doc = JSON.parse(text.trim()) as BackupDocument;
  if (!doc || doc.format !== 'planerharmony-backup' || doc.version !== 1) throw new Error('不是受支持的序笺备份');
  const raw = doc.data;
  if (!raw || !Array.isArray(raw.groups) || !Array.isArray(raw.checkIns) ||
    !Array.isArray(raw.checkInRecords)) throw new Error('备份结构不完整');
  const restored = normalizeStoredData(raw);
  if (restored.checkIns.length !== raw.checkIns.length || restored.checkInRecords.length !== raw.checkInRecords.length ||
    restored.todayTasks.length !== raw.todayTasks.length || restored.futureTasks.length !== raw.futureTasks.length ||
    historyCount(restored) !== historyCount(raw)) throw new Error('备份包含无效或重复的记录');
  return restored;
}

export function historyCount(data: AppData): number {
  return data.history.reduce((total, group) => total + group.tasks.length, 0);
}
