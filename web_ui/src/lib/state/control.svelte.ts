import { api, ApiError } from '../api/client';
import type { Action, DispatchResult, Panel, PanelItem } from '../api/types';
import {
  act,
  type Confirmation,
  type ControlAction,
  confirmationFor,
  dispatchToast,
  isLensStep,
  panelConfirmationFor,
  pressOf,
} from '../logic/actions';
import {
  panelItem,
  type PanelPress,
  panelPressValid,
  panelToastLabel,
  pressNotOn,
  takesPanel,
} from '../logic/panel';
import { projectorLabel } from '../logic/preview';
import { commandPanel } from './commandPanel.svelte';
import { confirmations } from './confirmations.svelte';
import { selection } from './selection.svelte';
import { session } from './session.svelte';
import { view } from './view.svelte';

interface Pending {
  action: Action;
  ids: string[];
  /** Those of [ids] the press reaches: the ones the dialog asks about. */
  takers: string[];
  confirmation: Confirmation;
  /** Model and address of the one projector the dialog is about; null for several. */
  projector: string | null;
  /** A lens step: approving it lets the next ones for these targets go unasked. */
  arms: boolean;
  /** Called once the press is sent, or is not going to be. */
  done: () => void;
}

const PANEL_CHANGED = 'Not sent, the panel has changed';

/** The same set of targets, whatever order they were picked in. */
const setKey = (ids: readonly string[]): string => JSON.stringify([...ids].sort());

export interface Toast {
  text: string;
  ok: boolean;
}

/** Sends operator actions to the selection, via the confirm dialog when the rules ask. */
class ControlState {
  pending = $state<Pending | null>(null);
  toast = $state<Toast | null>(null);
  #toastTimer: ReturnType<typeof setTimeout> | undefined;
  /**
   * The set of targets the operator approved lens steps for, and the policy
   * version it was approved under. Lens steps repeat too fast to ask every
   * time, so they ask once per set; a changed policy asks again.
   */
  #armed: { key: string; version: number } | null = null;

  /**
   * Sends [action] to the selection, or opens the confirm dialog first when
   * the policy asks. Returns whether the command went out, so a held lens
   * button knows to stop repeating once a dialog took over. [codeLabel] names
   * a pattern / input / lens code in the confirm question.
   */
  request(action: ControlAction, codeLabel: (code: string) => string): boolean {
    return this.#ask(action, (count, hidden) =>
      confirmationFor(action, count, codeLabel, hidden, confirmations.value),
    );
  }

  /**
   * Presses a panel [item] for the selection with [press] (by the item's
   * kind), asking first by the item's group, or always for a dangerous one.
   * An item of the lens step group asks once per set of targets, as the lens
   * buttons do and as the app does. The dialog counts and names only the
   * projectors the press reaches; the app skips the others and logs why.
   * [hold] runs when the press is asked about or sent, and what it returns
   * once that is over: until then the control goes on showing what it sends.
   */
  requestPanel(item: PanelItem, press?: PanelPress, hold?: () => () => void): boolean {
    const series = commandPanel.data?.series ?? {};
    const notOn = pressNotOn(item, press);
    return this.#ask(
      act.panel(item.id, press),
      (count, hidden) => panelConfirmationFor(item, press, count, hidden, confirmations.value),
      item.confirm === 'lensSteps' && !item.dangerous,
      (id) => takesPanel(series, id, notOn),
      hold,
    );
  }

  #ask(
    action: Action,
    confirmationOf: (count: number, hidden: readonly string[]) => Confirmation | null,
    arms = isLensStep(action),
    takes: (id: string) => boolean = () => true,
    hold: () => () => void = () => () => {},
  ): boolean {
    // One question at a time: a held lens button keeps pressing behind it.
    if (this.pending) return false;
    const ids = selection.projectors.map((p) => p.id);
    if (ids.length === 0) return false;
    const reached = selection.projectors.filter((p) => takes(p.id));
    const takers = reached.map((p) => p.id);
    // With none reached there is nothing to ask about.
    if (takers.length === 0 || (arms && this.#isArmed(takers))) {
      void this.#send(action, ids, hold());
      return true;
    }
    const hidden = view.hiddenSelected.filter((p) => takes(p.id)).map((p) => p.ip);
    const confirmation = confirmationOf(takers.length, hidden);
    if (!confirmation) {
      void this.#send(action, ids, hold());
      return true;
    }
    const one = reached.length === 1 ? reached[0] : undefined;
    this.pending = {
      action,
      ids,
      takers,
      confirmation,
      projector: one ? projectorLabel(one.name, one.ip) : null,
      arms,
      done: hold(),
    };
    return false;
  }

  confirm(): void {
    const p = this.pending;
    this.pending = null;
    if (!p) return;
    // The step of the press that opened the dialog goes out once; the next
    // ones, for the same targets, no longer ask.
    if (p.arms) this.#armed = { key: setKey(p.takers), version: confirmations.version };
    // Only those the dialog named get it: a model read while it was open may
    // have made another one take the item.
    const named = p.takers.length < p.ids.length ? p.takers : undefined;
    void this.#send(p.action, p.ids, p.done, named);
  }

  /** Signed out: a dialog left open and an approval belong to that sign-in only. */
  reset(): void {
    this.cancel();
    this.#armed = null;
  }

  #isArmed(ids: readonly string[]): boolean {
    return this.#armed?.key === setKey(ids) && this.#armed.version === confirmations.version;
  }

  cancel(): void {
    const p = this.pending;
    this.pending = null;
    p?.done();
  }

  /**
   * The panel was fetched again: a dialog open for an item or option it no
   * longer has would send what the app has taken away, so it closes, with the
   * words a refused press gets.
   */
  panelFetched(panel: Panel): void {
    const a = this.pending?.action;
    if (!a || !('panel' in a)) return;
    if (panelPressValid(panel, a.panel.item, pressOf(a))) return;
    this.cancel();
    this.notify({ text: PANEL_CHANGED, ok: false });
  }

  async #send(action: Action, ids: string[], done: () => void, named?: string[]): Promise<void> {
    // Read before the await: the item as the page showed it when it was pressed.
    const pressed =
      'panel' in action && commandPanel.data
        ? panelItem(commandPanel.data, action.panel.item)
        : undefined;
    let result: DispatchResult;
    try {
      result = await api.act({ targets: ids, action, ...(named && { named }) });
    } catch (e) {
      if (!(e instanceof ApiError)) throw e;
      if (e.status === 409) {
        // The app changed the panel since this page drew it: nothing went
        // out, and what is on screen is the new panel by now.
        void commandPanel.refresh();
        this.notify({ text: PANEL_CHANGED, ok: false });
        return;
      }
      // 403/404: control was locked or switched off meanwhile; the access
      // event updates the page, this just explains why nothing happened.
      this.notify({ text: 'Not sent, control is locked', ok: false });
      return;
    } finally {
      done();
    }
    // The result's label is the app's own words for the log (`QPD: On`); the
    // toast names the press by what this page showed, like the other toasts
    // (`QPD On: 21/21 OK`).
    let label = result.label;
    let step = false;
    if ('panel' in action) {
      step = action.panel.step !== undefined;
      // A step the server dropped on every projector, the last one still
      // going: nothing went out, so nothing is said, as for a lens step.
      if (step && result.total === 0) return;
      if (pressed) label = panelToastLabel(pressed, pressOf(action));
    }
    const toast = dispatchToast({ ...result, label });
    // A step is pressed again and again: only a problem is worth a toast, a
    // lens locked projector included.
    if (step && toast.ok) return;
    // A held lens button fires every few hundred ms; only a problem is worth
    // a toast, and a lens-locked projector left out isn't one: the lock
    // button already says part of the selection is locked.
    if (isLensStep(action) && (toast.ok || toast.onlyLensLocked)) return;
    this.notify({ text: toast.text, ok: toast.ok });
  }

  notify(t: Toast): void {
    this.toast = t;
    clearTimeout(this.#toastTimer);
    this.#toastTimer = setTimeout(() => (this.toast = null), t.ok ? 3500 : 7000);
  }
}

export const control = new ControlState();
session.onSignedOut(() => control.reset());
commandPanel.onFetched((panel) => control.panelFetched(panel));
