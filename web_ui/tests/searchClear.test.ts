import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';

import { cleanup, fireEvent, render, screen } from '@testing-library/svelte';
import { afterEach, describe, expect, test } from 'vitest';
import { flushSync } from 'svelte';

import type { Config } from '../src/lib/api/types';
import Toolbar from '../src/lib/components/shell/Toolbar.svelte';
import type { StoredLayout } from '../src/lib/state/tableLayout.svelte';
import { view } from '../src/lib/state/view.svelte';

const config = JSON.parse(
  readFileSync(resolve(import.meta.dirname, '../../test/fixtures/api/config.json'), 'utf8'),
) as Config;

const layout: StoredLayout = {
  ...config.layout,
  columns: [...config.layout.columns],
  widths: {},
  collapsed: [],
};

function toolbar() {
  // jsdom has no layout: the chips row's scroll-into-view needs a stand-in.
  Element.prototype.scrollIntoView = () => {};
  render(Toolbar, { config, layout, operator: true });
  return screen.getByLabelText('Search') as HTMLInputElement;
}

afterEach(() => {
  cleanup();
  view.search = '';
});

describe('the search field clear button', () => {
  test('is out of the tab order and hidden while the search is empty', () => {
    toolbar();
    // Hidden from assistive tech too, so the role query cannot see it.
    expect(screen.queryByRole('button', { name: 'Clear search' })).toBeNull();
    const clear = document.querySelector<HTMLButtonElement>('.search .clear');
    expect(clear).toBeTruthy();
    expect(clear?.tabIndex).toBe(-1);
    // The slot stays in the layout (visibility, not display), so the field never resizes.
    expect(clear?.hasAttribute('hidden')).toBe(false);
    expect(clear?.getAttribute('aria-hidden')).toBe('true');
    expect(clear?.getAttribute('aria-label')).toBe('Clear search');
  });

  test('shows with text and takes a place in the tab order', async () => {
    const input = toolbar();
    await fireEvent.input(input, { target: { value: '10' } });
    const clear = screen.getByRole('button', { name: 'Clear search' });
    expect(clear.tabIndex).toBe(0);
    expect(clear.getAttribute('aria-hidden')).toBeNull();
  });

  test('a click empties the search and leaves the focus in the input', async () => {
    const input = toolbar();
    await fireEvent.input(input, { target: { value: '10' } });
    expect(view.search).toBe('10');
    await fireEvent.click(screen.getByRole('button', { name: 'Clear search' }));
    flushSync();
    expect(view.search).toBe('');
    expect(input.value).toBe('');
    expect(document.activeElement).toBe(input);
  });

  test('Escape on the focused clear button clears the search and refocuses the input', async () => {
    const input = toolbar();
    await fireEvent.input(input, { target: { value: '10' } });
    const clear = screen.getByRole('button', { name: 'Clear search' });
    clear.focus();
    await fireEvent.keyDown(clear, { key: 'Escape' });
    flushSync();
    expect(view.search).toBe('');
    expect(document.activeElement).toBe(input);
  });

  test('Escape in the field is left to the browser, which clears a search field', async () => {
    const input = toolbar();
    await fireEvent.input(input, { target: { value: '10' } });
    input.focus();
    const notPrevented = await fireEvent.keyDown(input, { key: 'Escape' });
    expect(notPrevented).toBe(true);
  });
});
