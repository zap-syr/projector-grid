/**
 * Runs one task at a time. A task added meanwhile waits, in the place of the
 * one that waits under the same key: of quick presses only the last follows.
 * Tasks of different keys all run, in the order they were added last. The app
 * has the same (`latest_queue.dart`).
 */
export class LatestQueue<K> {
  #running = false;
  /** The longest waiting first; each is told whether its turn has come or never will. */
  #waiting = new Map<K, (turn: boolean) => void>();

  /**
   * Runs [task], now or once those before it are done. Ends when it ran, or
   * when a later one has taken its place or [clear] was called.
   */
  async add(key: K, task: () => Promise<void>): Promise<void> {
    if (this.#running) {
      const turn = new Promise<boolean>((resolve) => {
        this.#waiting.get(key)?.(false);
        this.#waiting.delete(key);
        this.#waiting.set(key, resolve);
      });
      if (!(await turn)) return;
    }
    this.#running = true;
    try {
      await task();
    } finally {
      // Handed over without a gap, so a newcomer cannot run beside the next.
      const [next] = this.#waiting;
      if (next) {
        this.#waiting.delete(next[0]);
        next[1](true);
      } else {
        this.#running = false;
      }
    }
  }

  /** Those that wait never run. */
  clear(): void {
    const waiting = [...this.#waiting.values()];
    this.#waiting.clear();
    for (const turn of waiting) turn(false);
  }
}
