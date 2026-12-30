// 同一位置变成新操作时拦截连点。计次操作不启动冷却，但仍尊重刚发生的“恢复打卡”。
export class ToggleGuard {
  private lastId: string = '';
  private lastAt: number = -1;

  accept(id: string, now: number, repeatable: boolean = false): boolean {
    const elapsed = now - this.lastAt;
    if (id === this.lastId && this.lastAt >= 0 && elapsed >= 0 && elapsed < 400) return false;
    if (repeatable) return true;
    this.lastId = id;
    this.lastAt = now;
    return true;
  }
}
