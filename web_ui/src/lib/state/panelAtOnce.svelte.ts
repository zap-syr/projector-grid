import { untrack } from 'svelte';

import { Unreachable } from '../api/client';
import type { DispatchResult, PanelItem, PanelSentEvent } from '../api/types';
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
  /** The item's entry: all items of one entry send the same command. */
  entry: string;
  run: Run;
  /** Another stream began while it was under way: what got through meanwhile is not known. */
  away: boolean;
  /** A later press of the item for the same selection has the row. */
  followed: boolean;
}

/** The numbers of one entry that are under way together, one behind the other. */
interface Run {
  /** The highest count the page knew of when the first of them set out. */
  from: number;
  /** By item id: the numbers it has sent in this run. */
  own: Record<string, number[]>;
}

/** A number of an item that was sent and that a projector got. */
interface Reached extends Pick<Underway, 'value' | 'entry' | 'projector'> {
  /**
   * The count of its reply: a number that the app counts higher got through
   * after it. Null with an app that does not tell of them.
   */
  after: number | null;
  /** [Run.from] of its run, and the numbers the item sent in it. */
  from: number;
  own: readonly number[];
}

/**
 * How long a request may take: the app gives a projector that does not answer
 * 14.2 s (4 s for the connection, 5 s for each of two replies, 0.2 s for the
 * close). It sends to [APP_BATCH] of them together, then to the next ones.
 */
const ANSWER_MS = 20_000;
const APP_BATCH = 100;

const heardAs = (entry: string, projector: string): string => JSON.stringify([entry, projector]);

/**
 * The numbers of the panel that are sent at once, without a send button: what
 * they show while several projectors are selected or the value cannot be asked,
 * and what is on its way.
 *
 * Kept here and not by the row: one drawn anew (another page, the search) must
 * not send a second command beside the first, and still shows the number. With
 * one projector selected and a value to ask of it, its number is in
 * `panelPicks`, as with a send button. The app has the same
 * (`panel_at_once_provider.dart`).
 *
 * A row that shows no projector's own value (several selected, or nothing to
 * ask) lets go of its number once another one got to a selected projector,
 * from wherever it was sent: a step must not be counted from a number that
 * they do not have any more. The app tells of every number that got
 * through (`panelSent`), counted, and the reply to a press has the count by
 * then. The two come on two connections, so a run of numbers is judged when it
 * is over and all that was counted by its reply has been heard. Another one is
 * one that the item did not send in that run, or any after its reply.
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
  #reached = $state.raw<Readonly<Record<string, Reached>>>({});
  /** By item id: the number that the row has let go of last. */
  #letGone = new Map<string, number>();
  /** The last number that the app told of, by [heardAs] its entry and projector. */
  #heard = new Map<string, PanelSentEvent>();
  /**
   * The highest count that has come with an event, and with a reply. The events
   * come in the order of their counts: up to [#seen] none is still to come.
   */
  #seen = 0;
  #replied = 0;
  #underway = $state.raw<readonly Underway[]>([]);
  /** By the entry of the item: two items of one entry send the same command. */
  #queues = new Map<string, LatestQueue<string>>();
  /** The requests that are out. */
  #requests = new Set<AbortController>();

  /** The number of item [id] for the present selection, or null. */
  number(id: string): AtOnceNumber | null {
    const value = this.#for === this.selection ? this.#numbers[id] : undefined;
    if (value === undefined) return null;
    return { value, sent: this.sending(id) || this.#reached[id]?.value === value };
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
    this.#letGone.clear();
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
      entry: item.entry ?? item.id,
      // Until its turn in the queue is asked for.
      run: { from: 0, own: {} },
      away: false,
      followed: false,
    };
    const at = new Map(selection.projectors.map((p) => [p.id, p.ip]));
    const before = this.number(item.id)?.value ?? null;
    const show = (number: number | null) => {
      if (this.selection === pressed.selection) this.#put(item.id, number);
    };
    let went = false;

    control.requestAtOnce(item, value, {
      hold: () => {
        this.#letGone.delete(item.id);
        if (projector === null) {
          show(value);
        } else {
          panelPicks.beginEdit(projector, item.id);
          pressed.release = panelPicks.hold(projector, item.id, value);
        }
        return () => {
          pressed.release();
          if (went) return;
          // Cancelled: the row is as it was before the press, without a number
          // that it has let go of while the question was open.
          if (projector === null) show(this.#letGone.get(item.id) === before ? null : before);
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
    send: (signal: AbortSignal) => Promise<DispatchResult | null>,
  ): Promise<void> {
    const { entry } = pressed;
    const queue = this.#queues.get(entry) ?? new LatestQueue();
    this.#queues.set(entry, queue);
    pressed.run = this.#running(entry, pressed.selection)?.run ?? {
      from: Math.max(this.#seen, this.#replied),
      own: {},
    };
    for (const u of this.#underway) {
      if (u.item === item.id && u.selection === pressed.selection) u.followed = true;
    }
    this.#underway = [...this.#underway, pressed];
    const since = Date.now();
    let result: DispatchResult | null = null;
    try {
      await queue.add(key, async () => {
        const now = commandPanel.data && panelItem(commandPanel.data, item.id);
        if (!now || commandMake(now) !== commandMake(item)) return;
        if (pressed.project !== live.projectEvents) return;
        // The computer or the phone slept, which stops the timers too.
        if (Date.now() - since > within) return;
        // It is this tab's own number from now on.
        commandPanel.keepNumber(item, pressed.value);
        (pressed.run.own[item.id] ??= []).push(pressed.value);
        const request = new AbortController();
        this.#requests.add(request);
        const late = setTimeout(() => request.abort(), within);
        const { projector } = pressed;
        const before = projector === null ? '' : panelPicks.word(item.id);
        try {
          result = await send(request.signal);
          if (
            result &&
            result.ok > 0 &&
            projector !== null &&
            pressed.selection === this.selection
          ) {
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
      this.#ended(pressed, result);
    }
  }

  /**
   * A number of [entry] that is under way for [selection], if there is one. One
   * from before the stream was lost is in no run any more.
   */
  #running(entry: string, selection: string): Underway | undefined {
    return this.#underway.find((u) => !u.away && u.entry === entry && u.selection === selection);
  }

  /** The send of a number is over; [result]: what came of it, null when nothing is known. */
  #ended(pressed: Underway, result: DispatchResult | null): void {
    const { item, value, entry, projector, run, away, followed } = pressed;
    // The count of an older reply may be of an app that has been started anew since.
    if (!away) this.#replied = Math.max(this.#replied, result?.seq ?? 0);
    if (pressed.selection !== this.selection || (away && followed)) return;
    const rest = Object.entries(this.#reached).filter(([other]) => other !== item);
    const reached: [string, Reached][] = [];
    if (result && result.ok > 0) {
      const after = result.seq ?? null;
      const own = run.own[item] ?? [];
      reached.push([item, { value, entry, projector, after, from: run.from, own }]);
    }
    this.#reached = Object.fromEntries([...rest, ...reached]);
    // It cannot be judged, so it goes like those that had got there by then.
    if (away && projector === null && result?.seq !== undefined) this.#letGo(item);
    this.#judge();
  }

  /** A projector took a number, this tab's own included. */
  hear(sent: PanelSentEvent): void {
    this.#seen = Math.max(this.#seen, sent.seq);
    this.#heard.set(heardAs(sent.entry, sent.projector), sent);
    this.#judge();
  }

  /** A stream has begun: nothing is known of what got through while there was none. */
  missed(): void {
    // The app may count from the start again.
    this.#forget();
    for (const u of this.#underway) u.away = true;
    for (const [item, { projector, after }] of Object.entries(this.#reached)) {
      if (projector === null && after !== null) this.#letGo(item);
    }
  }

  #forget(): void {
    this.#heard.clear();
    this.#seen = 0;
    this.#replied = 0;
  }

  /**
   * Lets go of the numbers that another one replaced on a selected projector:
   * the last one it has taken since the run set out is not the row's, and not
   * one that the item sent in the run.
   */
  #judge(): void {
    for (const [item, reached] of Object.entries(this.#reached)) {
      const { value, entry, projector, after, from, own } = reached;
      // A row with a projector's own value shows what that one has.
      if (projector !== null || after === null) continue;
      if (this.#seen < after || this.#running(entry, this.selection)) continue;
      const replaced = selection.projectors.some((p) => {
        const last = this.#heard.get(heardAs(entry, p.id));
        if (last === undefined || last.seq <= from || last.value === value) return false;
        return last.seq > after || !own.includes(last.value);
      });
      if (replaced) this.#letGo(item);
    }
  }

  /** The row of [item] is as if nothing had been sent for this selection. */
  #letGo(item: string): void {
    const reached = this.#reached[item];
    if (!reached) return;
    this.#reached = Object.fromEntries(
      Object.entries(this.#reached).filter(([other]) => other !== item),
    );
    this.#letGone.set(item, reached.value);
    // A number that the row only shows, or a question is open for, stays.
    if (this.#numbers[item] === reached.value) this.#put(item, null);
  }

  /** Signed out: the numbers belong to that sign-in, as the approvals do. */
  reset(): void {
    this.#endAll();
    this.#numbers = {};
    this.#reached = {};
    this.#letGone.clear();
    this.#forget();
  }
}

export const panelAtOnce = new PanelAtOnceState();
session.onSignedOut(() => panelAtOnce.reset());
live.onSent({ began: () => panelAtOnce.missed(), sent: (d) => panelAtOnce.hear(d) });
$effect.root(() => {
  $effect(() => panelAtOnce.follow());
});
