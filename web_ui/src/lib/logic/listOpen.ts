import { isMacPlatform } from './keys';

/** How often a list that may be open is looked at again. */
const LOOK_MS = 100;

/** The keys that open a closed list; elsewhere than on a Mac an arrow alone steps the choice. */
const opens = (e: KeyboardEvent): boolean =>
  e.key === ' ' ||
  e.key === 'F4' ||
  ((e.key === 'ArrowDown' || e.key === 'ArrowUp') &&
    (e.altKey || isMacPlatform(navigator.platform)));

/** Whether the browser says by itself that a list is open. */
const tellsOpen = (): boolean => globalThis.CSS?.supports?.('selector(:open)') ?? false;

/**
 * Tells [on] when the list of a dropdown inside [node] opens and closes: a
 * browser has no event for it. One that knows `:open` is asked while the list
 * may be open; with an older one it counts as open from the press that opens it
 * until something is chosen, the focus leaves or the list is dismissed.
 */
export function watchList(node: HTMLElement, on: (open: boolean) => void): () => void {
  const tells = tellsOpen();
  let timer: ReturnType<typeof setInterval> | undefined;
  let open = false;

  const close = () => {
    clearInterval(timer);
    if (open) on(false);
    open = false;
  };
  const mayOpen = (list: HTMLSelectElement) => {
    if (!open) on(true);
    open = true;
    if (!tells) return;
    clearInterval(timer);
    timer = setInterval(() => {
      if (!list.matches(':open')) close();
    }, LOOK_MS);
  };

  const onpress = (e: Event) => {
    if (e.target instanceof HTMLSelectElement && !e.target.disabled) mayOpen(e.target);
  };
  const onkeydown = (e: KeyboardEvent) => {
    if (!(e.target instanceof HTMLSelectElement)) return;
    if (open && ['Escape', 'Enter', 'Tab'].includes(e.key)) close();
    else if (opens(e)) mayOpen(e.target);
  };
  const events: [string, (e: never) => void][] = [
    ['pointerdown', onpress],
    // A finger opens the list with the click, long after the press for one who
    // is asked; the older browser has counted from the press.
    ...(tells ? [['click', onpress] as [string, typeof onpress]] : []),
    ['keydown', onkeydown],
    ['change', close],
    ['focusout', close],
    // The press became a scroll.
    ['pointercancel', close],
  ];
  for (const [name, fn] of events) node.addEventListener(name, fn as EventListener);
  return () => {
    clearInterval(timer);
    for (const [name, fn] of events) node.removeEventListener(name, fn as EventListener);
  };
}
