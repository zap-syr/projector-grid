/**
 * What [key] was pressed for is over while it is still down: its repeats do
 * nothing until it is let go, wherever the focus is by then. On the page they
 * would drive the lens or close a sheet.
 */
export function dropRepeats(key: string): void {
  const onkeydown = (e: KeyboardEvent) => {
    if (e.key !== key) return;
    if (!e.repeat) {
      end();
      return;
    }
    e.preventDefault();
    e.stopImmediatePropagation();
  };
  const onkeyup = (e: KeyboardEvent) => {
    if (e.key === key) end();
  };
  const end = () => {
    window.removeEventListener('keydown', onkeydown, true);
    window.removeEventListener('keyup', onkeyup, true);
    window.removeEventListener('blur', end);
  };
  window.addEventListener('keydown', onkeydown, true);
  window.addEventListener('keyup', onkeyup, true);
  // A window without the focus is not told of the release.
  window.addEventListener('blur', end);
}
