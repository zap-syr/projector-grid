import type { Action, ConfirmWhen, Confirmations, DispatchResult, LensAxis } from '../api/types';

export type LensSpeed = 'slow' | 'normal' | 'fast';

export const act = {
  power: (on: boolean): Action => ({ power: on ? 'on' : 'off' }),
  shutter: (open: boolean): Action => ({ shutter: open ? 'open' : 'close' }),
  testPattern: (code: string): Action => ({ testPattern: code }),
  osd: (on: boolean): Action => ({ osd: on ? 'on' : 'off' }),
  input: (code: string): Action => ({ input: code }),
  lensCalibration: (code: string): Action => ({ lensCalibration: code }),
  lensType: (code: string): Action => ({ lensType: code }),
  lensHome: (): Action => ({ lens: 'home' }),
  /** The app's own Lens lock: nothing goes to the projectors. */
  lensLock: (locked: boolean): Action => ({ lensLock: locked }),
  /** `plus` = right / up / far / in. */
  lensStep: (axis: LensAxis, plus: boolean, speed: LensSpeed): Action => ({
    lens: axis,
    dir: plus ? '+' : '-',
    speed,
  }),
};

export const isLensStep = (a: Action): boolean => 'dir' in a;

export interface Confirmation {
  /** What the dialog asks, and the only thing it says about the action: "Close the shutter on 5 projectors?". */
  question: string;
  confirmLabel: string;
  /** Red confirm button: standby, shutter close. */
  danger: boolean;
  /** A short line under the question, for the lens moves. */
  warning: string | null;
  /** IPs of the selected projectors the search or a filter hides; they get it too. */
  hidden: readonly string[];
}

/** The groups of commands the app lets the operator choose for; see `Confirmations`. */
// `customCommands` is the app's Panel commands group: the page sends no panel
// command yet, so no action of the page belongs to it.
export type ConfirmGroup = Exclude<keyof Confirmations, 'askWhenHidden' | 'customCommands'>;

/** Until the app has said what to ask: every group asks, so nothing goes out unconfirmed. */
export const ASK_EVERYTHING: Confirmations = {
  power: 'always',
  shutter: 'always',
  lensHome: 'always',
  lensSteps: 'always',
  testPattern: 'always',
  input: 'always',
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

/** The group [a] belongs to, or null for what no group covers (lens type, OSD, Lens lock). */
export function confirmGroupOf(a: Action): ConfirmGroup | null {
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
 * `Lens Shift H: 1/6 OK, 5 lens locked`, `Shutter Close: 3/4 OK, 1 skipped`.
 * [lensLocked] tells a skip for Lens lock from one for offline or a wrong login.
 */
export function dispatchToast(
  r: DispatchResult,
  lensLocked: (id: string) => boolean,
): DispatchToast {
  const locked = r.skipped.filter((p) => lensLocked(p.id)).length;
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
 * group's choice; lens type, OSD and Lens lock belong to none, so they ask
 * only for [hidden] targets, while the policy's switch is on. [codeLabel]
 * names a pattern / input / lens code from the config lists.
 *
 * A lens step asks here every time the rule says so; asking only once per
 * set of targets is the caller's business (`ControlState`).
 */
export function confirmationFor(
  a: Action,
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

function describe(
  a: Action,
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
  if ('lensType' in a) {
    return ask(`Set the lens type to ${codeLabel(a.lensType)}${on}?`, 'Set');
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
