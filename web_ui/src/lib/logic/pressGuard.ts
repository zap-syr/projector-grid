/** A double click is two clicks within this, as on Windows; the dialog ignores the second. */
export const DOUBLE_CLICK_MS = 500;

/** The keys that press a focused button. */
const ACTIVATION_KEYS = new Set(['Enter', 'NumpadEnter', 'Space']);

/**
 * Keeps the press that opened a dialog from also pressing its buttons: the
 * second click of a double click lands on the dialog that just opened under
 * the pointer, and an Enter or Space still held moves its repeats (Enter) or
 * its release (Space) onto the button that took the focus.
 */
export class PressGuard {
  #openedAt = -Infinity;
  /** Keys down right now, from the key events the window sees. */
  #down = new Set<string>();
  /** The activation keys that were down when the dialog opened, until they come up. */
  #held = new Set<string>();

  keydown(code: string): void {
    this.#down.add(code);
  }

  /** The release is handled after the click it may produce (Space clicks on release). */
  keyup(code: string): void {
    this.#down.delete(code);
    setTimeout(() => this.#held.delete(code), 0);
  }

  /** Call once the dialog is on screen, at [now] (ms). */
  open(now: number): void {
    this.#openedAt = now;
    this.#held = new Set([...this.#down].filter((k) => ACTIVATION_KEYS.has(k)));
  }

  /**
   * Whether a click on a dialog button at [now] is the opening press's
   * leftover: any click inside the double-click interval, and a click from the
   * keyboard (`detail` 0) while a key held at opening is still down.
   */
  blocks(detail: number, now: number): boolean {
    if (now - this.#openedAt < DOUBLE_CLICK_MS) return true;
    return detail === 0 && this.#held.size > 0;
  }
}
