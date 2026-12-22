import { afterEach, describe, expect, test, vi } from 'vitest';

import { api } from '../src/lib/api/client';
import type { Group, Projector } from '../src/lib/api/types';
import { act, dispatchToast } from '../src/lib/logic/actions';
import { control } from '../src/lib/state/control.svelte';
import { live } from '../src/lib/state/live.svelte';
import { selection } from '../src/lib/state/selection.svelte';
import {
  isSelectable,
  presetSelection,
  selectedRange,
  toggledAll,
  triState,
} from '../src/lib/logic/selection';

const pj = (id: string, over: Partial<Projector> = {}): Projector => ({
  id,
  name: `PJ-${id}`,
  ip: `10.0.0.${id}`,
  groupId: null,
  x: 0,
  y: 0,
  connection: 'connected',
  power: 'on',
  shutter: 'open',
  serial: `SN${id}`,
  input: 'SDI1',
  signal: '1080/60p',
  testPattern: 'OTS:00',
  runtime: '-',
  lightRuntime: '-',
  intakeTemp: '-',
  exhaustTemp: '-',
  acVoltage: '-',
  errors: 'NO ERRORS',
  errorItems: [],
  lastSeen: null,
  lensLocked: false,
  status: {
    level: 'none',
    online: true,
    standby: false,
    intake: null,
    exhaust: null,
    problems: [],
  },
  ...over,
});

const rows = [
  pj('1', { groupId: 'g' }),
  pj('2', { connection: 'offline' }),
  pj('3', { connection: 'unprotected', errors: '0001', groupId: 'g' }),
  pj('4', { connection: 'unauthorized' }),
  pj('5'),
];
const ids = (s: Set<string>) => [...s].sort();

describe('selection', () => {
  test('offline and auth-error projectors can’t be selected', () => {
    expect(rows.filter(isSelectable).map((p) => p.id)).toEqual(['1', '3', '5']);
  });

  test('tri-state counts only selectable rows', () => {
    expect(triState(rows, new Set())).toBe('none');
    expect(triState(rows, new Set(['1']))).toBe('some');
    expect(triState(rows, new Set(['1', '3', '5']))).toBe('all');
  });

  test('toggledAll selects every selectable row, or clears them when any is', () => {
    expect(ids(toggledAll(rows, new Set()))).toEqual(['1', '3', '5']);
    expect(ids(toggledAll(rows, new Set(['1', 'x'])))).toEqual(['x']);
    expect(ids(toggledAll(rows, new Set(['1', '3', '5', 'x'])))).toEqual(['x']);
  });

  test('shift-click range adds selectable rows between anchor and target', () => {
    expect(ids(selectedRange(rows, '5', '1', new Set()))).toEqual(['1', '3', '5']);
    expect(ids(selectedRange(rows, '1', '3', new Set(['5'])))).toEqual(['1', '3', '5']);
    // No anchor on screen: a plain toggle.
    expect(ids(selectedRange(rows, 'gone', '3', new Set(['3'])))).toEqual([]);
  });

  test('Select ▾ presets pick from every projector, selectable only', () => {
    const group: Group = { id: 'g', name: 'Stage', color: '#000000' };
    const status = (o: Partial<Projector['status']>) => ({
      ...(rows[0] as Projector).status,
      ...o,
    });
    const all = [
      pj('1', { status: status({ level: 'warning' }) }),
      // Offline with a warning level would still not be selectable.
      pj('2', { connection: 'offline', status: status({ level: 'error', online: false }) }),
      pj('3', { status: status({ standby: true }) }),
    ];
    expect(ids(presetSelection({ kind: 'online' }, all, new Set()))).toEqual(['1', '3']);
    expect(ids(presetSelection({ kind: 'attention' }, all, new Set()))).toEqual(['1']);
    expect(ids(presetSelection({ kind: 'standby' }, all, new Set()))).toEqual(['3']);
    expect(ids(presetSelection({ kind: 'invert' }, rows, new Set(['1'])))).toEqual(['3', '5']);
    expect(ids(presetSelection({ kind: 'group', group }, rows, new Set()))).toEqual(['1', '3']);
  });
});

describe('dispatch toast', () => {
  test('the toast counts, names nobody, and tells lens-locked skips apart', () => {
    const r = {
      command: 'VXX:LNSI2=+00100',
      label: 'Lens Shift H',
      ok: 1,
      total: 6,
      failed: [],
      skipped: ['1', '2', '3', '4', '5'].map((id) => ({ id, name: 'PT-RQ35K2' })),
      summary: '',
    };
    const t = dispatchToast({ ...r, lensLocked: ['1', '2', '3', '4'] });
    expect(t).toEqual({
      text: 'Lens Shift H: 1/6 OK, 1 skipped, 4 lens locked',
      ok: false,
      onlyLensLocked: false,
    });
    const all = r.skipped.map((p) => p.id);
    expect(dispatchToast({ ...r, lensLocked: all }).onlyLensLocked).toBe(true);
  });
});

describe('sending', () => {
  afterEach(() => {
    control.cancel();
    control.toast = null;
    selection.clear();
    live.projectors = [];
    vi.restoreAllMocks();
  });

  test('a locked projector skipped for another reason is not called lens locked', async () => {
    live.projectors = [pj('1'), pj('2', { lensLocked: true })];
    vi.spyOn(api, 'act').mockResolvedValue({
      command: 'PON',
      label: 'Power On',
      ok: 1,
      total: 2,
      failed: [],
      skipped: [{ id: '2', name: 'PT-RZ970' }],
      summary: '',
    });
    selection.set(new Set(['1', '2']));
    control.request(act.power(true), (c) => c);
    control.confirm();

    await vi.waitFor(() => expect(control.toast).not.toBeNull());
    expect(control.toast?.text).toBe('Power On: 1/2 OK, 1 skipped');
  });

  test('a send goes to the projectors asked about, its lock skips as the app names them', async () => {
    live.projectors = [pj('1', { lensLocked: true }), pj('2', { lensLocked: true }), pj('3')];
    const sent = vi.spyOn(api, 'act').mockResolvedValue({
      command: 'VXX:LNSI1=+00000',
      label: 'Lens Home',
      ok: 0,
      total: 2,
      failed: [],
      skipped: ['1', '2'].map((id) => ({ id, name: 'PT-RQ35K2' })),
      lensLocked: ['1', '2'],
      summary: '',
    });
    selection.set(new Set(['1', '2']));
    control.request(act.lensHome(), (c) => c);
    expect(control.pending?.ids).toEqual(['1', '2']);

    // The operator picks another projector while the dialog is open.
    selection.set(new Set(['3']));
    control.confirm();

    await vi.waitFor(() => expect(control.toast).not.toBeNull());
    expect(sent).toHaveBeenCalledWith(expect.objectContaining({ targets: ['1', '2'] }));
    expect(control.toast?.text).toBe('Lens Home: 0/2 OK, 2 lens locked');
  });
});
