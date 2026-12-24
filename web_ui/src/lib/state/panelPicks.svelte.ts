import { untrack } from 'svelte';

import type { Panel, PanelValue } from '../api/types';
import { panelPressValid } from '../logic/panel';
import { isCurrent, type PanelReading, sentOutcome } from '../logic/panelFace';
import { commandPanel } from './commandPanel.svelte';
import { panelValues } from './panelValues.svelte';

interface Pick {
  value: PanelReading;
  /** The projector got it; what came of it is not known yet, or it was not taken. */
  sent: boolean;
  /** It was only shown while the projector's number was not known, and gives way to it. */
  filler?: boolean;
  /** The reply to its request said that the projector got it, and the values do not yet. */
  arrived?: Arrival;
}

/** A pick that got there before the app's next word of its value. */
interface Arrival {
  /** The word there was when it did, as [PanelPicksState.word]. */
  word: string;
  /** None came within [WORD_MS]. */
  over: boolean;
}

/**
 * The app says at once what became of a number that got there, and holds an
 * event for 50 ms at most when it has just sent one. The rest is the network's.
 */
const WORD_MS = 1000;

/**
 * What was picked or typed in this browser tab for the one selected projector,
 * by item id, while the projector does not have it. The app is never told, and
 * its rules hold here too (`panel_picks_provider.dart`).
 *
 * A pick goes when the projector has it, when another projector is selected,
 * and, once it was sent, when the app lets go of what was sent. The tab's own
 * picks for no projector in particular are in `commandPanel`.
 */
class PanelPicksState {
  #projector: string | null = null;
  #picks = $state.raw<Record<string, Pick>>({});
  /** The items being edited, each with the pick it had before; null for none. */
  #before = new Map<string, Pick | null>();
  /** The sends under way, their questions included: their items stay as they are. */
  #holds = new Map<object, string>();

  /** The pick for item [id] of [projector], or null. */
  pick(projector: string, id: string): PanelReading | null {
    const pick = this.#picks[id];
    return pick && projector === this.#projector ? pick.value : null;
  }

  /** The effect of this state: another projector, or something new of this one. */
  follow(): void {
    const { projector } = panelValues;
    void panelValues.readings;
    untrack(() => {
      if (projector !== this.#projector) this.#start(projector);
      else this.#settle(this.#picks);
    });
  }

  #start(projector: string | null): void {
    this.#projector = projector;
    this.#picks = {};
    this.#before.clear();
    this.#holds.clear();
  }

  /**
   * [value] was chosen for item [id] while [projector] was the one selected.
   * Another one by now: the choice was not for it.
   */
  set(projector: string, id: string, value: PanelReading): void {
    this.#put(projector, id, { value, sent: false });
  }

  /** Item [id] shows [value] until [projector] says which number it has. */
  fill(projector: string, id: string, value: number): void {
    this.#put(projector, id, { value, sent: false, filler: true });
  }

  /** What the app says of item [id], to tell its next word from it. */
  word(id: string): string {
    return JSON.stringify(panelValues.value(id) ?? null);
  }

  /**
   * The app has answered that [projector] got the pick [value] of item [id],
   * whose [word] was [before] when it was sent. That counts until the next
   * word of the item, so it is not called unsent, nor sent again.
   */
  arrived(projector: string, id: string, value: PanelReading, before: string): void {
    if (this.pick(projector, id) !== value) return;
    const word = this.word(id);
    // The word about it can be faster than the reply.
    if (word !== before && sentOutcome(panelValues.value(id), value) !== undefined) return;
    const arrived: Arrival = { word, over: false };
    this.#put(projector, id, { value, sent: true, arrived });
    setTimeout(() => {
      const end = (pick: Pick) =>
        pick.arrived === arrived ? { ...pick, arrived: { word, over: true } } : pick;
      for (const [other, pick] of this.#before) if (pick) this.#before.set(other, end(pick));
      this.#settle(
        Object.fromEntries(Object.entries(this.#picks).map(([other, pick]) => [other, end(pick)])),
      );
    }, WORD_MS);
  }

  /** The words of the app about item [id] of [projector], with those of [arrived]. */
  value(projector: string, id: string): PanelValue | undefined {
    const value = panelValues.value(id);
    const pick = projector === this.#projector ? this.#picks[id] : undefined;
    if (!pick?.arrived) return value;
    const [option, number] =
      typeof pick.value === 'string' ? [pick.value, null] : [null, pick.value];
    if (this.#unheard(id)) {
      const outcome = panelValues.awaits(id) ? 'awaited' : 'notReadable';
      return { state: outcome, option: null, number: null, sent: { option, number, outcome } };
    }
    if (value === undefined || this.word(id) !== pick.arrived.word) return value;
    const lost = pick.arrived.over && value.state === 'notReadable';
    const outcome = lost ? 'notReadable' : 'awaited';
    return { ...value, sent: { option, number, outcome } };
  }

  #unheard(id: string): boolean {
    const value = panelValues.value(id);
    return value === undefined || (value.state === 'awaited' && value.sent === null);
  }

  #put(projector: string, id: string, pick: Pick | null): void {
    if (projector !== panelValues.projector) return;
    if (projector !== this.#projector) this.#start(projector);
    const rest = Object.entries(this.#picks).filter(([other]) => other !== id);
    this.#settle(Object.fromEntries(pick === null ? rest : [...rest, [id, pick]]));
  }

  /**
   * Item [id] starts to be changed, step by step: until [endEdit] the pick
   * from before is kept beside the new ones. It goes when it would have gone
   * without the edit, so [giveUpEdit] never brings back a pick that is done.
   */
  beginEdit(projector: string, id: string): void {
    if (projector !== panelValues.projector) return;
    if (projector !== this.#projector) this.#start(projector);
    this.#before.set(id, this.#picks[id] ?? null);
  }

  /** The change of item [id] is taken. */
  endEdit(id: string): void {
    this.#before.delete(id);
  }

  /** Item [id] is as if the edit had never begun. */
  giveUpEdit(projector: string, id: string): void {
    const before = this.#before.get(id);
    if (before === undefined) return;
    this.#before.delete(id);
    this.#put(projector, id, before);
  }

  /**
   * [value] of item [id] is being sent, or asked about: it stays on the
   * control whatever the projector answers meanwhile, until the returned
   * function is called. Null for [projector]: the item shows no one's value.
   */
  hold(projector: string | null, id: string, value: PanelReading): () => void {
    const token = {};
    if (projector === null || projector !== panelValues.projector) return () => {};
    if (projector !== this.#projector) this.#start(projector);
    this.#holds.set(token, id);
    const pick = this.#picks[id];
    // What came of it the last time says nothing about this one.
    if (pick?.value !== value || pick.filler || pick.arrived) this.set(projector, id, value);
    return () => {
      if (this.#holds.delete(token)) this.#settle(this.#picks);
    };
  }

  /** Drops the picks of the items [ids], and those from before their edits. */
  drop(ids: ReadonlySet<string>): void {
    for (const id of ids) this.#before.delete(id);
    this.#settle(Object.fromEntries(Object.entries(this.#picks).filter(([id]) => !ids.has(id))));
  }

  /** Drops the picks that mean nothing on [panel]: it was edited, or is another project's. */
  fitTo(panel: Panel): void {
    const fits = ([id, { value }]: [string, Pick]) =>
      panelPressValid(panel, id, typeof value === 'string' ? value : { value });
    this.#settle(Object.fromEntries(Object.entries(this.#picks).filter(fits)));
  }

  /** What [pick] of item [id] is by now; null when it is done. */
  #now(id: string, pick: Pick): Pick | null {
    const value = panelValues.value(id);
    if (pick.filler) return value?.state === 'known' ? null : pick;
    const sent = sentOutcome(value, pick.value) !== undefined;
    const held = [...this.#holds.values()].includes(id);
    const current = isCurrent(value, pick.value);
    if (pick.arrived && !current) {
      const { word, over } = pick.arrived;
      // There is none: the first one counts, however long it takes.
      if (this.#unheard(id)) {
        return word === '' ? pick : { ...pick, arrived: { word: '', over: false } };
      }
      const same = this.word(id) === word;
      if (same && (!over || held || value?.state === 'notReadable')) return pick;
    }
    if (!held && (current || (pick.sent && !sent))) return null;
    if (pick.arrived) return { value: pick.value, sent: true };
    return sent === pick.sent || !sent ? pick : { value: pick.value, sent };
  }

  /** Marks the picks of [picks] that were sent and drops those that are done. */
  #settle(picks: Record<string, Pick>): void {
    for (const [id, pick] of this.#before) if (pick) this.#before.set(id, this.#now(id, pick));
    const next: Record<string, Pick> = {};
    for (const [id, pick] of Object.entries(picks)) {
      const now = this.#now(id, pick);
      if (now) next[id] = now;
    }
    const ids = Object.keys(next);
    const same =
      ids.length === Object.keys(this.#picks).length &&
      ids.every((id) => next[id] === this.#picks[id]);
    if (!same) this.#picks = next;
  }
}

export const panelPicks = new PanelPicksState();
commandPanel.onFetched((panel) => panelPicks.fitTo(panel));
$effect.root(() => {
  $effect(() => panelPicks.follow());
});
