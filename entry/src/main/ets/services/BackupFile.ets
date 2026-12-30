import { common } from '@kit.AbilityKit';
import { fileIo, picker } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { AppData } from '../model/PlanerModel';
import { todayKey } from '../model/PlanerEngine';
import { encodeBackup, decodeBackup } from '../model/LocalBackup';

const maxBytes = 64 * 1024 * 1024;

// 只有这些面向用户的提示可以直接显示，系统异常可能携带文件路径。
export class BackupFileError extends Error {
  constructor(message: string) { super(message); }
}

export async function exportBackup(context: common.UIAbilityContext, data: AppData): Promise<boolean> {
  const bytes = new util.TextEncoder().encodeInto(encodeBackup(data));
  if (bytes.byteLength > maxBytes) throw new BackupFileError('备份超过 64 MB，未导出');
  try {
    const files = await new picker.DocumentViewPicker(context).save({ newFileNames: ['序笺备份-' + todayKey() + '.json'] });
    if (!files.length) return false;
    const file = await fileIo.open(files[0], fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
    try {
      if (await fileIo.write(file.fd, bytes.buffer as ArrayBuffer) !== bytes.byteLength) throw new Error('备份写入不完整');
      await fileIo.fsync(file.fd);
    } finally { await fileIo.close(file); }
    return true;
  } catch (_) {
    throw new BackupFileError('导出未完成，请检查保存位置、写入权限和可用空间');
  }
}

export async function selectBackup(context: common.UIAbilityContext): Promise<AppData | null> {
  let bytes: Uint8Array;
  try {
    const files = await new picker.DocumentViewPicker(context).select({ maxSelectNumber: 1, fileSuffixFilters: ['序笺备份|.json'] });
    if (!files.length) return null;
    const file = await fileIo.open(files[0], fileIo.OpenMode.READ_ONLY);
    try {
      const size = (await fileIo.stat(file.fd)).size;
      if (size <= 0 || size > maxBytes) throw new BackupFileError('请选择非空且不超过 64 MB 的序笺备份');
      bytes = new Uint8Array(size);
      let offset = 0;
      while (offset < size) {
        const chunk = new ArrayBuffer(Math.min(size - offset, 256 * 1024));
        const length = await fileIo.read(file.fd, chunk);
        if (length <= 0) throw new BackupFileError('备份读取不完整，请重新选择文件');
        bytes.set(new Uint8Array(chunk, 0, length), offset);
        offset += length;
      }
    } finally { await fileIo.close(file); }
  } catch (error) {
    if (error instanceof BackupFileError) throw error;
    throw new BackupFileError('导入未完成，请检查文件位置和读取权限');
  }
  try {
    return decodeBackup(new util.TextDecoder('utf-8', { fatal: true }).decodeToString(bytes));
  } catch (_) {
    throw new BackupFileError('备份格式、版本或记录无效，请选择其他序笺 JSON 备份');
  }
}
