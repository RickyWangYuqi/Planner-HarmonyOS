import { batchPrefix } from '../model/GestureBatch';
import { transferPrefix } from '../model/GestureTransfer';

export class TransferInbox {
  static pending: string[] = [];
  static accept(uri?: string): void {
    if (!uri || (!uri.startsWith(transferPrefix) && !uri.startsWith(batchPrefix))) return;
    TransferInbox.pending.push(uri);
    AppStorage.setOrCreate('gestureArrival', (AppStorage.get<number>('gestureArrival') || 0) + 1);
  }
}
