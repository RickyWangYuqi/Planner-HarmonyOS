import { zlib } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { batchPrefix } from '../model/GestureBatch';

// 限制一次系统调用的载荷和解压内存；过大时整批报错，不能静默截断记录。
// Share Kit 的 SharedData 总计最多 200 KB，为标题、类型和 IPC 编码预留空间。
const maxLink = 90 * 1024;
const maxBytes = 16 * 1024 * 1024;

export async function batchLink(json: string): Promise<string> {
  const bytes = new util.TextEncoder().encodeInto(json);
  if (bytes.byteLength > maxBytes) throw new Error('本机数据超过单次隔空传送容量');
  let content: string;
  try {
    const zip = await zlib.createZip();
    const dest = new ArrayBuffer(await zip.compressBound(bytes.byteLength));
    const result = await zip.compress2(dest, bytes.buffer as ArrayBuffer, zlib.CompressLevel.COMPRESS_LEVEL_DEFAULT_COMPRESSION);
    if (result.status !== zlib.ReturnStatus.OK) throw new Error('压缩未完成');
    content = new util.Base64Helper().encodeToStringSync(new Uint8Array(dest, 0, result.destLen), util.Type.BASIC_URL_SAFE);
  } catch (_) {
    throw new Error('隔空数据压缩失败，请重试');
  }
  const link = batchPrefix + bytes.byteLength + '.' + content;
  if (link.length > maxLink) throw new Error('本机数据超过单次隔空传送容量');
  return link;
}

export async function readBatch(uri: string): Promise<string> {
  if (!uri.startsWith(batchPrefix) || uri.length > maxLink) throw new Error('隔空链接无效');
  const split = uri.indexOf('.', batchPrefix.length);
  const lengthText = uri.slice(batchPrefix.length, split);
  const length = Number(lengthText);
  if (split < 0 || !/^\d{1,8}$/.test(lengthText) || length < 1 || length > maxBytes) throw new Error('隔空数据长度无效');
  try {
    const compressed = new util.Base64Helper().decodeSync(uri.slice(split + 1), util.Type.BASIC_URL_SAFE);
    const dest = new ArrayBuffer(length);
    const zip = await zlib.createZip();
    const result = await zip.uncompress(dest, compressed.buffer as ArrayBuffer, compressed.byteLength);
    if (result.status !== zlib.ReturnStatus.OK || result.destLen !== length) throw new Error('解压未完成');
    return new util.TextDecoder('utf-8', { fatal: true }).decodeToString(new Uint8Array(dest));
  } catch (_) {
    throw new Error('隔空数据不完整，请重新传送');
  }
}
