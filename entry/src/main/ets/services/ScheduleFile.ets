import { fileIo } from '@kit.CoreFileKit';

// 每个运行时先排队，再锁定不会随 data.json 原子替换的独立文件。
// 卡片必须在拿到锁之后读取，主应用也必须在同一临界区核对基线、备份并提交。
export class ScheduleFile {
  private static pending: Promise<void> = Promise.resolve();

  static run<T>(path: string, work: () => Promise<T>): Promise<T> {
    const operation = ScheduleFile.pending.then(async (): Promise<T> => {
      const gate = await fileIo.open(path + '.lock', fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE);
      try {
        await gate.lock(true);
        try {
          return await work();
        } finally {
          gate.unlock();
        }
      } finally {
        await fileIo.close(gate);
      }
    });
    ScheduleFile.pending = operation.then((): void => {}, (): void => {});
    return operation;
  }

  static async replace(dataPath: string, serialized: string, suffix: string): Promise<void> {
    const temporaryPath = dataPath + suffix;
    let temporaryFile: fileIo.File | null = null;
    try {
      temporaryFile = await fileIo.open(temporaryPath,
        fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
      await fileIo.write(temporaryFile.fd, serialized);
      await fileIo.fsync(temporaryFile.fd);
      await fileIo.close(temporaryFile);
      temporaryFile = null;
      // 验证完整写入后才替换主文件，失败时保留旧主文件和待恢复临时文件。
      if (await fileIo.readText(temporaryPath) !== serialized) {
        throw new Error('日程文件未完整写入，请检查可用存储空间后重试。');
      }
      if (await fileIo.access(dataPath)) {
        const backupTemporaryPath = dataPath + '.bak.tmp';
        await fileIo.copyFile(dataPath, backupTemporaryPath);
        await fileIo.rename(backupTemporaryPath, dataPath + '.bak');
      }
      await fileIo.rename(temporaryPath, dataPath);
    } catch (error) {
      if (temporaryFile !== null) {
        try {
          await fileIo.close(temporaryFile);
        } catch (closeError) {
          console.error('关闭日程临时文件失败：' + String(closeError));
        }
      }
      throw new Error('保存日程失败，请重试。' + String(error));
    }
  }
}
