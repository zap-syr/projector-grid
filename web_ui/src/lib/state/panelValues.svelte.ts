import { untrack } from 'svelte';

import { api, ApiError } from '../api/client';
import type { PanelValue, PanelValues, StreamEvent } from '../api/types';
import type { PanelWait } from '../logic/panelFace';
import { live } from './live.svelte';
import { selection } from './selection.svelte';
import { session } from './session.svelte';

/** A request that did not get through is made again after this long. */
const RETRY_MS = 2000;

/** A stream that has not said its id by then is an older app's. */
const OLDER_APP_MS = 5000;

/** Without a reply by then, a request is no longer a reason to wait for a value. */
const LATE_MS = 5000;

/** A first answer that takes longer is said to be awaited: `slowAfter` of the app. */
const SLOW_MS = 1000;

/** What a part of the page shows: panel items by id, the detected lens. */
export interface ShownValues {
  items: readonly string[];
  lens: boolean;
}

/** What the whole tab shows of one projector; a `projector` of null: nothing. */
interface Wish extends ShownValues {
  projector: string | null;
}

const NOTHING: Wish = { projector: null, items: [], lens: false };

/**
 * What the one selected projector has now, as the app reads it for this tab.
 *
 * The parts of the page say what they show ([show]). While the page is visible
 * and one projector is selected this asks the app for it, again on every
 * change and before the app would let it go; the answers, and what changes
 * later, replace the whole of what is known. Several rules keep an older word
 * from standing for a newer one: one request is out at a time, a lower
 * revision and another projector's values are dropped, and with the stream
 * goes everything it said.
 */
class PanelValuesState {
  /** The app has said the id of a stream, so it reads values. */
  #offered = $state(false);
  /** The app refused to: it is as without values, until control changes. */
  #refused = $state(false);
  #visible = $state(document.visibilityState !== 'hidden');
  #parts = $state.raw<readonly ShownValues[]>([]);
  #data = $state.raw<PanelValues | null>(null);
  /** What was asked last brings no value: it failed, or the app reads nothing for it. */
  #failed = $state(false);
  /** The request that is out is late. */
  #late = $state(false);

  /**
   * The projector the page shows the values of; null with none or several
   * selected, and for an app that does not read them.
   */
  readonly projector: string | null = $derived.by(() => {
    if (!this.#offered || this.#refused || session.role !== 'operator') return null;
    const [first, ...more] = selection.ids;
    return first !== undefined && more.length === 0 ? first : null;
  });

  readonly #wish: Wish = $derived.by(() => {
    const items = [...new Set(this.#parts.flatMap((p) => p.items))];
    const lens = this.#parts.some((p) => p.lens);
    if (!this.#visible || this.projector === null || (items.length === 0 && !lens)) return NOTHING;
    return { projector: this.projector, items, lens };
  });

  /** The items in sight that no word has come of, while there is a stream to bring one. */
  readonly #unheard: Wish = $derived.by(() => {
    if (this.#stream === null) return NOTHING;
    return { ...this.#wish, items: this.#wish.items.filter((id) => this.#silent(id)) };
  });
  /** Since when each item of [#unheard] is in it. */
  #since = new Map<string, number>();
  /** The projector of [#since]. */
  #waitsFor: string | null = null;
  /** The items that have waited for [SLOW_MS]. */
  #slow = $state.raw<Wish>(NOTHING);
  #slowTimer: ReturnType<typeof setTimeout> | undefined;

  /** The stream to ask on; null while there is none that would answer. */
  #stream = $state<string | null>(null);
  /** The app's `renewWithin`. */
  #renewMs = 0;
  #revision = -1;
  /** The app said that it has no such stream any more: the next one is awaited. */
  #over = false;
  /** What was asked last, as text; null when the app reads nothing for this tab. */
  #asked: string | null = null;
  /** Ask even for what was asked last. */
  #again = false;
  /** The projector of the wish that [follow] saw last. */
  #followed: string | null = null;
  #busy = false;
  #abort: AbortController | null = null;
  #timer: ReturnType<typeof setTimeout> | undefined;
  #older: ReturnType<typeof setTimeout> | undefined;

  /** Whether the app reads values at all, and with them the detected lens. */
  get offered(): boolean {
    return this.#offered;
  }

  /** What is known of the item [id] on [projector]; undefined before the first answer. */
  value(id: string): PanelValue | undefined {
    return this.#current?.values[id];
  }

  /**
   * Whether the first word of [projector] about the item [id] is still to come.
   * That ends: the app calls a value it cannot get not readable, and nothing is
   * awaited of an app that does not answer.
   */
  awaits(id: string): boolean {
    return this.projector !== null && !this.#failed && !this.#late && this.#silent(id);
  }

  /**
   * What to say of the item [id] while there is no word of it: null until that
   * has lasted for [SLOW_MS], then whether one is still to come.
   */
  wait(id: string): PanelWait | null {
    const { projector, items } = this.#slow;
    if (projector === null || projector !== this.projector || !items.includes(id)) return null;
    return this.awaits(id) ? 'reading' : 'notReadable';
  }

  #silent(id: string): boolean {
    const value = this.value(id);
    return value === undefined || value.state === 'awaited';
  }

  /** The name of the detected lens; null when there is nothing to show. */
  get lens(): string | null {
    return this.#current?.lens ?? null;
  }

  /** All that is known now; another object with every change. */
  get readings(): PanelValues | null {
    return this.#current;
  }

  /** Never another projector's: the selection may have moved since. */
  get #current(): PanelValues | null {
    return this.#data?.projector === this.projector ? this.#data : null;
  }

  /** [part] is on screen, until the returned function is called. */
  show(part: ShownValues): () => void {
    untrack(() => (this.#parts = [...this.#parts, part]));
    return () => {
      untrack(() => (this.#parts = this.#parts.filter((p) => p !== part)));
    };
  }

  /** The effect of this state: every change of the wish comes by here. */
  follow(): void {
    const { projector } = this.#wish;
    if (session.role !== 'operator') this.#refused = false;
    untrack(() => {
      if (projector !== this.#followed) {
        this.#followed = projector;
        // What was known of it may be old by the time it is shown again.
        this.#data = null;
        this.#failed = false;
        this.#again = true;
      }
      this.#pump();
    });
  }

  /** The other effect: what is waited for, and since when. */
  followWaits(): void {
    const { projector, items } = this.#unheard;
    untrack(() => {
      if (projector !== this.#waitsFor) this.#since.clear();
      this.#waitsFor = projector;
      const now = performance.now();
      this.#since = new Map(items.map((id) => [id, this.#since.get(id) ?? now]));
      this.#countWaits();
    });
  }

  #countWaits(): void {
    clearTimeout(this.#slowTimer);
    const now = performance.now();
    const slow: string[] = [];
    let next = Infinity;
    for (const [id, since] of this.#since) {
      const left = since + SLOW_MS - now;
      if (left <= 0) slow.push(id);
      else next = Math.min(next, left);
    }
    if (next !== Infinity) this.#slowTimer = setTimeout(() => this.#countWaits(), next);
    const before = this.#slow;
    if (slow.length === 0 && before.items.length === 0) return;
    this.#slow = { projector: this.#waitsFor, items: slow, lens: false };
  }

  visibility(): void {
    this.#visible = document.visibilityState !== 'hidden';
  }

  // What the stream says.

  began(): void {
    clearTimeout(this.#older);
    this.#older = setTimeout(() => (this.#offered = false), OLDER_APP_MS);
  }

  stream(d: StreamEvent): void {
    this.ended();
    this.#stream = d.id;
    this.#renewMs = d.renewWithin * 1000;
    this.#offered = true;
    this.#refused = false;
    this.#again = true;
    this.#pump();
  }

  values(d: PanelValues): void {
    this.#take(d);
  }

  access(): void {
    this.#refused = false;
    this.#over = false;
    this.#again = true;
    this.#pump();
  }

  /** The values go with the stream: nobody says any more that they still hold. */
  ended(): void {
    clearTimeout(this.#timer);
    clearTimeout(this.#older);
    this.#stream = null;
    this.#revision = -1;
    this.#over = false;
    this.#asked = null;
    this.#again = false;
    this.#data = null;
    this.#failed = false;
    this.#late = false;
    this.#abort?.abort();
    this.#abort = null;
  }

  /** Signed out: the next sign-in's stream says anew what the app can do. */
  reset(): void {
    this.ended();
    this.#offered = false;
    this.#refused = false;
  }

  /** Sends the newest wish once the request before it is done. */
  #pump(): void {
    if (this.#busy) return;
    this.#busy = true;
    // After the change that calls for it: a part that is drawn anew leaves and
    // comes back within one.
    void Promise.resolve().then(async () => {
      for (let wish = this.#next(); wish; wish = this.#next()) await this.#ask(wish);
      this.#busy = false;
    });
  }

  #next(): Wish | null {
    if (this.#stream === null || this.#over || this.#refused) return null;
    if (session.role !== 'operator') {
      // The app let go of it with the lock.
      this.#asked = null;
      return null;
    }
    const wish = this.#wish;
    if (wish.projector === null) return this.#asked === null ? null : wish;
    return this.#again || JSON.stringify(wish) !== this.#asked ? wish : null;
  }

  async #ask(wish: Wish): Promise<void> {
    const stream = this.#stream as string;
    const abort = new AbortController();
    this.#abort = abort;
    this.#again = false;
    this.#asked = wish.projector === null ? null : JSON.stringify(wish);
    clearTimeout(this.#timer);
    this.#timer = setTimeout(() => (this.#late = true), LATE_MS);
    try {
      const answer = await api.panelValues(
        { stream, projector: wish.projector, items: [...wish.items], lens: wish.lens },
        abort.signal,
      );
      if (abort.signal.aborted) return;
      this.#answered(wish, answer.projector === null);
      this.#take(answer, true);
      // A projector the app does not have is not asked for again and again.
      if (answer.projector !== null) this.#askAgainIn(this.#renewMs / 2);
    } catch (e) {
      if (abort.signal.aborted) return;
      this.#answered(wish, true);
      this.#data = null;
      if (!(e instanceof ApiError) || e.status >= 500) {
        if (wish.projector !== null) this.#askAgainIn(RETRY_MS);
      } else if (e.status === 409) {
        this.#over = true;
      } else {
        this.#refused = true;
      }
    }
  }

  /** The request for [wish] is over; [failed]: it brings no value. */
  #answered(wish: Wish, failed: boolean): void {
    clearTimeout(this.#timer);
    this.#late = false;
    // It says nothing about a projector that was selected meanwhile.
    this.#failed = failed && wish.projector === this.#wish.projector;
  }

  #askAgainIn(ms: number): void {
    this.#timer = setTimeout(() => {
      this.#again = true;
      this.#pump();
    }, ms);
  }

  /** [answer]: it is the reply to a request, not an event. */
  #take(d: PanelValues, answer = false): void {
    if (d.revision <= this.#revision) return;
    if (d.projector === null) {
      this.#revision = d.revision;
      if (this.#data === null) return;
      this.#data = null;
      if (answer) return;
      // Nothing is read for this tab any more, though it shows values: it was
      // late with its request, or the projector has gone. The reply tells.
      this.#again = true;
      this.#pump();
    } else if (d.projector === this.#wish.projector) {
      this.#revision = d.revision;
      this.#data = d;
    }
  }
}

export const panelValues = new PanelValuesState();
live.onValues(panelValues);
session.onSignedOut(() => panelValues.reset());
document.addEventListener('visibilitychange', () => panelValues.visibility());
$effect.root(() => {
  $effect(() => panelValues.follow());
  $effect(() => panelValues.followWaits());
});
