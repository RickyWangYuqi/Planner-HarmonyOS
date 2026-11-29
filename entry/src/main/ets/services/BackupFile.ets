import { common } from '@kit.AbilityKit';
import { fileIo, picker } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { AppData } from '../model/PlanerModel';
import { todayKey } from '../model/PlanerEngine';
import { encodeBackup, decodeBackup } from '../model/LocalBackup';

const maxBytes = 64 * 1024 * 1024;

export async function exportBackup(context: common.UIAbilityContext, data: AppData): Promise<boolean> {
  const bytes = new util.TextEncoder().encodeInto(encodeBackup(data));
  if (bytes.byteLength > maxBytes) throw new Error('备份超过 64 MB');
  const files = await new picker.DocumentViewPicker(context).save({ newFileNames: ['序笺备份-' + todayKey() + '.json'] });
  if (!files.length) return false;
  const file = await fileIo.open(files[0], fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
  try {
    if (await fileIo.write(file.fd, bytes.buffer as ArrayBuffer) !== bytes.byteLength) throw new Error('备份写入不完整');
    await fileIo.fsync(file.fd);
  } finally { await fileIo.close(file); }
  return true;
}

export async function selectBackup(context: common.UIAbilityContext): Promise<AppData | null> {
  const files = await new picker.DocumentViewPicker(context).select({ maxSelectNumber: 1, fileSuffixFilters: ['序笺备份|.json'] });
  if (!files.length) return null;
  const file = await fileIo.open(files[0], fileIo.OpenMode.READ_ONLY);
  try {
    const size = (await fileIo.stat(file.fd)).size;
    if (size <= 0 || size > maxBytes) throw new Error('请选择 64 MB 以内的有效备份');
    const bytes = new Uint8Array(size);
    let offset = 0;
    while (offset < size) {
      const chunk = new ArrayBuffer(Math.min(size - offset, 256 * 1024));
      const length = await fileIo.read(file.fd, chunk);
      if (length <= 0) throw new Error('备份读取不完整');
      bytes.set(new Uint8Array(chunk, 0, length), offset);
      offset += length;
    }
    return decodeBackup(new util.TextDecoder('utf-8', { fatal: true }).decodeToString(bytes));
  } finally { await fileIo.close(file); }
}
