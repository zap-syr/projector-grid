import type { Confirmations } from '../api/types';
import { ASK_EVERYTHING } from '../logic/actions';

const same = (a: Confirmations, b: Confirmations): boolean =>
  (Object.keys(a) as (keyof Confirmations)[]).every((k) => a[k] === b[k]);

/**
 * What the page asks about before it sends: the app's choice (Preferences,
 * Confirmations), read from `/api/config` once and from the event stream on
 * every connect and every change.
 */
class ConfirmationsState {
  value = $state<Confirmations>(ASK_EVERYTHING);
  /** Counts the changes, so a lens-step approval can tell the policy it was given under went away. */
  version = $state(0);
  #streamed = false;

  /**
   * The config answers once at sign-in and may be older than the stream, which
   * speaks on connect: once the stream has, the config no longer counts.
   */
  fromConfig(c: Confirmations): void {
    if (!this.#streamed) this.#set(c);
  }

  fromStream(c: Confirmations): void {
    this.#streamed = true;
    this.#set(c);
  }

  /** The stream is gone; the next one speaks first again. */
  streamClosed(): void {
    this.#streamed = false;
  }

  #set(c: Confirmations): void {
    if (same(this.value, c)) return;
    this.value = c;
    this.version++;
  }
}

export const confirmations = new ConfirmationsState();
