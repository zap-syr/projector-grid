import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';

import { describe, expect, test } from 'vitest';

const css = readFileSync(resolve(import.meta.dirname, '../src/styles/controls.css'), 'utf8');
const controlPanel = readFileSync(
  resolve(import.meta.dirname, '../src/lib/components/control/ControlPanel.svelte'),
  'utf8',
);

const panelView = readFileSync(
  resolve(import.meta.dirname, '../src/lib/components/control/PanelView.svelte'),
  'utf8',
);

describe('thin scrollbar', () => {
  test('is a thin rounded thumb without arrows, only on a pointer device', () => {
    expect(css).toContain('@media (hover: hover) and (pointer: fine)');
    expect(css).toMatch(/\.thin-scroll::-webkit-scrollbar \{\s*width: 6px;/);
    expect(css).toMatch(/::-webkit-scrollbar-button[^{]*\{\s*display: none;/);
    expect(css).toMatch(/::-webkit-scrollbar-thumb[^{]*\{[^}]*border-radius: 3px;/);
  });

  test('keeps its gutter so the content width does not change', () => {
    expect(css).toMatch(/\.thin-scroll \{[^}]*scrollbar-gutter: stable;/);
  });

  test('the control panel body and the panel list scroll with it', () => {
    expect(controlPanel).toMatch(/class="body thin-scroll"/);
    expect(panelView).toMatch(/class="scroll thin-scroll"/);
  });
});
