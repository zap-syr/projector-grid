import { untrack } from 'svelte';

import type { PanelItem } from '../api/types';
import { LatestQueue } from '../logic/latestQueue';
import { itemMake, panelItem, sendsAtOnce } from '../logic/panel';
import { commandPanel } from './commandPanel.svelte';
import { control } from './control.svelte';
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
  /** The projector whose value the row showed. */
  projector: string | null;
  /** Lets go of the pick that keeps it on the row. */
  release: () => void;
}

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
    JSON.stringify([session.projectName, ...selection.projectors.map((p) => [p.id, p.ip]).sort()]),
  );

  /** The app is there and lets this page send. */
  readonly #linked = $derived(live.connection === 'live' && session.role === 'operator');

  /** Whether a press counts at all; not while a question waits for its answer. */
  readonly open = $derived(
    this.#linked && selection.projectors.length > 0 && control.pending === null,
  );

  /** The selection that [#numbers] are for. */
  #for = $state('');
  /** By item id. */
  #numbers = $state.raw<Readonly<Record<string, AtOnceNumber>>>({});
  #underway = $state.raw<readonly Underway[]>([]);
  /** By the entry of the item: two items of one entry send the same command. */
  #queues = new Map<string, LatestQueue<string>>();

  /** The number of item [id] for the present selection, or null. */
  number(id: string): AtOnceNumber | null {
    return (this.#for === this.selection && this.#numbers[id]) || null;
  }

  /** Whether a number of item [id] that was pressed for the present selection is on its way. */
  sending(id: string): boolean {
    return this.#underway.some((u) => u.item === id && u.selection === this.selection);
  }

  /** The effect of this state: another selection, or the app is gone. */
  follow(): void {
    const { selection } = this;
    // Sent once it is back, it would come long after its press.
    if (!this.#linked) for (const queue of this.#queues.values()) queue.clear();
    untrack(() => {
      if (selection !== this.#for) this.#start(selection);
    });
  }

  #start(selection: string): void {
    this.#for = selection;
    this.#numbers = {};
    // The one projector may be the same id at another address.
    const items = commandPanel.data?.pages.flatMap((p) => p.cards).flatMap((c) => c.items) ?? [];
    panelPicks.drop(new Set(items.filter(sendsAtOnce).map((i) => i.id)));
    // What is still on its way for these projectors shows again.
    for (const u of this.#underway) if (u.selection === selection) this.#showUnderway(u);
  }

  #showUnderway(u: Underway): void {
    if (u.projector === null) {
      this.#put(u.item, { value: u.value, sent: true });
    } else {
      u.release();
      u.release = panelPicks.hold(u.projector, u.item, u.value);
    }
  }

  #put(id: string, number: AtOnceNumber | null): void {
    const rest = Object.entries(this.#numbers).filter(([other]) => other !== id);
    this.#numbers = Object.fromEntries(number === null ? rest : [...rest, [id, number]]);
  }

  /**
   * [item] shows [value], and nothing is sent. [projector]: the one whose value
   * the row shows as soon as it is known, or null.
   */
  show(item: PanelItem, value: number, projector: string | null): void {
    this.follow();
    if (projector === null) this.#put(item.id, { value, sent: false });
    else panelPicks.fill(projector, item.id, value);
  }

  /**
   * Sends [value] of [item] to the selection, asking first when the rules say
   * so. Behind the number of its entry that is on its way: of those that wait
   * only the last for the same projectors follows.
   *
   * It goes to the projectors it was pressed for, whatever is selected by then,
   * and to none that is gone or has another address; not at all when the app
   * has edited the item or is out of reach.
   */
  send(item: PanelItem, value: number, projector: string | null): void {
    this.follow();
    const pressed: Underway = {
      item: item.id,
      value,
      selection: this.selection,
      projector,
      release: () => {},
    };
    const at = new Map(selection.projectors.map((p) => [p.id, p.ip]));
    const before = this.number(item.id);
    const show = (number: AtOnceNumber | null) => {
      if (this.selection === pressed.selection) this.#put(item.id, number);
    };
    let went = false;

    control.requestAtOnce(item, value, {
      hold: () => {
        if (projector === null) {
          show({ value, sent: false });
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
        const key = JSON.stringify(takers.map((id) => [id, at.get(id)]).sort());
        void this.#deliver(item, pressed, key, () => {
          const here = live.projectors.filter((p) => at.get(p.id) === p.ip);
          return send(new Set(here.map((p) => p.id)));
        }).finally(done);
      },
    });
  }

  async #deliver(
    item: PanelItem,
    pressed: Underway,
    key: string,
    send: () => Promise<boolean>,
  ): Promise<void> {
    const entry = item.entry ?? item.id;
    const queue = this.#queues.get(entry) ?? new LatestQueue();
    this.#queues.set(entry, queue);
    this.#underway = [...this.#underway, pressed];
    let got = false;
    try {
      await queue.add(key, async () => {
        const now = commandPanel.data && panelItem(commandPanel.data, item.id);
        if (!now || itemMake(now) !== itemMake(item)) return;
        // It is this tab's own number from now on.
        commandPanel.keepNumber(item, pressed.value);
        got = await send().catch((e: unknown) => {
          // The network failed: like one that no projector got.
          if (e instanceof TypeError) return false;
          throw e;
        });
      });
    } finally {
      this.#underway = this.#underway.filter((u) => u !== pressed);
      // A later number of the item says for itself what comes of it.
      const last = pressed.selection === this.selection && !this.sending(item.id);
      if (!got && last && this.#numbers[item.id]?.sent) {
        this.#put(item.id, { value: pressed.value, sent: false });
      }
    }
  }

  /** Signed out: the numbers belong to that sign-in, as the approvals do. */
  reset(): void {
    this.#numbers = {};
  }
}

export const panelAtOnce = new PanelAtOnceState();
session.onSignedOut(() => panelAtOnce.reset());
$effect.root(() => {
  $effect(() => panelAtOnce.follow());
});
