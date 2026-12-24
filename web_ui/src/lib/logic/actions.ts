import type {
  Action,
  ConfirmWhen,
  Confirmations,
  DispatchResult,
  LensAxis,
  PanelItem,
} from '../api/types';
import { type PanelPress, panelSendText } from './panel';

export type LensSpeed = 'slow' | 'normal' | 'fast';

/** A press on a panel item: the server finds the command in the app's panel. */
export type PanelAction = Extract<Action, { panel: unknown }>;
/** Every other action: the control panel's own commands. */
export type ControlAction = Exclude<Action, PanelAction>;

export const act = {
  /** [press]: what the item is given, by its kind; none for an action or a raw item. */
  panel: (item: string, press?: PanelPress): PanelAction => ({
    panel:
      press === undefined
        ? { item }
        : typeof press === 'string'
          ? { item, option: press }
          : { item, ...press },
  }),
  power: (on: boolean): ControlAction => ({ power: on ? 'on' : 'off' }),
  shutter: (open: boolean): ControlAction => ({ shutter: open ? 'open' : 'close' }),
  /** Each projector flips its own shutter: the open ones close, the closed ones open. */
  shutterToggle: (): ControlAction => ({ shutter: 'toggle' }),
  testPattern: (code: string): ControlAction => ({ testPattern: code }),
  osd: (on: boolean): ControlAction => ({ osd: on ? 'on' : 'off' }),
  input: (code: string): ControlAction => ({ input: code }),
  lensCalibration: (code: string): ControlAction => ({ lensCalibration: code }),
  lensHome: (): ControlAction => ({ lens: 'home' }),
  /** The app's own Lens lock: nothing goes to the projectors. */
  lensLock: (locked: boolean): ControlAction => ({ lensLock: locked }),
  /** `plus` = right / up / far / in. */
  lensStep: (axis: LensAxis, plus: boolean, speed: LensSpeed): ControlAction => ({
    lens: axis,
    dir: plus ? '+' : '-',
    speed,
  }),
};

/** What [a] gave its item: the way back from [act.panel]. */
export function pressOf(a: PanelAction): PanelPress {
  const { option, value, step } = a.panel;
  if (value !== undefined) return { value };
  return step !== undefined ? { step } : option;
}

export const isLensStep = (a: Action): boolean => 'dir' in a;

export interface Confirmation {
  /** What the dialog asks, and the only thing it says about the action: "Close the shutter on 5 projectors?". */
  question: string;
  confirmLabel: string;
  /** Red confirm button: standby, shutter close and toggle. */
  danger: boolean;
  /** A short line under the question, for the lens moves and a shutter toggle on several. */
  warning: string | null;
  /** IPs of the selected projectors the search or a filter hides; they get it too. */
  hidden: readonly string[];
}

/** The groups of commands the app lets the operator choose for; see `Confirmations`. */
export type ConfirmGroup = Exclude<keyof Confirmations, 'askWhenHidden'>;

/** Until the app has said what to ask: every group asks, so nothing goes out unconfirmed. */
export const ASK_EVERYTHING: Confirmations = {
  power: 'always',
  shutter: 'always',
  lensHome: 'always',
  lensSteps: 'always',
  testPattern: 'always',
  input: 'always',
  customCommands: 'always',
  askWhenHidden: true,
};

/**
 * Whether a command to [count] projectors, [hidden] of them out of sight
 * (a search or filter), asks first. The same rule as the app's: nothing to
 * send never asks, hidden targets ask while [askWhenHidden] is on even for
 * `never`, otherwise `twoOrMore` asks for more than one projector.
 */
export function shouldConfirm(
  when: ConfirmWhen,
  count: number,
  hidden: number,
  askWhenHidden: boolean,
): boolean {
  if (count === 0) return false;
  if (hidden > 0 && askWhenHidden) return true;
  return when === 'always' || (when === 'twoOrMore' && count > 1);
}

/** The group [a] belongs to, or null for what no group covers (OSD, Lens lock). */
export function confirmGroupOf(a: ControlAction): ConfirmGroup | null {
  if ('power' in a) return 'power';
  if ('shutter' in a) return 'shutter';
  if ('testPattern' in a) return 'testPattern';
  if ('input' in a) return 'input';
  if ('lensCalibration' in a) return 'lensHome';
  if ('lens' in a) return isLensStep(a) ? 'lensSteps' : 'lensHome';
  return null;
}

/** "1 projector" / "5 projectors". */
export const projectorCount = (n: number): string => `${n} projector${n === 1 ? '' : 's'}`;

/** A dispatch result in a few words, without names (models repeat; a phone's toast stays small). */
export interface DispatchToast {
  text: string;
  ok: boolean;
  /** Nothing went wrong but lens-locked projectors left out, which the lock button already shows. */
  onlyLensLocked: boolean;
}

/**
 * `Lens Shift H: 1/6 OK, 5 lens locked`, `Shutter Close: 3/4 OK, 1 skipped`,
 * and for a panel item `QPD On: 21/21 OK`.
 * The app names the skips for Lens lock; the rest are not supported or not connected.
 */
export function dispatchToast(r: DispatchResult): DispatchToast {
  const locked = r.lensLocked?.length ?? 0;
  const other = r.skipped.length - locked;
  const parts = [`${r.ok}/${r.total} OK`];
  if (r.failed.length > 0) parts.push(`${r.failed.length} failed`);
  if (other > 0) parts.push(`${other} skipped`);
  if (locked > 0) parts.push(`${locked} lens locked`);
  return {
    text: `${r.label}: ${parts.join(', ')}`,
    ok: r.failed.length === 0 && r.skipped.length === 0,
    onlyLensLocked: r.failed.length === 0 && other === 0 && locked > 0,
  };
}

/**
 * The dialog for [a] sent to [count] projectors, or null when the app's
 * policy says to send without asking. A command in a group asks by that
 * group's choice; OSD and Lens lock belong to none, so they ask only for
 * [hidden] targets, while the policy's switch is on. [codeLabel] names a
 * pattern / input / calibration code from the config lists.
 *
 * A lens step asks here every time the rule says so; asking only once per
 * set of targets is the caller's business (`ControlState`).
 */
export function confirmationFor(
  a: ControlAction,
  count: number,
  codeLabel: (code: string) => string,
  hidden: readonly string[],
  policy: Confirmations,
): Confirmation | null {
  const group = confirmGroupOf(a);
  const when = group === null ? 'never' : policy[group];
  if (!shouldConfirm(when, count, hidden.length, policy.askWhenHidden)) return null;
  return { ...describe(a, count, codeLabel), hidden };
}

/**
 * The dialog for pressing [item] with [press] on [count] projectors, or null
 * when the policy says to send. The item's group decides, as for the control
 * panel's own commands; a dangerous item asks whatever the group says, with a
 * red button. The question names the item and what it is given:
 * `Picture mode: Cinema on 12 projectors?`.
 */
export function panelConfirmationFor(
  item: PanelItem,
  press: PanelPress,
  count: number,
  hidden: readonly string[],
  policy: Confirmations,
): Confirmation | null {
  const when = item.dangerous ? 'always' : policy[item.confirm];
  if (!shouldConfirm(when, count, hidden.length, policy.askWhenHidden)) return null;
  const { what, confirmLabel } = panelSendText(item, press);
  const moves = item.confirm === 'lensHome' || item.confirm === 'lensSteps';
  return {
    question: `${what}${count > 1 ? ` on ${count} projectors` : ''}?`,
    confirmLabel,
    danger: item.dangerous,
    warning: moves ? 'The lens will move.' : null,
    hidden,
  };
}

function describe(
  a: ControlAction,
  count: number,
  codeLabel: (code: string) => string,
): Omit<Confirmation, 'hidden'> {
  const many = count > 1;
  const on = many ? ` on ${count} projectors` : '';
  const ask = (question: string, confirmLabel: string, extra?: Partial<Confirmation>) => ({
    question,
    confirmLabel,
    danger: false,
    warning: null,
    ...extra,
  });

  if ('power' in a) {
    return a.power === 'on'
      ? ask(many ? `Power on ${count} projectors?` : 'Power on the projector?', 'Power on')
      : ask(
          many ? `Put ${count} projectors in standby?` : 'Put the projector in standby?',
          'Standby',
          { danger: true },
        );
  }
  if ('shutter' in a) {
    if (a.shutter === 'toggle') {
      return ask(`Toggle the shutter${on}?`, 'Toggle shutter', {
        danger: true,
        warning: many ? 'Open shutters close, closed ones open.' : null,
      });
    }
    return a.shutter === 'open'
      ? ask(`Open the shutter${on}?`, 'Open shutter')
      : ask(`Close the shutter${on}?`, 'Close shutter', { danger: true });
  }
  if ('lensCalibration' in a) {
    return ask(`Run lens calibration (${codeLabel(a.lensCalibration)})${on}?`, 'Calibrate', {
      warning: 'The lens runs through its whole range.',
    });
  }
  if ('testPattern' in a) {
    return a.testPattern === 'OTS:00'
      ? ask(`Turn the test pattern off${on}?`, 'Turn off')
      : ask(`Show ${codeLabel(a.testPattern)}${on}?`, 'Show');
  }
  if ('input' in a) {
    const input = codeLabel(a.input);
    return ask(
      many ? `Switch ${count} projectors to ${input}?` : `Switch the input to ${input}?`,
      'Switch',
    );
  }
  if ('osd' in a) {
    return ask(`Turn the OSD ${a.osd}${on}?`, a.osd === 'on' ? 'Turn on' : 'Turn off');
  }
  if ('lensLock' in a) {
    return a.lensLock ? ask(`Lock the lens${on}?`, 'Lock') : ask(`Unlock the lens${on}?`, 'Unlock');
  }
  return isLensStep(a)
    ? ask(`Move the lens${on}?`, 'Move lens')
    : ask(`Move the lens to home${on}?`, 'Move to home', { warning: 'The lens will move.' });
}
