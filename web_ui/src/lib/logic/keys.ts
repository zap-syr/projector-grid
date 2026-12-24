import type { LensAxis } from '../api/types';
import { act, type ControlAction, type LensSpeed } from './actions';

/** The fields of a `KeyboardEvent` the page's shortcuts read. */
export interface KeyInput {
  key: string;
  code: string;
  ctrlKey: boolean;
  metaKey: boolean;
  shiftKey: boolean;
  altKey: boolean;
  repeat: boolean;
  defaultPrevented: boolean;
  isComposing?: boolean;
}

/** What the page is showing and who is pressing. */
export interface KeyContext {
  /** A Mac browser: Cmd is the primary key, Ctrl does nothing. */
  mac: boolean;
  /** Only an operator has keys; a viewer or a locked page has none. */
  operator: boolean;
  /** Focus is in a text field, or a dialog, menu, sheet or question is open. */
  blocked: boolean;
  /** Focus is on a button, link or box that Space itself presses. */
  onControl: boolean;
  /** How many projectors are selected. */
  selected: number;
  /** Alignment mode is on or being entered / left. */
  aligning: boolean;
  /** Alignment mode is being entered or left: its toggles are off. */
  alignBusy: boolean;
  /** The details of a projector are open (they take Esc first). */
  detailsOpen: boolean;
  /** The Map is the list view. */
  map: boolean;
  /**
   * The keyboard focus (not one a mouse press left) is on a control of the control panel: the
   * arrows are not the lens's there, nor `O` / `I` / `P` the shutter's, as on the app's control bar.
   */
  panelFocus: boolean;
}

export type KeyCommand =
  /** A bound key that does nothing now (a held key, a busy mode): the browser still must not see it. */
  | { kind: 'ignore' }
  | { kind: 'shutter'; open: boolean }
  | { kind: 'shutterToggle' }
  | { kind: 'lens'; axis: LensAxis; plus: boolean; speed: LensSpeed }
  | { kind: 'selectAll' }
  | { kind: 'deselectAll' }
  | { kind: 'selectGroup' }
  | { kind: 'focusSearch' }
  | { kind: 'toggleAlignment' }
  | { kind: 'details' }
  | { kind: 'mapFocus'; all: boolean }
  | { kind: 'alignStep'; by: -1 | 1 }
  | { kind: 'alignToggle'; op: 'showAll' | 'neighbours' }
  | { kind: 'exitAlignment' }
  | { kind: 'clearSelection' };

/** Mac browsers say so in `navigator.platform` / `userAgentData.platform` ("MacIntel", "macOS"). */
export const isMacPlatform = (platform: string): boolean => /mac/i.test(platform);

/**
 * What a dialog, menu, sheet or question leaves in the DOM while it is open: a modal dialog, a
 * menu or a listbox, or an element that marks itself (a popover with checkboxes). One selector, so
 * a new overlay only has to say what it is to keep the keys quiet behind it.
 */
export const OVERLAY_SELECTOR =
  '[aria-modal="true"], [role="menu"], [role="listbox"], [data-blocks-keys]';

const NON_TEXT_INPUTS = new Set([
  'button',
  'checkbox',
  'color',
  'file',
  'image',
  'radio',
  'reset',
  'submit',
]);

/** Where a key press goes to text: a text field, a select or an editable element. */
export function isTextTarget(t: EventTarget | null): boolean {
  if (t instanceof HTMLInputElement) return !NON_TEXT_INPUTS.has(t.type);
  return (
    t instanceof HTMLTextAreaElement ||
    t instanceof HTMLSelectElement ||
    (t instanceof HTMLElement && t.isContentEditable === true)
  );
}

const PRESSABLE =
  'button, a[href], summary, [role="button"], [role="checkbox"], [role="radio"], [role="menuitem"], [role="option"], input[type="checkbox"], input[type="radio"], input[type="button"]';

/** Space presses a focused button or box itself: the page's Space stays out of its way. */
export const isPressableTarget = (t: EventTarget | null): boolean =>
  t instanceof Element && t.closest(PRESSABLE) !== null;

// The app's keys: up and right are `+` (direction digit 0 of `VXX:LNSI3` / `VXX:LNSI2`), down and left `-` (1).
const ARROWS = new Map<string, { axis: LensAxis; plus: boolean }>([
  ['ArrowUp', { axis: 'shiftV', plus: true }],
  ['ArrowDown', { axis: 'shiftV', plus: false }],
  ['ArrowLeft', { axis: 'shiftH', plus: false }],
  ['ArrowRight', { axis: 'shiftH', plus: true }],
]);

/**
 * The letter of a key. A Latin key is itself; with another layout (Russian, Greek) the key is the
 * letter the physical key carries on a US keyboard, so `I` works wherever it sits.
 */
function letterOf(e: KeyInput): string {
  if (/^[a-z]$/i.test(e.key)) return e.key.toLowerCase();
  return e.code.startsWith('Key') ? e.code.slice(3).toLowerCase() : '';
}

const IGNORE: KeyCommand = { kind: 'ignore' };

/**
 * What a key press does on the page, or null when the page leaves it alone. The page's keys are
 * the app's, for an operator only: "primary" is Cmd on a Mac browser and Ctrl elsewhere, and the
 * other one does nothing.
 */
export function keyCommand(e: KeyInput, c: KeyContext): KeyCommand | null {
  if (e.defaultPrevented || e.isComposing || !c.operator || c.blocked || e.altKey) return null;
  if (c.mac ? e.ctrlKey : e.metaKey) return null;
  const primary = c.mac ? e.metaKey : e.ctrlKey;

  const arrow = ARROWS.get(e.key);
  if (arrow) {
    // A held arrow steps again, as in the app; the server drops a step while one is in flight.
    if (c.selected === 0 || c.panelFocus) return null;
    if (primary && e.shiftKey) return null;
    const speed: LensSpeed = primary ? 'slow' : e.shiftKey ? 'fast' : 'normal';
    return { kind: 'lens', ...arrow, speed };
  }

  if (e.key === 'Escape') return primary || e.shiftKey ? null : escape(e, c);
  return primary ? primaryKey(e, c) : plainKey(e, c);
}

function escape(e: KeyInput, c: KeyContext): KeyCommand | null {
  // Esc order: a menu (its own handler), the details (theirs), Alignment, the selection.
  if (c.detailsOpen) return null;
  if (c.aligning) {
    if (c.alignBusy) return null;
    return e.repeat ? IGNORE : { kind: 'exitAlignment' };
  }
  if (c.selected === 0) return null;
  // A held Esc that left Alignment must not go on to clear the selection.
  return e.repeat ? IGNORE : { kind: 'clearSelection' };
}

function primaryKey(e: KeyInput, c: KeyContext): KeyCommand | null {
  if (e.shiftKey) return null;
  const letter = letterOf(e);
  if (letter.length !== 1 || !'adgfl'.includes(letter)) return null;
  // Bound keys are kept from the browser even when held or with nothing to do.
  if (e.repeat) return IGNORE;
  switch (letter) {
    case 'a':
      return { kind: 'selectAll' };
    case 'd':
      return { kind: 'deselectAll' };
    case 'g':
      return c.selected > 0 ? { kind: 'selectGroup' } : IGNORE;
    case 'f':
      return { kind: 'focusSearch' };
    default:
      return c.alignBusy ? IGNORE : { kind: 'toggleAlignment' };
  }
}

function plainKey(e: KeyInput, c: KeyContext): KeyCommand | null {
  if (c.aligning && !c.alignBusy) {
    const step = alignmentKey(e);
    if (step) return step;
  }
  if (e.key === ' ') {
    // Space on a button presses it; with the Alignment lens in the details' place there are none.
    if (e.shiftKey || c.selected !== 1 || c.aligning || c.onControl) return null;
    return e.repeat ? IGNORE : { kind: 'details' };
  }
  const letter = letterOf(e);
  if (letter === 'o' || letter === 'i' || letter === 'p') {
    if (e.shiftKey || c.selected === 0 || c.panelFocus) return null;
    if (e.repeat) return IGNORE;
    return letter === 'p' ? { kind: 'shutterToggle' } : { kind: 'shutter', open: letter === 'o' };
  }
  if (letter === 'f' && c.map) {
    return e.repeat ? IGNORE : { kind: 'mapFocus', all: e.shiftKey || c.selected === 0 };
  }
  return null;
}

/** The app's Alignment keys: `,` `.` (or `<` `>`) step, `A` Show All, `N` Neighbours. */
function alignmentKey(e: KeyInput): KeyCommand | null {
  const key = e.key.toLowerCase();
  if (key === ',' || key === '<') return { kind: 'alignStep', by: -1 };
  if (key === '.' || key === '>') return { kind: 'alignStep', by: 1 };
  if (e.shiftKey) return null;
  if (key === 'a' || key === 'n') {
    return e.repeat ? IGNORE : { kind: 'alignToggle', op: key === 'a' ? 'showAll' : 'neighbours' };
  }
  return null;
}

/** The action a shutter or lens key sends (through the same confirmations as the buttons). */
export function keyAction(cmd: KeyCommand): ControlAction | null {
  if (cmd.kind === 'shutter') return act.shutter(cmd.open);
  if (cmd.kind === 'shutterToggle') return act.shutterToggle();
  if (cmd.kind === 'lens') return act.lensStep(cmd.axis, cmd.plus, cmd.speed);
  return null;
}

export interface ShortcutRow {
  /** Key labels, drawn one chip each. */
  keys: string[];
  text: string;
}

export interface ShortcutSection {
  title: string;
  /** Muted text on the right of the title. */
  note?: string;
  rows: ShortcutRow[];
}

/** The Mac key symbols of the app's own shortcut dialog (Command, Shift), by code point. */
export const MAC_COMMAND = String.fromCodePoint(0x2318);
export const MAC_SHIFT = String.fromCodePoint(0x21e7);

/** The page's keys for the *Keyboard shortcuts* dialog; the wording is the app's list. */
export function shortcutSections(mac: boolean): ShortcutSection[] {
  const primary = mac ? MAC_COMMAND : 'Ctrl';
  const shift = mac ? MAC_SHIFT : 'Shift';
  return [
    {
      title: 'Selection',
      rows: [
        { keys: [primary, 'A'], text: 'Select all projectors' },
        { keys: [primary, 'D'], text: 'Deselect all projectors' },
        { keys: [primary, 'G'], text: 'Select the whole group of the selected projector' },
        { keys: [primary, 'F'], text: 'Search projectors' },
        { keys: ['Space'], text: 'Quick status of the selected projector, open or close' },
        { keys: ['Esc'], text: 'Clear the selection' },
      ],
    },
    {
      title: 'Projector control',
      note: 'selected projectors',
      rows: [
        { keys: ['O'], text: 'Open the shutter' },
        { keys: ['I'], text: 'Close the shutter' },
        { keys: ['P'], text: 'Toggle the shutter' },
      ],
    },
    {
      title: 'Lens shift',
      rows: [
        { keys: ['Arrows'], text: 'Lens shift, normal speed' },
        { keys: [shift, 'Arrows'], text: 'Lens shift, fast speed' },
        { keys: [primary, 'Arrows'], text: 'Lens shift, slow speed' },
      ],
    },
    {
      title: 'Alignment',
      rows: [
        { keys: [primary, 'L'], text: 'Enter or exit Alignment mode' },
        { keys: ['<', '>'], text: 'Previous or next projector' },
        { keys: ['N'], text: 'Neighbours on or off' },
        { keys: ['A'], text: 'Show All on or off' },
        { keys: ['Esc'], text: 'Exit Alignment mode' },
      ],
    },
    {
      title: 'Map',
      rows: [
        { keys: ['F'], text: 'Focus the selected projectors, or all if none' },
        { keys: [shift, 'F'], text: 'Focus all projectors' },
      ],
    },
  ];
}
