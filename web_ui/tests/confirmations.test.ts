import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';

import { fireEvent, render, screen } from '@testing-library/svelte';
import { flushSync } from 'svelte';
import { afterEach, beforeEach, describe, expect, type MockInstance, test, vi } from 'vitest';

import { api } from '../src/lib/api/client';
import type { Config, Confirmations, DispatchResult, Projector } from '../src/lib/api/types';
import ConfirmDialog from '../src/lib/components/shell/ConfirmDialog.svelte';
import {
  act,
  ASK_EVERYTHING,
  confirmationFor,
  confirmGroupOf,
  type ConfirmGroup,
  type ControlAction,
  shouldConfirm,
} from '../src/lib/logic/actions';
import { config } from '../src/lib/state/config.svelte';
import { confirmations } from '../src/lib/state/confirmations.svelte';
import { control } from '../src/lib/state/control.svelte';
import { live } from '../src/lib/state/live.svelte';
import { selection } from '../src/lib/state/selection.svelte';
import { session } from '../src/lib/state/session.svelte';
import { view } from '../src/lib/state/view.svelte';

const fixture = <T>(name: string): T =>
  JSON.parse(
    readFileSync(resolve(import.meta.dirname, `../../test/fixtures/api/${name}.json`), 'utf8'),
  ) as T;

/** What the app sends with every choice at its default. */
const DEFAULTS = fixture<Config>('config').confirmations;
const base = fixture<Projector[]>('projectors')[1] as Projector satisfies Projector;
const pj = (id: string): Projector => ({
  ...base,
  id,
  name: `PJ-${id}`,
  ip: `10.0.0.${id}`,
  connection: 'connected',
  lensLocked: false,
});

const label = (c: string) => (c === 'OTS:07' ? 'Cross Hatch' : c === 'IIS:HD1' ? 'HDMI 1' : c);
const policy = (over: Partial<Confirmations> = {}): Confirmations => ({ ...DEFAULTS, ...over });

const result: DispatchResult = {
  command: 'VXX:LNSI2=+00100',
  label: 'Lens Shift H',
  ok: 1,
  total: 1,
  failed: [],
  skipped: [],
  summary: '',
};

// Every action of a group, so each group's rule is checked on all of its commands. The panel
// group has none here: its items are checked with the panel (commandPanel.test.ts).
const GROUP_ACTIONS: Record<Exclude<ConfirmGroup, 'customCommands'>, ControlAction[]> = {
  power: [act.power(true), act.power(false)],
  shutter: [act.shutter(true), act.shutter(false), act.shutterToggle()],
  lensHome: [act.lensHome(), act.lensCalibration('VXX:LNSI0=+00001')],
  lensSteps: [act.lensStep('shiftH', true, 'fast'), act.lensStep('zoom', false, 'slow')],
  testPattern: [act.testPattern('OTS:07'), act.testPattern('OTS:00')],
  input: [act.input('IIS:HD1')],
};

describe('the rule table', () => {
  // Columns: 1 projector, 0 hidden / 1 hidden; 2 projectors, 0 hidden / 1 hidden; each with the
  // hidden switch on, then off.
  const cells = [
    { count: 1, hidden: 0, on: true },
    { count: 1, hidden: 0, on: false },
    { count: 1, hidden: 1, on: true },
    { count: 1, hidden: 1, on: false },
    { count: 2, hidden: 0, on: true },
    { count: 2, hidden: 0, on: false },
    { count: 2, hidden: 1, on: true },
    { count: 2, hidden: 1, on: false },
  ];
  const T = true;
  const F = false;
  const table = {
    never: [F, F, T, F, F, F, T, F],
    twoOrMore: [F, F, T, F, T, T, T, T],
    always: [T, T, T, T, T, T, T, T],
  } as const;

  for (const [when, expected] of Object.entries(table)) {
    test(`shouldConfirm: ${when}`, () => {
      cells.forEach((c, i) => {
        expect(
          shouldConfirm(when as keyof typeof table, c.count, c.hidden, c.on),
          JSON.stringify(c),
        ).toBe(expected[i]);
      });
    });
  }

  test('nothing to send never asks', () => {
    for (const when of ['never', 'twoOrMore', 'always'] as const) {
      expect(shouldConfirm(when, 0, 0, true)).toBe(false);
    }
  });

  for (const [group, actions] of Object.entries(GROUP_ACTIONS) as [
    ConfirmGroup,
    ControlAction[],
  ][]) {
    for (const [when, expected] of Object.entries(table)) {
      test(`${group} set to ${when} asks as the table says, for every command in it`, () => {
        for (const a of actions) {
          expect(confirmGroupOf(a)).toBe(group);
          cells.forEach((c, i) => {
            const hidden = Array.from({ length: c.hidden }, (_, n) => `10.0.0.${n + 9}`);
            const p = policy({ [group]: when, askWhenHidden: c.on });
            const asks = confirmationFor(a, c.count, label, hidden, p) !== null;
            expect(asks, `${group} ${JSON.stringify(a)} ${JSON.stringify(c)}`).toBe(expected[i]);
          });
        }
      });
    }
  }

  test('OSD and lens lock ask only for hidden targets with the switch on', () => {
    for (const a of [act.osd(true), act.osd(false), act.lensLock(true), act.lensLock(false)]) {
      const everything = policy({ power: 'always', shutter: 'always', input: 'always' });
      expect(confirmationFor(a, 4, label, [], everything)).toBeNull();
      expect(confirmationFor(a, 4, label, ['10.0.0.9'], everything)).not.toBeNull();
      expect(
        confirmationFor(a, 4, label, ['10.0.0.9'], { ...everything, askWhenHidden: false }),
      ).toBeNull();
    }
  });

  test('hidden targets are named in the dialog', () => {
    const hidden = ['10.0.0.2', '10.0.0.4'];
    expect(confirmationFor(act.shutter(false), 3, label, hidden, policy())?.hidden).toEqual(hidden);
    expect(confirmationFor(act.power(true), 3, label, [], policy())?.hidden).toEqual([]);
  });
});

describe('the dialog strings', () => {
  const ask = (a: ControlAction, count: number) => {
    const c = confirmationFor(a, count, label, [], ASK_EVERYTHING);
    return c && [c.question, c.confirmLabel, c.danger, c.warning];
  };

  test('one projector, then many, for every command', () => {
    const rows: [ControlAction, string, string, string, boolean, string | null][] = [
      [
        act.power(true),
        'Power on the projector?',
        'Power on 3 projectors?',
        'Power on',
        false,
        null,
      ],
      [
        act.power(false),
        'Put the projector in standby?',
        'Put 3 projectors in standby?',
        'Standby',
        true,
        null,
      ],
      [
        act.shutter(true),
        'Open the shutter?',
        'Open the shutter on 3 projectors?',
        'Open shutter',
        false,
        null,
      ],
      [
        act.shutter(false),
        'Close the shutter?',
        'Close the shutter on 3 projectors?',
        'Close shutter',
        true,
        null,
      ],
      [
        act.lensHome(),
        'Move the lens to home?',
        'Move the lens to home on 3 projectors?',
        'Move to home',
        false,
        'The lens will move.',
      ],
      [
        act.lensCalibration('VXX:LNSI0=+00001'),
        'Run lens calibration (VXX:LNSI0=+00001)?',
        'Run lens calibration (VXX:LNSI0=+00001) on 3 projectors?',
        'Calibrate',
        false,
        'The lens runs through its whole range.',
      ],
      [
        act.lensStep('shiftV', false, 'normal'),
        'Move the lens?',
        'Move the lens on 3 projectors?',
        'Move lens',
        false,
        null,
      ],
      [
        act.testPattern('OTS:07'),
        'Show Cross Hatch?',
        'Show Cross Hatch on 3 projectors?',
        'Show',
        false,
        null,
      ],
      [
        act.testPattern('OTS:00'),
        'Turn the test pattern off?',
        'Turn the test pattern off on 3 projectors?',
        'Turn off',
        false,
        null,
      ],
      [
        act.input('IIS:HD1'),
        'Switch the input to HDMI 1?',
        'Switch 3 projectors to HDMI 1?',
        'Switch',
        false,
        null,
      ],
      [
        act.osd(true),
        'Turn the OSD on?',
        'Turn the OSD on on 3 projectors?',
        'Turn on',
        false,
        null,
      ],
      [
        act.osd(false),
        'Turn the OSD off?',
        'Turn the OSD off on 3 projectors?',
        'Turn off',
        false,
        null,
      ],
      [act.lensLock(true), 'Lock the lens?', 'Lock the lens on 3 projectors?', 'Lock', false, null],
      [
        act.lensLock(false),
        'Unlock the lens?',
        'Unlock the lens on 3 projectors?',
        'Unlock',
        false,
        null,
      ],
    ];
    for (const [a, one, many, button, danger, warning] of rows) {
      // OSD and lens lock ask only for hidden targets; ASK_EVERYTHING has none.
      const hidden = ['10.0.0.9'];
      const c1 = confirmationFor(a, 1, label, hidden, ASK_EVERYTHING);
      const c3 = confirmationFor(a, 3, label, hidden, ASK_EVERYTHING);
      expect([c1?.question, c1?.confirmLabel, c1?.danger, c1?.warning]).toEqual([
        one,
        button,
        danger,
        warning,
      ]);
      expect([c3?.question, c3?.confirmLabel, c3?.danger, c3?.warning]).toEqual([
        many,
        button,
        danger,
        warning,
      ]);
    }
    expect(ask(act.shutter(false), 1)).toEqual(['Close the shutter?', 'Close shutter', true, null]);
  });

  test('a shutter toggle says for several what it does to each', () => {
    expect(ask(act.shutterToggle(), 1)).toEqual([
      'Toggle the shutter?',
      'Toggle shutter',
      true,
      null,
    ]);
    expect(ask(act.shutterToggle(), 5)).toEqual([
      'Toggle the shutter on 5 projectors?',
      'Toggle shutter',
      true,
      'Open shutters close, closed ones open.',
    ]);
  });
});

describe('the dialog', () => {
  beforeEach(() => {
    live.projectors = [pj('1'), pj('2'), pj('3')];
    confirmations.fromStream(policy());
  });

  afterEach(() => {
    control.cancel();
    selection.clear();
    view.search = '';
    live.projectors = [];
    confirmations.streamClosed();
    vi.restoreAllMocks();
  });

  test('the one-projector dialog shows model and address, and no second line repeats the action', () => {
    render(ConfirmDialog);
    selection.set(new Set(['1']));
    control.request(act.power(false), label);
    flushSync();

    expect(screen.getByRole('alertdialog').querySelector('h4')?.textContent).toBe(
      'Put the projector in standby?',
    );
    expect(screen.getByText('PJ-1 (10.0.0.1)').className).toContain('mono');
    expect(screen.queryByText('Standby', { selector: 'p' })).toBeNull();
    const lines = [...screen.getByRole('alertdialog').querySelectorAll('p')].map(
      (p) => p.textContent,
    );
    expect(lines).toEqual(['PJ-1 (10.0.0.1)']);
  });

  test('several projectors: the title alone, no model line', () => {
    render(ConfirmDialog);
    selection.set(new Set(['1', '2']));
    control.request(act.shutter(false), label);
    flushSync();

    const dialog = screen.getByRole('alertdialog');
    expect(dialog.querySelector('h4')?.textContent).toBe('Close the shutter on 2 projectors?');
    expect(dialog.querySelectorAll('p')).toHaveLength(0);
    expect(screen.getByRole('button', { name: 'Close shutter' }).className).toContain('danger');
  });

  test('lens home keeps its warning line; the hidden box stays', () => {
    render(ConfirmDialog);
    selection.set(new Set(['1', '2']));
    view.search = '10.0.0.1';
    control.request(act.lensHome(), label);
    flushSync();

    expect(screen.getByText('The lens will move.')).toBeTruthy();
    expect(screen.getByText('1 of them is hidden by the filter')).toBeTruthy();
    expect(screen.getByText('10.0.0.2')).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Move to home' }).className).not.toContain('danger');
  });

  test('one hidden projector: the box says it is hidden and lists no address', () => {
    render(ConfirmDialog);
    selection.set(new Set(['1']));
    view.search = '10.0.0.2';
    control.request(act.shutter(true), label);
    flushSync();

    const dialog = screen.getByRole('alertdialog');
    expect(screen.getByText('It is hidden by a search or filter.')).toBeTruthy();
    expect(screen.getByText('PJ-1 (10.0.0.1)')).toBeTruthy();
    expect(screen.queryByText('10.0.0.1')).toBeNull();
    expect(dialog.querySelector('.ips')).toBeNull();
    expect(screen.queryByText('1 of them is hidden by the filter')).toBeNull();
  });
});

describe('the dialog is modal and keeps the screen', () => {
  const open = () => {
    selection.set(new Set(['1', '2']));
    control.request(act.power(false), label);
    flushSync();
  };

  beforeEach(() => {
    live.projectors = [pj('1'), pj('2'), pj('3')];
    confirmations.fromStream(policy());
  });

  afterEach(() => {
    control.cancel();
    selection.clear();
    view.search = '';
    live.projectors = [];
    confirmations.streamClosed();
    vi.restoreAllMocks();
  });

  test('Tab and Shift+Tab wrap between Cancel and the primary button', async () => {
    render(ConfirmDialog);
    open();
    const cancel = screen.getByRole('button', { name: 'Cancel' });
    const primary = screen.getByRole('button', { name: 'Standby' });
    expect(document.activeElement).toBe(primary);

    expect(await fireEvent.keyDown(window, { key: 'Tab', code: 'Tab' })).toBe(false);
    expect(document.activeElement).toBe(cancel);
    await fireEvent.keyDown(window, { key: 'Tab', code: 'Tab', shiftKey: true });
    expect(document.activeElement).toBe(primary);
    await fireEvent.keyDown(window, { key: 'Tab', code: 'Tab', shiftKey: true });
    expect(document.activeElement).toBe(cancel);
    await fireEvent.keyDown(window, { key: 'Tab', code: 'Tab' });
    expect(document.activeElement).toBe(primary);
  });

  test('Tab is the page own when no dialog is open', async () => {
    render(ConfirmDialog);
    expect(await fireEvent.keyDown(window, { key: 'Tab', code: 'Tab' })).toBe(true);
  });

  describe('the focus goes back to where it was', () => {
    const opener = () => {
      const standby = document.createElement('button');
      document.body.append(standby);
      standby.focus();
      return standby;
    };

    test('after Escape', async () => {
      const standby = opener();
      render(ConfirmDialog);
      open();
      expect(document.activeElement).not.toBe(standby);
      await fireEvent.keyDown(window, { key: 'Escape', code: 'Escape' });
      flushSync();
      expect(document.activeElement).toBe(standby);
      standby.remove();
    });

    test('after the primary button and after Cancel', async () => {
      vi.spyOn(api, 'act').mockResolvedValue(result);
      const standby = opener();
      render(ConfirmDialog);
      for (const name of ['Standby', 'Cancel']) {
        standby.focus();
        open();
        await new Promise((r) => setTimeout(r, 520));
        await fireEvent.click(screen.getByRole('button', { name }));
        flushSync();
        expect(control.pending).toBeNull();
        expect(document.activeElement).toBe(standby);
      }
      standby.remove();
    });

    test('an opener that left the page is not focused', async () => {
      const standby = opener();
      render(ConfirmDialog);
      open();
      standby.remove();
      await fireEvent.keyDown(window, { key: 'Escape', code: 'Escape' });
      flushSync();
      expect(document.activeElement).toBe(document.body);
    });
  });

  describe('the key that answered keeps pressing nothing until it is released', () => {
    for (const [key, code] of [
      ['Enter', 'Enter'],
      [' ', 'Space'],
    ]) {
      test(`${code}: repeats on the opener are refused, a fresh press works`, async () => {
        vi.spyOn(api, 'act').mockResolvedValue(result);
        const standby = document.createElement('button');
        document.body.append(standby);
        standby.focus();
        render(ConfirmDialog);
        open();
        await new Promise((r) => setTimeout(r, 520));
        const primary = screen.getByRole('button', { name: 'Standby' });
        expect(document.activeElement).toBe(primary);

        // The browser answers the dialog with this key, then the focus goes back.
        await fireEvent.keyDown(primary, { key, code });
        control.confirm();
        flushSync();
        expect(document.activeElement).toBe(standby);

        expect(await fireEvent.keyDown(standby, { key, code, repeat: true })).toBe(false);
        expect(control.pending).toBeNull();

        await fireEvent.keyUp(standby, { key, code });
        expect(await fireEvent.keyDown(standby, { key, code })).toBe(true);
        standby.remove();
      });
    }
  });

  describe('a dialog opened by a pointer leaves no focus ring', () => {
    const focused = (spy: MockInstance<HTMLElement['focus']>) =>
      spy.mock.calls.filter(
        (_, n) => (spy.mock.contexts[n] as HTMLElement).textContent === 'Standby',
      );

    test('pointer: focus without the ring; keyboard: plain focus', async () => {
      const spy = vi.spyOn(HTMLElement.prototype, 'focus');
      render(ConfirmDialog);
      await fireEvent.pointerDown(document.body);
      open();
      expect(focused(spy)).toEqual([[{ focusVisible: false }]]);

      control.cancel();
      flushSync();
      spy.mockClear();
      await fireEvent.keyDown(window, { key: 'Enter', code: 'Enter' });
      await fireEvent.keyUp(window, { key: 'Enter', code: 'Enter' });
      open();
      expect(focused(spy)).toEqual([[]]);
    });
  });

  describe('a long hidden list fades where more is out of sight', () => {
    const sizes = (scrollTop: number) => {
      vi.spyOn(Element.prototype, 'clientHeight', 'get').mockReturnValue(100);
      vi.spyOn(Element.prototype, 'scrollHeight', 'get').mockReturnValue(300);
      vi.spyOn(Element.prototype, 'scrollTop', 'get').mockReturnValue(scrollTop);
    };
    const openLong = () => {
      live.projectors = Array.from({ length: 62 }, (_, n) => pj(String(n + 1)));
      selection.set(new Set(live.projectors.map((p) => p.id)));
      view.search = 'no such projector';
      control.request(act.power(false), label);
      flushSync();
      return screen.getByRole('alertdialog').querySelector('.ips') as HTMLElement;
    };

    test('bottom fade at the start, top fade once scrolled, both in the middle', async () => {
      sizes(0);
      render(ConfirmDialog);
      const ips = openLong();
      const fades = () => ({
        top: document.querySelector('.fade-top') !== null,
        bottom: document.querySelector('.fade-bottom') !== null,
      });
      expect(fades()).toEqual({ top: false, bottom: true });

      vi.restoreAllMocks();
      sizes(200);
      await fireEvent.scroll(ips);
      expect(fades()).toEqual({ top: true, bottom: false });

      vi.restoreAllMocks();
      sizes(100);
      await fireEvent.scroll(ips);
      expect(fades()).toEqual({ top: true, bottom: true });
    });

    test('the fades leave the scrollbar width free', async () => {
      sizes(100);
      vi.spyOn(HTMLElement.prototype, 'offsetWidth', 'get').mockReturnValue(300);
      vi.spyOn(Element.prototype, 'clientWidth', 'get').mockReturnValue(285);
      render(ConfirmDialog);
      const ips = openLong();
      await fireEvent.scroll(ips);
      for (const fade of document.querySelectorAll<HTMLElement>('.fade')) {
        expect(fade.style.right).toBe('15px');
        expect(ips.contains(fade)).toBe(false);
      }
      expect(document.querySelectorAll('.fade')).toHaveLength(2);
    });

    test('a list that fits has no fade', () => {
      render(ConfirmDialog);
      openLong();
      expect(document.querySelector('.fade')).toBeNull();
    });
  });

  test('a press on the scrim does not take the focus off the dialog', async () => {
    const { container } = render(ConfirmDialog);
    open();
    const overlay = container.querySelector('.overlay') as HTMLElement;
    expect(await fireEvent.mouseDown(overlay)).toBe(false);
    expect(await fireEvent.mouseDown(screen.getByRole('alertdialog'))).toBe(false);
    expect(await fireEvent.mouseDown(screen.getByRole('button', { name: 'Cancel' }))).toBe(true);
  });

  test('a long hidden list scrolls inside the dialog and the buttons stay outside it', () => {
    live.projectors = Array.from({ length: 62 }, (_, n) => pj(String(n + 1)));
    render(ConfirmDialog);
    selection.set(new Set(live.projectors.map((p) => p.id)));
    view.search = 'no such projector';
    control.request(act.power(false), label);
    flushSync();

    const dialog = screen.getByRole('alertdialog');
    const ips = dialog.querySelector('.ips') as HTMLElement;
    expect(ips.textContent?.split(', ')).toHaveLength(62);
    // jsdom does not apply component styles: check the rules in the source.
    const css = readFileSync(
      resolve(import.meta.dirname, '../src/lib/components/shell/ConfirmDialog.svelte'),
      'utf8',
    );
    expect(css).toMatch(/\.dialog \{[^}]*max-height: calc\(100dvh - 32px\);/);
    expect(css).toMatch(/\.ips \{[^}]*overflow-y: auto;/);
    expect(ips.contains(screen.getByRole('button', { name: 'Cancel' }))).toBe(false);
    expect(ips.contains(screen.getByRole('button', { name: 'Standby' }))).toBe(false);
    expect(dialog.querySelector('h4')).not.toBeNull();
  });
});

describe('lens steps ask once per target set', () => {
  let sent: MockInstance<typeof api.act>;
  const step = () => control.request(act.lensStep('shiftH', true, 'normal'), label);
  const select = (...ids: string[]) => selection.set(new Set(ids));

  beforeEach(() => {
    live.projectors = ['1', '2', '3', '4', '5', '6', '7', '8'].map(pj);
    confirmations.fromStream(policy({ lensSteps: 'always' }));
    sent = vi.spyOn(api, 'act').mockResolvedValue(result);
  });

  afterEach(() => {
    control.cancel();
    selection.clear();
    view.search = '';
    live.projectors = [];
    confirmations.streamClosed();
    vi.restoreAllMocks();
  });

  test('the press that opens the dialog sends nothing', () => {
    select('1', '2');
    expect(step()).toBe(false);
    expect(control.pending?.confirmation.question).toBe('Move the lens on 2 projectors?');
    expect(sent).not.toHaveBeenCalled();
  });

  test('Move lens sends it once, then the same set no longer asks', () => {
    select('3', '4');
    step();
    control.confirm();
    expect(sent).toHaveBeenCalledTimes(1);
    expect(sent).toHaveBeenLastCalledWith(
      expect.objectContaining({
        targets: ['3', '4'],
        action: act.lensStep('shiftH', true, 'normal'),
      }),
    );

    expect(step()).toBe(true);
    expect(control.pending).toBeNull();
    expect(sent).toHaveBeenCalledTimes(2);
  });

  test('cancel asks again on the next press', () => {
    select('5');
    step();
    control.cancel();
    expect(sent).not.toHaveBeenCalled();
    step();
    expect(control.pending).not.toBeNull();
    expect(sent).not.toHaveBeenCalled();
  });

  test('a changed set asks again; the same set again does not', () => {
    select('1', '2', '3');
    step();
    control.confirm();
    expect(step()).toBe(true);

    select('1', '2');
    expect(step()).toBe(false);
    expect(control.pending).not.toBeNull();
    control.cancel();

    // Back to the approved set, picked in another order, after a gap with nothing selected.
    selection.clear();
    select('3', '1', '2');
    expect(step()).toBe(true);
    expect(control.pending).toBeNull();
  });

  test('the same projector at another address asks again', () => {
    const move = (ip: string) => {
      live.projectors = live.projectors.map((p) => (p.id === '2' ? { ...p, ip } : p));
    };
    select('1', '2');
    step();
    control.confirm();
    expect(step()).toBe(true);
    move('10.9.9.9');
    expect(step()).toBe(false);
    // The yes is for the address that was asked about.
    move('10.9.9.8');
    control.confirm();
    expect(step()).toBe(false);
    control.cancel();
    move('10.9.9.9');
    expect(step()).toBe(true);
  });

  test('approving a new set moves the approval to it', () => {
    select('4', '5');
    step();
    control.confirm();
    select('4', '5', '6');
    step();
    control.confirm();
    select('4', '5');
    expect(step()).toBe(false);
    expect(control.pending).not.toBeNull();
  });

  test('a policy change clears the armed set', () => {
    select('7', '8');
    step();
    control.confirm();
    expect(step()).toBe(true);

    confirmations.fromStream(policy({ lensSteps: 'always', power: 'never' }));
    expect(step()).toBe(false);
    expect(control.pending).not.toBeNull();
  });

  test('the same policy sent again on a reconnect keeps the armed set', () => {
    select('6', '7');
    step();
    control.confirm();
    confirmations.fromStream(policy({ lensSteps: 'always' }));
    expect(step()).toBe(true);
  });

  test('hidden targets ask once per set too, under never', () => {
    confirmations.fromStream(policy({ lensSteps: 'never' }));
    select('1', '2');
    view.search = '10.0.0.1';
    expect(step()).toBe(false);
    expect(control.pending?.confirmation.hidden).toEqual(['10.0.0.2']);
    control.confirm();
    expect(step()).toBe(true);
  });

  test('never, with nothing hidden, sends without asking', () => {
    confirmations.fromStream(policy({ lensSteps: 'never' }));
    select('2', '3');
    expect(step()).toBe(true);
    expect(control.pending).toBeNull();
    expect(sent).toHaveBeenCalledTimes(1);
  });

  test('a second request while a dialog is open is ignored', () => {
    select('1', '2');
    step();
    const first = control.pending;
    expect(control.request(act.power(false), label)).toBe(false);
    expect(control.pending).toBe(first);
    expect(sent).not.toHaveBeenCalled();
  });

  test('the command goes to the ids the dialog named', () => {
    select('1', '2');
    step();
    select('3');
    control.confirm();
    expect(sent).toHaveBeenCalledWith(expect.objectContaining({ targets: ['1', '2'] }));
  });
});

describe('the page takes the policy from the app', () => {
  /** EventSource stand-in: the test plays the server. */
  class FakeSource {
    static last: FakeSource | null = null;
    static readonly CLOSED = 2;
    readyState = 1;
    onerror: (() => void) | null = null;
    #listeners = new Map<string, (e: MessageEvent<string>) => void>();
    constructor(readonly url: string) {
      FakeSource.last = this;
    }
    addEventListener(name: string, fn: (e: MessageEvent<string>) => void) {
      this.#listeners.set(name, fn);
    }
    emit(name: string, data: unknown) {
      this.#listeners.get(name)?.({ data: JSON.stringify(data) } as MessageEvent<string>);
    }
    close() {}
  }

  beforeEach(() => {
    vi.stubGlobal('EventSource', FakeSource);
  });

  afterEach(() => {
    live.disconnect();
    vi.unstubAllGlobals();
    confirmations.fromStream(ASK_EVERYTHING);
    confirmations.streamClosed();
  });

  test('the config sets it, then the event replaces it', () => {
    confirmations.fromConfig(DEFAULTS);
    expect(confirmations.value).toEqual(DEFAULTS);

    live.connect();
    FakeSource.last?.emit('confirmations', policy({ power: 'never', askWhenHidden: false }));
    expect(confirmations.value).toEqual(policy({ power: 'never', askWhenHidden: false }));
  });

  test('the page takes the new policy from the event', () => {
    live.connect();
    FakeSource.last?.emit('confirmations', policy());
    const before = confirmations.version;
    FakeSource.last?.emit('confirmations', policy({ shutter: 'never', lensSteps: 'twoOrMore' }));

    expect(confirmations.value.shutter).toBe('never');
    expect(confirmations.value.lensSteps).toBe('twoOrMore');
    expect(confirmations.version).toBe(before + 1);
  });

  test('a page that was away gets the current policy after it reconnects', () => {
    live.connect();
    FakeSource.last?.emit('confirmations', policy());

    // The stream drops; the setting changes while it is down; the browser
    // reconnects and the server starts the stream again with the current policy.
    FakeSource.last?.onerror?.();
    expect(live.connection).toBe('reconnecting');
    FakeSource.last?.emit('snapshot', { projectName: 'X', projectors: [], groups: [] });
    FakeSource.last?.emit('confirmations', policy({ input: 'always' }));

    expect(confirmations.value.input).toBe('always');
  });

  test('a config answer that arrives after the stream has spoken does not replace it', () => {
    live.connect();
    FakeSource.last?.emit('confirmations', policy({ power: 'never' }));
    confirmations.fromConfig(DEFAULTS);
    expect(confirmations.value.power).toBe('never');
  });

  test('loading the config fills the policy before the stream speaks', async () => {
    vi.spyOn(api, 'config').mockResolvedValue({
      ...fixture<Config>('config'),
      confirmations: policy({ testPattern: 'never' }),
    });
    await config.load();
    expect(confirmations.value.testPattern).toBe('never');
    vi.restoreAllMocks();
  });
});

describe('nothing of one sign-in reaches the next', () => {
  const step = () => control.request(act.lensStep('shiftH', true, 'normal'), label);

  beforeEach(() => {
    live.projectors = ['1', '2', '3'].map(pj);
    confirmations.fromStream(policy({ lensSteps: 'always' }));
    vi.spyOn(api, 'logout').mockResolvedValue(undefined as never);
    vi.spyOn(api, 'act').mockResolvedValue(result);
  });

  afterEach(() => {
    control.reset();
    selection.clear();
    live.projectors = [];
    confirmations.streamClosed();
    vi.restoreAllMocks();
  });

  test('an open dialog is gone after the session ended', async () => {
    selection.set(new Set(['1', '2']));
    control.request(act.power(false), label);
    expect(control.pending).not.toBeNull();

    // The server ended it: the page asks again and is told it is signed out.
    vi.spyOn(api, 'session').mockResolvedValue({
      projectName: 'X',
      authenticated: false,
      controlAllowed: true,
    });
    await session.ended();
    expect(control.pending).toBeNull();
  });

  test('an open dialog is gone after a logout', async () => {
    selection.set(new Set(['1']));
    control.request(act.power(false), label);
    await session.logout();
    expect(control.pending).toBeNull();
  });

  test('the armed lens-step set does not outlive the sign-out', async () => {
    selection.set(new Set(['1', '2']));
    step();
    control.confirm();
    expect(step()).toBe(true);

    await session.logout();
    // The next sign-in sends the same policy again.
    confirmations.fromStream(policy({ lensSteps: 'always' }));
    expect(step()).toBe(false);
    expect(control.pending).not.toBeNull();
  });

  test('the policy is unknown again after the sign-out', async () => {
    confirmations.fromStream(policy({ power: 'never' }));
    await session.logout();
    expect(confirmations.value).toEqual(ASK_EVERYTHING);

    // The earlier stream no longer counts, so the next sign-in's config is taken.
    confirmations.fromConfig(policy({ power: 'never' }));
    expect(confirmations.value.power).toBe('never');
  });
});
