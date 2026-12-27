import { untrack } from 'svelte';

import { Unreachable } from '../api/client';
import type { PanelItem } from '../api/types';
import { LatestQueue } from '../logic/latestQueue';
import { commandMake, panelItem, sendsAtOnce } from '../logic/panel';
import { targetsKey } from '../logic/selection';
import { commandPanel } from './commandPanel.svelte';
import { control, NOT_SENT_UNREACHED } from './control.svelte';
import { live } from './live.svelte';
import { panelPicks } from './panelPicks.svelte';
import { selection } from './selection.svelte';
import { session } from './session.svelte';

/** The number a row shows while no single projector's value stands behind it. */
interface AtOnceNumber {
  value: number;
  /** Else it was only shown, or no projector got it. */
  sent: boolean;
}

/** A number on its way, or waiting for the one before it. */
interface Underway {
  item: string;
  value: number;
  /** What was selected when it was pressed, as [PanelAtOnceState.selection]. */
  selection: string;
  /** [live.projectEvents] at the press. */
  project: number;
  /** The projector whose value the row showed. */
  projector: string | null;
  /** Lets go of the pick that keeps it on the row. */
  release: () => void;
}

/**
 * How long a request may take: the app gives a projector that does not answer
 * 14.2 s (4 s for the connection, 5 s for each of two replies, 0.2 s for the
 * close). It sends to [APP_BATCH] of them together, then to the next ones.
 */
const ANSWER_MS = 20_000;
const APP_BATCH = 100;

/**
 * The numbers of the panel that are sent at once, without a send button: what
 * they show while several projectors are selected or the value cannot be asked,
 * and what is on its way.
 *
 * Kept here and not by the row: one drawn anew (another page, the search) must
 * not send a second command beside the first, and still shows the number. With
 * one projector selected its number is in `panelPicks`, as with a send button.
 * The app has the same (`panel_at_once_provider.dart`), and neither knows what
 * the other sends.
 */
class PanelAtOnceState {
  /**
   * The projectors a press is for, their addresses and project included: the
   * same id at another address is another projector.
   */
  readonly selection = $derived(
    JSON.stringify([session.projectName, live.projectEvents, targetsKey(selection.projectors)]),
  );

  /** The app is there and lets this page send. */
  readonly #linked = $derived(live.connection === 'live' && session.role === 'operator');

  /** Whether a press counts at all; not while a question waits for its answer. */
  readonly open = $derived(
    this.#linked && selection.projectors.length > 0 && control.pending === null,
  );

  /** The selection that [#numbers] and [#reached] are for. */
  #for = $state('');
  /** By item id. */
  #numbers = $state.raw<Readonly<Record<string, number>>>({});
  /** The number that was sent last of each item, when a projector got it. */
  #reached = $state.raw<Readonly<Record<string, number>>>({});
  #underway = $state.raw<readonly Underway[]>([]);
  /** By the entry of the item: two items of one entry send the same command. */
  #queues = new Map<string, LatestQueue<string>>();
  /** The requests that are out. */
  #requests = new Set<AbortController>();

  /** The number of item [id] for the present selection, or null. */
  number(id: string): AtOnceNumber | null {
    const value = this.#for === this.selection ? this.#numbers[id] : undefined;
    if (value === undefined) return null;
    return { value, sent: this.sending(id) || this.#reached[id] === value };
  }

  /** Whether a number of item [id] that was pressed for the present selection is on its way. */
  sending(id: string): boolean {
    return this.#underway.some((u) => u.item === id && u.selection === this.selection);
  }

  /** The effect of this state: another selection, or the app is gone. */
  follow(): void {
    const { selection } = this;
    if (!this.#linked) this.#endAll();
    untrack(() => {
      if (selection !== this.#for) this.#start(selection);
    });
  }

  /**
   * Nothing from before goes out any more: once the app is back it would come
   * long after its press. A request that is out ends too: it can hang in a
   * network that is gone, and the next press must not wait for it.
   */
  #endAll(): void {
    for (const queue of this.#queues.values()) queue.clear();
    this.#queues.clear();
    for (const request of this.#requests) request.abort();
  }

  #start(selection: string): void {
    this.#for = selection;
    this.#numbers = {};
    this.#reached = {};
    // The one projector may be the same id at another address.
    const items = commandPanel.data?.pages.flatMap((p) => p.cards).flatMap((c) => c.items) ?? [];
    panelPicks.drop(new Set(items.filter(sendsAtOnce).map((i) => i.id)));
    // What is still on its way for these projectors shows again.
    for (const u of this.#underway) if (u.selection === selection) this.#showUnderway(u);
  }

  #showUnderway(u: Underway): void {
    if (u.projector === null) {
      this.#put(u.item, u.value);
    } else {
      u.release();
      u.release = panelPicks.hold(u.projector, u.item, u.value);
    }
  }

  #put(id: string, value: number | null): void {
    const rest = Object.entries(this.#numbers).filter(([other]) => other !== id);
    this.#numbers = Object.fromEntries(value === null ? rest : [...rest, [id, value]]);
  }

  /**
   * [item] shows [value], and nothing is sent. [projector]: the one whose value
   * the row shows as soon as it is known, or null.
   */
  show(item: PanelItem, value: number, projector: string | null): void {
    this.follow();
    if (projector === null) this.#put(item.id, value);
    else panelPicks.fill(projector, item.id, value);
  }

  /**
   * Sends [value] of [item] to the selection, asking first when the rules say
   * so. Behind the number of its entry that is on its way: of those that wait
   * only the last for the same projectors follows.
   *
   * It goes to the projectors it was pressed for, whatever is selected by then,
   * and to none that is gone or has another address. Not at all when the
   * project or the item's command is another one by then, when the app was out
   * of reach, or long after its press.
   */
  send(item: PanelItem, value: number, projector: string | null): void {
    this.follow();
    const pressed: Underway = {
      item: item.id,
      value,
      selection: this.selection,
      project: live.projectEvents,
      projector,
      release: () => {},
    };
    const at = new Map(selection.projectors.map((p) => [p.id, p.ip]));
    const before = this.number(item.id)?.value ?? null;
    const show = (number: number | null) => {
      if (this.selection === pressed.selection) this.#put(item.id, number);
    };
    let went = false;

    control.requestAtOnce(item, value, {
      hold: () => {
        if (projector === null) {
          show(value);
        } else {
          panelPicks.beginEdit(projector, item.id);
          pressed.release = panelPicks.hold(projector, item.id, value);
        }
        return () => {
          pressed.release();
          if (went) return;
          // Cancelled: the row is as it was before the press.
          if (projector === null) show(before);
          else panelPicks.giveUpEdit(projector, item.id);
        };
      },
      go: (takers, send, done) => {
        went = true;
        if (this.selection === pressed.selection) {
          this.#showUnderway(pressed);
          panelPicks.endEdit(item.id);
        }
        const key = targetsKey(takers.map((id) => ({ id, ip: at.get(id) as string })));
        const within = ANSWER_MS * Math.max(1, Math.ceil(takers.length / APP_BATCH));
        void this.#deliver(item, pressed, key, within, (signal) => {
          const here = live.projectors.filter((p) => at.get(p.id) === p.ip);
          return send(new Set(here.map((p) => p.id)), signal);
        }).finally(done);
      },
    });
  }

  async #deliver(
    item: PanelItem,
    pressed: Underway,
    key: string,
    within: number,
    send: (signal: AbortSignal) => Promise<boolean>,
  ): Promise<void> {
    const entry = item.entry ?? item.id;
    const queue = this.#queues.get(entry) ?? new LatestQueue();
    this.#queues.set(entry, queue);
    this.#underway = [...this.#underway, pressed];
    const since = Date.now();
    let got = false;
    try {
      await queue.add(key, async () => {
        const now = commandPanel.data && panelItem(commandPanel.data, item.id);
        if (!now || commandMake(now) !== commandMake(item)) return;
        if (pressed.project !== live.projectEvents) return;
        // The computer or the phone slept, which stops the timers too.
        if (Date.now() - since > within) return;
        // It is this tab's own number from now on.
        commandPanel.keepNumber(item, pressed.value);
        const request = new AbortController();
        this.#requests.add(request);
        const late = setTimeout(() => request.abort(), within);
        const { projector } = pressed;
        const before = projector === null ? '' : panelPicks.word(item.id);
        try {
          got = await send(request.signal);
          if (got && projector !== null && pressed.selection === this.selection) {
            panelPicks.arrived(projector, item.id, pressed.value, before);
          }
        } catch (e) {
          if (!request.signal.aborted && !(e instanceof Unreachable)) throw e;
          // The network failed or nobody answers: like one that no projector
          // got, though that is not known. What waits does not follow it.
          queue.clear();
          // The row says so, unless it shows another selection by now.
          if (!request.signal.aborted && pressed.selection !== this.selection) {
            control.notify({ text: NOT_SENT_UNREACHED, ok: false });
          }
        } finally {
          clearTimeout(late);
          this.#requests.delete(request);
        }
      });
    } finally {
      this.#underway = this.#underway.filter((u) => u !== pressed);
      this.#ended(pressed, got);
    }
  }

  /** The send of a number is over; [got]: a projector got it. */
  #ended({ item, value, selection }: Underway, got: boolean): void {
    if (selection !== this.selection) return;
    const rest = Object.entries(this.#reached).filter(([other]) => other !== item);
    this.#reached = Object.fromEntries(got ? [...rest, [item, value]] : rest);
  }

  /** Signed out: the numbers belong to that sign-in, as the approvals do. */
  reset(): void {
    this.#endAll();
    this.#numbers = {};
    this.#reached = {};
  }
}

export const panelAtOnce = new PanelAtOnceState();
session.onSignedOut(() => panelAtOnce.reset());
$effect.root(() => {
  $effect(() => panelAtOnce.follow());
});
