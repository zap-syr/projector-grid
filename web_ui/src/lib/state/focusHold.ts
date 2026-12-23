import { passPressed } from './shortcuts.svelte';

/** Marks a block that [holdFocus] keeps the focus in; its value is the block's name. */
const BLOCK = '[data-hold-focus]';

/**
 * Keeps the focus in its block of [root] when the control that has it is
 * switched off by something else, such as a value that comes: it would fall to
 * the page, whose keys drive the lens and open the details.
 *
 * The block's number field takes it, unless a press put it there: the field
 * would open a phone's keyboard. Else the block itself does: Enter and Space do
 * nothing there and Tab goes on into it, also once the control is on again. A
 * key that is still down does nothing where the focus went.
 */
export function holdFocus(root: HTMLElement): () => void {
  /** The key that is down was pressed for the control before. */
  let dropRepeats = false;
  let holder: HTMLElement | null = null;

  const letGo = () => {
    for (const name of ['tabindex', 'role', 'aria-label']) holder?.removeAttribute(name);
    holder = null;
  };

  // Told before the browser takes the focus off the control.
  const observer = new MutationObserver(() => {
    const had = document.activeElement;
    if (!had?.matches(':disabled') || !root.contains(had)) return;
    const block = had.closest<HTMLElement>(BLOCK);
    if (!block) return;
    dropRepeats = true;
    const byPress = passPressed(had, block);
    const field = byPress ? null : block.querySelector<HTMLElement>('input:enabled');
    if (!field) {
      // Only while it has the focus: else a click in it would focus it too, and
      // a screen reader would meet one more group.
      holder = block;
      block.tabIndex = -1;
      block.setAttribute('role', 'group');
      block.setAttribute('aria-label', block.dataset.holdFocus ?? '');
    }
    (field ?? block).focus({ preventScroll: true });
  });
  observer.observe(root, { subtree: true, attributeFilter: ['disabled'] });

  const onkeydown = (e: KeyboardEvent) => {
    if (!e.repeat) dropRepeats = false;
    const dropped = dropRepeats && e.key !== 'Tab';
    if (dropped) e.stopPropagation();
    if (dropped || (e.target === holder && ['Enter', ' '].includes(e.key))) e.preventDefault();
  };
  const onfocusout = (e: FocusEvent) => {
    // With another window in front it still has the focus for when this one is back.
    if (e.target === holder && document.activeElement !== holder) letGo();
  };
  root.addEventListener('keydown', onkeydown, true);
  root.addEventListener('focusout', onfocusout);
  return () => {
    observer.disconnect();
    root.removeEventListener('keydown', onkeydown, true);
    root.removeEventListener('focusout', onfocusout);
  };
}
