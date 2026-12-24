import {
  isMacPlatform,
  isPressableTarget,
  isTextTarget,
  type KeyCommand,
  keyAction,
  keyCommand,
  OVERLAY_SELECTOR,
} from '../logic/keys';
import { presetSelection, toggledAll } from '../logic/selection';
import { alignment } from './alignment.svelte';
import { control } from './control.svelte';
import { details } from './details.svelte';
import { listMode } from './listMode.svelte';
import { live } from './live.svelte';
import { selection } from './selection.svelte';
import { session } from './session.svelte';
import { view } from './view.svelte';

/** What the Map offers the keys; set while it is the list view. */
export interface MapKeys {
  /** `all`: back to the fitted wall, else zoom to the selected tiles. */
  focus(all: boolean): void;
  /** Opens or closes the popover of a tile. */
  toggleDetails(id: string): void;
}

/** What the views hand over for the keys to reach: they register while they are shown. */
class ShortcutTargets {
  /** The projectors in the order the list shows them (sorted, filtered). */
  order = $state<string[]>([]);
  search: HTMLInputElement | null = null;
  map: MapKeys | null = null;
}

export const shortcutTargets = new ShortcutTargets();

/** A Mac browser: its Cmd key is the primary one. */
export function browserIsMac(): boolean {
  const nav = navigator as Navigator & { userAgentData?: { platform?: string } };
  return isMacPlatform(nav.userAgentData?.platform || nav.platform || '');
}

const confirmLabel = (code: string) => code;

function run(cmd: KeyCommand): void {
  switch (cmd.kind) {
    case 'shutter':
    case 'shutterToggle':
    case 'lens': {
      const action = keyAction(cmd);
      if (action) control.request(action, confirmLabel);
      return;
    }
    case 'selectAll':
      selection.set(toggledAll(view.shown, new Set()));
      return;
    case 'deselectAll':
    case 'clearSelection':
      selection.clear();
      return;
    case 'selectGroup':
      selectGroup();
      return;
    case 'focusSearch':
      shortcutTargets.search?.focus();
      shortcutTargets.search?.select();
      return;
    case 'toggleAlignment':
      if (alignment.active) alignment.exit();
      else alignment.enter();
      return;
    case 'exitAlignment':
      alignment.exit();
      return;
    case 'details':
      toggleDetails();
      return;
    case 'mapFocus':
      shortcutTargets.map?.focus(cmd.all);
      return;
    case 'alignStep':
      if (cmd.by < 0) alignment.prev();
      else alignment.next();
      return;
    case 'alignToggle':
      alignment.toggle(cmd.op);
      return;
    case 'ignore':
      return;
  }
}

/** The whole group of the first selected projector in the list's order, like the app's. */
function selectGroup(): void {
  const ordered = [...live.projectors].sort((a, b) => rank(a.id) - rank(b.id));
  const first = ordered.find((p) => selection.ids.has(p.id));
  const group = live.groups.find((g) => g.id === first?.groupId);
  if (!group) return;
  selection.set(presetSelection({ kind: 'group', group }, live.projectors, selection.ids));
}

/** Position in the list's order; what the list does not show comes last, in the API's order. */
function rank(id: string): number {
  const i = shortcutTargets.order.indexOf(id);
  return i < 0 ? Number.MAX_SAFE_INTEGER : i;
}

function toggleDetails(): void {
  const id = [...selection.ids][0];
  if (!id) return;
  if (shortcutTargets.map) shortcutTargets.map.toggleDetails(id);
  else details.toggle(id, shortcutTargets.order);
}

/** Marks a list area (table, cards, Map): a press there hands the keys back to the page. */
export const LIST_AREA = '[data-list-area]';

// Map tiles and a card's main button are buttons, but their press never takes the focus (MapView,
// ProjectorCard): they carry `data-id` and are not here.
const OWN_FOCUS =
  'input, textarea, select, button:not([data-id]), a[href], [contenteditable="true"]';

/** Marked by the control panel, except while it is the Alignment lens. */
const CONTROL_PANEL = '[data-control-panel]';

/**
 * What a mouse or finger has pressed (with its ancestors) since the last Tab: a focus there is the
 * press's, not the keyboard's. `:focus-visible` cannot tell, as a browser turns it on for a
 * clicked button at the next key press, the arrow itself included.
 */
let pressed = new WeakSet<Element>();

/**
 * The focus goes from [from] to [to] by itself: it is as much the keyboard's or the press's there.
 * Returns whether it is the press's.
 */
export function passPressed(from: Element, to: Element): boolean {
  const was = pressed.has(from);
  if (was) pressed.add(to);
  else pressed.delete(to);
  return was;
}

/**
 * A press on the list takes the focus off whatever has it (the search, a panel button), as a click
 * on the app's canvas does, so the next key reaches the shortcuts: a row press cancels
 * `pointerdown`, which would leave the focus where it was. A press on a control with its own focus
 * keeps its own focus behaviour.
 */
export function onPagePointerdown(e: PointerEvent): void {
  const active = document.activeElement;
  const t = e.target;
  for (let el = t instanceof Element ? t : null; el; el = el.parentElement) pressed.add(el);
  if (!(t instanceof Element) || !(active instanceof HTMLElement)) return;
  if (!t.closest(LIST_AREA) || t.closest(OWN_FOCUS)) return;
  active.blur();
}

/**
 * The page's one keydown handler: the pure decision is `keyCommand`; this reads the page's state
 * for it and carries the command out. A key it takes is kept from the browser.
 */
export function onPageKeydown(e: KeyboardEvent): void {
  const target = e.target;
  if (e.key === 'Tab') pressed = new WeakSet();
  const cmd = keyCommand(e, {
    mac: browserIsMac(),
    operator: session.role === 'operator',
    blocked: isTextTarget(target) || document.querySelector(OVERLAY_SELECTOR) !== null,
    onControl: isPressableTarget(target),
    selected: selection.ids.size,
    aligning: alignment.active || alignment.busy,
    alignBusy: alignment.busy,
    detailsOpen: details.id !== null,
    map: listMode.value === 'map',
    panelFocus:
      target instanceof Element && target.closest(CONTROL_PANEL) !== null && !pressed.has(target),
  });
  if (!cmd) return;
  e.preventDefault();
  run(cmd);
}
