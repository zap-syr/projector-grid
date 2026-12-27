import { api, ApiError, Unreachable } from '../api/client';
import type { Action, DispatchResult, Panel, PanelItem } from '../api/types';
import {
  act,
  type Confirmation,
  type ConfirmGroup,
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
import { DOUBLE_CLICK_MS } from '../logic/pressGuard';
import { projectorLabel } from '../logic/preview';
import { targetsKey } from '../logic/selection';
import { commandPanel } from './commandPanel.svelte';
import { confirmations } from './confirmations.svelte';
import { live } from './live.svelte';
import { selection } from './selection.svelte';
import { session } from './session.svelte';
import { view } from './view.svelte';

interface Pending {
  action: Action;
  ids: string[];
  /** Those of [ids] the press reaches: the ones the dialog asks about. */
  takers: string[];
  /** The [targetsKey] of [takers] when the dialog opened: what an approval is for. */
  reach: string;
  confirmation: Confirmation;
  /** Model and address of the one projector the dialog is about; null for several. */
  projector: string | null;
  /** Approving it lets the next ones of this group for these targets go unasked; null for none. */
  arms: ConfirmGroup | null;
  send: Send;
  /** Called once the press is sent, or is not going to be. */
  done: () => void;
}

/** Sends a press to [ids], of which it reaches [takers]; [asked]: the dialog named those. */
type Send = (ids: string[], takers: string[], done: () => void, asked: boolean) => void;

/** How a press differs from one that is asked about and sent every time, to the whole selection. */
interface Way {
  /** The group whose approval for these targets it goes by, and gives. */
  arms?: ConfirmGroup | null;
  takes?: (id: string) => boolean;
  /** Runs when the press is asked about or sent; what it returns, once that is over. */
  hold?: () => () => void;
  send?: Send;
}

/** What happens to a number that is sent at once, see [ControlState.requestAtOnce]. */
export interface AtOnce {
  hold: () => () => void;
  /**
   * Its turn to go to [takers] has begun. [send] sends it to those of them
   * that are among [here], and answers what came of it, or null when nothing
   * went out; [signal] gives the request up. [done] is what [hold] returned.
   */
  go: (
    takers: readonly string[],
    send: (here: ReadonlySet<string>, signal: AbortSignal) => Promise<DispatchResult | null>,
    done: () => void,
  ) => void;
}

const PANEL_CHANGED = 'Not sent, the panel has changed';

export interface Toast {
  text: string;
  ok: boolean;
}

/** What a press says that did not get to the app. */
export const NOT_SENT_UNREACHED = 'Not sent, the app cannot be reached';

/** Sends operator actions to the selection, via the confirm dialog when the rules ask. */
class ControlState {
  pending = $state<Pending | null>(null);
  toast = $state<Toast | null>(null);
  #toastTimer: ReturnType<typeof setTimeout> | undefined;
  /** Goes up with every send that did not get to the app: a held button stops by it. */
  unreached = 0;
  /**
   * By confirmation group the set of targets that the operator approved it for,
   * and the policy version it was approved under. Lens steps and numbers that
   * are sent at once repeat too fast to ask every time, so they ask once per
   * set; a changed policy asks again. A yes counts for its own group alone, as
   * the app has a choice for each.
   */
  #armed = new Map<ConfirmGroup, { key: string; version: number }>();
  #answeredAt = -Infinity;

  /**
   * The app is away, and nothing else stands in the way of a press: one that
   * the control itself holds back says so, like one that did not get there.
   */
  readonly away = $derived(
    live.connection !== 'live' &&
      session.role === 'operator' &&
      selection.projectors.length > 0 &&
      this.pending === null,
  );

  notifyUnreached(): void {
    this.notify({ text: NOT_SENT_UNREACHED, ok: false });
  }

  /**
   * A dialog has just been answered: a press now is the second half of a
   * double click on its button.
   */
  get answeredJustNow(): boolean {
    return performance.now() - this.#answeredAt < DOUBLE_CLICK_MS;
  }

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
      {
        arms: item.confirm === 'lensSteps' && !item.dangerous ? 'lensSteps' : null,
        takes: (id) => takesPanel(series, id, notOn),
        hold,
      },
    );
  }

  /**
   * Sends the number [value] of a value [item] that has no send button to the
   * selection, asking first like [requestPanel], but once per set of targets
   * for all numbers of the item's group. The caller sends it (`state/panelAtOnce`):
   * it may have to wait for the number before it.
   */
  requestAtOnce(item: PanelItem, value: number, { hold, go }: AtOnce): boolean {
    const series = commandPanel.data?.series ?? {};
    const action = act.panel(item.id, { value });
    return this.#ask(
      action,
      (count, hidden) => panelConfirmationFor(item, { value }, count, hidden, confirmations.value),
      {
        arms: item.dangerous ? null : item.confirm,
        takes: (id) => takesPanel(series, id, item.notOn),
        hold,
        send: (ids, takers, done) =>
          go(
            takers,
            async (here, signal) => {
              const to = ids.filter((id) => here.has(id));
              const named = takers.filter((id) => here.has(id));
              if (named.length === 0) return null;
              // Only to those: another one may take the item by now.
              const only = named.length < to.length ? named : undefined;
              return this.#send(action, to, () => {}, only, signal);
            },
            done,
          ),
      },
    );
  }

  #ask(
    action: Action,
    confirmationOf: (count: number, hidden: readonly string[]) => Confirmation | null,
    {
      arms = isLensStep(action) ? 'lensSteps' : null,
      takes = () => true,
      hold = () => () => {},
      // Only those the dialog named get it: a model read while it was open may
      // have made another one take the item.
      send = (ids, takers, done, asked) =>
        void this.#send(
          action,
          ids,
          done,
          asked && takers.length < ids.length ? takers : undefined,
        ),
    }: Way = {},
  ): boolean {
    // One question at a time: a held lens button keeps pressing behind it.
    if (this.pending) return false;
    const ids = selection.projectors.map((p) => p.id);
    if (ids.length === 0) return false;
    const reached = selection.projectors.filter((p) => takes(p.id));
    const takers = reached.map((p) => p.id);
    const reach = targetsKey(reached);
    // With none reached there is nothing to ask about.
    if (takers.length === 0 || (arms !== null && this.#isArmed(arms, reach))) {
      send(ids, takers, hold(), false);
      return true;
    }
    const hidden = view.hiddenSelected.filter((p) => takes(p.id)).map((p) => p.ip);
    const confirmation = confirmationOf(takers.length, hidden);
    if (!confirmation) {
      send(ids, takers, hold(), false);
      return true;
    }
    const one = reached.length === 1 ? reached[0] : undefined;
    this.pending = {
      action,
      ids,
      takers,
      reach,
      confirmation,
      projector: one ? projectorLabel(one.name, one.ip) : null,
      arms,
      send,
      done: hold(),
    };
    return false;
  }

  confirm(): void {
    const p = this.pending;
    this.pending = null;
    if (!p) return;
    this.#answeredAt = performance.now();
    // The press that opened the dialog goes out once; the next ones, for the
    // same targets, no longer ask.
    if (p.arms !== null) {
      this.#armed.set(p.arms, { key: p.reach, version: confirmations.version });
    }
    p.send(p.ids, p.takers, p.done, true);
  }

  /**
   * Signed out, or another project: a dialog left open and the approvals
   * belong to that sign-in and that project only.
   */
  reset(): void {
    this.cancel();
    this.#answeredAt = -Infinity;
    this.#armed.clear();
  }

  #isArmed(group: ConfirmGroup, reach: string): boolean {
    const armed = this.#armed.get(group);
    return armed?.key === reach && armed.version === confirmations.version;
  }

  cancel(): void {
    const p = this.pending;
    this.pending = null;
    if (!p) return;
    this.#answeredAt = performance.now();
    p.done();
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

  /** What came of it, or null when the app refused it. [atOnce] is there for a number without a send button. */
  async #send(
    action: Action,
    ids: string[],
    done: () => void,
    named?: string[],
    atOnce?: AbortSignal,
  ): Promise<DispatchResult | null> {
    // Read before the await: the item as the page showed it when it was pressed.
    const pressed =
      'panel' in action && commandPanel.data
        ? panelItem(commandPanel.data, action.panel.item)
        : undefined;
    let result: DispatchResult;
    try {
      const request = { targets: ids, action, ...(named && { named }) };
      result = await (atOnce ? api.act(request, atOnce) : api.act(request));
    } catch (e) {
      // A number without a send button is named on its row, by the caller.
      if (e instanceof Unreachable && atOnce === undefined) {
        this.unreached++;
        this.notify({ text: NOT_SENT_UNREACHED, ok: false });
        return null;
      }
      if (!(e instanceof ApiError)) throw e;
      if (e.status === 409) {
        // The app changed the panel since this page drew it: nothing went
        // out, and what is on screen is the new panel by now.
        void commandPanel.refresh();
        this.notify({ text: PANEL_CHANGED, ok: false });
        return null;
      }
      // 403/404: control was locked or switched off meanwhile; the access
      // event updates the page, this just explains why nothing happened.
      this.notify({ text: 'Not sent, control is locked', ok: false });
      return null;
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
      if (step && result.total === 0) return result;
      if (pressed) label = panelToastLabel(pressed, pressOf(action));
    }
    const toast = dispatchToast({ ...result, label });
    // A step or a number without a send button is pressed again and again:
    // only a problem is worth a toast, a lens locked projector included.
    if ((step || atOnce !== undefined) && toast.ok) return result;
    // Nor are those that do not take the number: the line under it names them.
    if (atOnce && named && !result.failed.length) {
      if (result.skipped.every((s) => !named.includes(s.id))) return result;
    }
    // A held lens button fires every few hundred ms; only a problem is worth
    // a toast, and a lens-locked projector left out isn't one: the lock
    // button already says part of the selection is locked.
    if (isLensStep(action) && (toast.ok || toast.onlyLensLocked)) return result;
    this.notify({ text: toast.text, ok: toast.ok });
    return result;
  }

  notify(t: Toast): void {
    this.toast = t;
    clearTimeout(this.#toastTimer);
    this.#toastTimer = setTimeout(() => (this.toast = null), t.ok ? 3500 : 7000);
  }
}

export const control = new ControlState();
session.onSignedOut(() => control.reset());
session.onProjectReplaced(() => control.reset());
commandPanel.onFetched((panel) => control.panelFetched(panel));
