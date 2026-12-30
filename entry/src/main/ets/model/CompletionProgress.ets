// 仅在有百分比的完成项上保存撤销所需的值。旧数据缺少字段，null 表示完成前未设置。
export interface ProgressState {
  progress: number | null;
  progressBeforeCompletion?: number | null;
}

export function copyProgress(source: ProgressState, target: ProgressState): void {
  target.progress = typeof source.progress === 'number' && Number.isFinite(source.progress)
    ? Math.max(0, Math.min(100, Math.round(source.progress))) : null;
  const before = source.progressBeforeCompletion;
  target.progressBeforeCompletion = target.progress === 100 &&
    (before === null || (typeof before === 'number' && Number.isInteger(before) && before >= 0 && before < 100))
    ? before : undefined;
}

export function setProgress(target: ProgressState, value: number | null): void {
  const next = value === null ? null : Math.max(0, Math.min(100, Math.round(value)));
  if (next !== 100) target.progressBeforeCompletion = undefined;
  else if (target.progress !== 100) target.progressBeforeCompletion = target.progress;
  target.progress = next;
}

export function completeProgress(target: ProgressState): void {
  if (target.progress !== null) setProgress(target, 100);
}

export function undoProgress(target: ProgressState): void {
  if (target.progress === 100) {
    // 旧版的 100% 没有快照，只能回到 0%。若原来没设置进度，则恢复未设置。
    target.progress = target.progressBeforeCompletion === undefined ? 0 : target.progressBeforeCompletion;
  }
  target.progressBeforeCompletion = undefined;
}
