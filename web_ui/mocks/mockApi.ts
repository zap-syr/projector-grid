/**
 * Dev-only fake of the app's API (`npm run dev:mock`), built on the same
 * golden fixtures the contract test checks. Viewer PIN 1234, Operator PIN
 * 5678 (*Allow control* on). Every 2 s one online projector's intake
 * temperature drifts, so live updates are visible.
 */
import { randomUUID } from 'node:crypto';
import { readFileSync } from 'node:fs';
import type { IncomingMessage, ServerResponse } from 'node:http';
import { resolve } from 'node:path';

import type { Plugin } from 'vite';

import { mockPreview } from './mockPreview.ts';
import { mockValues } from './mockValues.ts';

import type {
  AcknowledgeRequest,
  Action,
  ActionRequest,
  Alert,
  AlertRule,
  AlertSeverity,
  Alignment,
  AlignmentPresetId,
  AlignmentStepOrder,
  Config,
  Confirmations,
  ErrorItem,
  Group,
  Panel,
  PanelItem,
  PanelPage,
  PanelValue,
  PanelValuesRequest,
  Problem,
  Projector,
  Role,
} from '../src/lib/api/types.ts';

const FIXTURES = resolve(import.meta.dirname, '../../test/fixtures/api');
const VIEWER_PIN = '1234';
const OPERATOR_PIN = '5678';

const load = <T>(name: string): T =>
  JSON.parse(readFileSync(resolve(FIXTURES, `${name}.json`), 'utf8')) as T;

const GROUPS: Group[] = [...load<Group[]>('groups'), { id: 'g3', name: 'Lobby', color: '#12B5CB' }];

/** A choice item as the app sends it, its options skipped on the series [notOn]. */
function choiceItem(
  id: string,
  label: string,
  show: 'buttons' | 'dropdown',
  notOn: string[],
  options: [string, string][],
): PanelItem {
  return {
    id,
    kind: 'choice',
    label,
    options: options.map(([option, text]) => ({ id: option, label: text, notOn })),
    show,
    pick: null,
    sendLabel: 'Set',
    range: null,
    steps: null,
    hasValue: true,
    confirm: 'customCommands',
    dangerous: false,
    notOn,
  };
}

/** The lens type as a dropdown and the lens throw type as buttons. */
function withLensItems(panel: Panel): Panel {
  const items = [
    choiceItem(
      'i-13',
      'Lens type',
      'dropdown',
      ['RZ970'],
      ['6', '8', '10', '20', '30', '40', '50', '90', '95'].map((n) => [
        `et-d75le${n}`,
        `ET-D75LE${n}`,
      ]),
    ),
    choiceItem(
      'i-14',
      'Lens throw type',
      'buttons',
      ['RQ35K'],
      [
        ['normal', 'Normal'],
        ['ultra-short-throw', 'Ultra short throw'],
        ['ultra-short-throw-zoom', 'Ultra short throw zoom'],
      ],
    ),
  ];
  return {
    ...panel,
    pages: panel.pages.map((p) => ({
      ...p,
      cards: p.cards.map((c) => (c.id === 'c-2' ? { ...c, items: [...c.items, ...items] } : c)),
    })),
  };
}

/** A page with one of each item that has a value, and names too long for their row. */
function valuesPage(panel: Panel): PanelPage {
  const [mode, qpd, status, contrast] = ['i-1', 'i-2', 'i-3', 'i-10'].map((id) =>
    panel.pages
      .flatMap((p) => p.cards)
      .flatMap((c) => c.items)
      .find((i) => i.id === id),
  ) as [PanelItem, PanelItem, PanelItem, PanelItem];
  const colors: [string, string][] = [
    ['blue', 'Blue'],
    ['black', 'Black'],
    ['user-logo', 'User logo'],
    ['default-logo', 'Default logo'],
  ];
  const long = 'Projection method of the balcony wall, left and right';
  return {
    id: 'p-3',
    name: 'Values',
    cards: [
      {
        id: 'c-20',
        title: 'Picture',
        icon: 'image',
        collapsed: false,
        items: [
          { ...mode, id: 'i-20' },
          { ...qpd, id: 'i-21', label: 'Quad Pixel Drive', notOn: [] },
          { ...contrast, id: 'i-22' },
        ],
      },
      {
        id: 'c-21',
        title: 'Show',
        icon: 'star',
        collapsed: false,
        items: [
          choiceItem('i-23', 'Back color', 'buttons', [], colors),
          { ...qpd, id: 'i-24', label: 'Freeze', notOn: [] },
          { ...status, id: 'i-25' },
        ],
      },
      {
        id: 'c-22',
        title: 'Long names',
        icon: 'tune',
        collapsed: false,
        items: [
          { ...mode, id: 'i-26', label: long },
          { ...contrast, id: 'i-27', label: long },
          choiceItem('i-28', long, 'buttons', [], colors),
        ],
      },
    ],
  };
}

/** A page of numbers shown as sliders: one around zero, one in hundredths, one that is skipped. */
function slidersPage(panel: Panel): PanelPage {
  const items = panel.pages.flatMap((p) => p.cards).flatMap((c) => c.items);
  const [contrast, gamma, brightness] = ['i-10', 'i-11', 'i-15'].map((id) =>
    items.find((i) => i.id === id),
  ) as [PanelItem, PanelItem, PanelItem];
  const slider = (item: PanelItem, id: string): PanelItem => ({ ...item, id, show: 'slider' });
  const range = { step: 1, decimals: 0 };
  return {
    id: 'p-4',
    name: 'Sliders',
    cards: [
      {
        id: 'c-30',
        title: 'Picture',
        icon: 'image',
        collapsed: false,
        items: [
          slider(contrast, 'i-30'),
          slider(brightness, 'i-31'),
          slider({ ...gamma, notOn: [] }, 'i-32'),
          { ...contrast, id: 'i-33', label: 'Sharpness' },
        ],
      },
      {
        id: 'c-31',
        title: 'Audio',
        icon: 'audio',
        collapsed: false,
        items: [
          {
            ...slider(contrast, 'i-34'),
            label: 'Audio balance',
            range: { ...range, min: -16, max: 16, start: 0, value: 0 },
          },
          {
            ...slider(contrast, 'i-35'),
            label: 'Volume',
            range: { ...range, min: 0, max: 63, start: 0, value: 20 },
            notOn: ['RQ35K'],
          },
        ],
      },
    ],
  };
}

/** A page of numbers without a send button, in both looks, with the names a phone has to cut. */
function atOncePage(panel: Panel): PanelPage {
  const items = panel.pages.flatMap((p) => p.cards).flatMap((c) => c.items);
  const [mode, qpd, contrast, gamma, brightness] = ['i-1', 'i-2', 'i-10', 'i-11', 'i-15'].map(
    (id) => items.find((i) => i.id === id),
  ) as [PanelItem, PanelItem, PanelItem, PanelItem, PanelItem];
  const atOnce = (item: PanelItem, entry: string, id: string): PanelItem => ({
    ...item,
    id,
    send: 'atOnce',
    entry,
  });
  const volume = { min: 0, max: 63, step: 1, decimals: 0, start: 0, value: 20 };
  const long = 'Projection method of the balcony wall, left and right';
  return {
    id: 'p-5',
    name: 'At once',
    cards: [
      {
        id: 'c-40',
        title: 'Picture',
        icon: 'image',
        collapsed: false,
        items: [
          { ...mode, id: 'i-40' },
          { ...atOnce(contrast, 'contrast', 'i-41'), show: 'slider' },
          { ...atOnce(brightness, 'brightness', 'i-42'), show: null },
        ],
      },
      {
        id: 'c-41',
        title: 'Audio',
        icon: 'audio',
        collapsed: false,
        items: [
          { ...qpd, id: 'i-43', label: 'Audio mute', notOn: [] },
          {
            ...atOnce(contrast, 'volume', 'i-44'),
            label: 'Volume',
            show: 'slider',
            range: volume,
            notOn: ['RZ970'],
          },
          { ...contrast, id: 'i-45', label: 'Level', show: 'slider', range: volume },
        ],
      },
      {
        id: 'c-42',
        title: 'Long names',
        icon: 'tune',
        collapsed: false,
        items: [
          { ...atOnce(contrast, 'contrast', 'i-46'), label: long, show: 'slider' },
          { ...atOnce(contrast, 'contrast', 'i-47'), label: long },
          { ...atOnce(gamma, 'hlg-system-gamma', 'i-48'), show: 'slider', notOn: [] },
          { ...atOnce(gamma, 'hlg-system-gamma', 'i-49'), notOn: [] },
        ],
      },
    ],
  };
}

const ERROR_F011: ErrorItem = { code: 'F011', name: 'Shutter error', severity: 'critical' };
const ERROR_F204: ErrorItem = { code: 'F204', name: 'Fan warning', severity: 'warning' };
const ERROR_H001: ErrorItem = {
  code: 'H001',
  name: 'Replace the internal clock battery',
  severity: 'warning',
};

const RULE_LABELS: Record<AlertRule, string> = {
  offline: 'Offline',
  error: 'Projector error',
  'signal-lost': 'Signal lost',
  'intake-temp': 'Intake temperature',
  'exhaust-temp': 'Exhaust temperature',
};

/** One alert like `alertJson`; [minutesAgo] sets `since`. */
function alert(
  p: Projector,
  rule: AlertRule,
  severity: AlertSeverity,
  value: string,
  minutesAgo: number,
  extra: Partial<Alert> = {},
): Alert {
  const item = extra.item ?? '';
  return {
    id: `${p.id}|${rule}|${item}`,
    projectorId: p.id,
    projector: p.name,
    ip: p.ip,
    rule,
    label: RULE_LABELS[rule],
    item,
    severity,
    value,
    since: new Date(Date.now() - minutesAgo * 60_000).toISOString(),
    acknowledged: false,
    restoredAt: null,
    ...extra,
  };
}

const THRESHOLDS = load<Config>('config').thresholds;
const LEVEL_RANK: Record<Problem['level'], number> = { none: 0, warning: 1, error: 2, offline: 3 };

/** `monitoringStatusOf`, enough of it for the mock wall. */
function statusOf(p: Projector, alerts: Alert[]): Projector['status'] {
  const own = alerts.filter((a) => a.projectorId === p.id);
  const online = p.connection === 'connected' || p.connection === 'unprotected';
  const problem = (o: Omit<Problem, 'since'> & { since?: string | null }): Problem => ({
    since: null,
    ...o,
  });
  if (p.connection === 'offline') {
    const since = own.find((a) => a.rule === 'offline')?.since ?? null;
    return {
      level: 'offline',
      online: false,
      standby: false,
      intake: null,
      exhaust: null,
      problems: [
        problem({
          level: 'offline',
          kind: 'offline',
          badge: 'Offline',
          title: 'Offline',
          value: 'No answer',
          flag: 'Offline',
          since,
        }),
      ],
    };
  }
  const problems: Problem[] = [];
  if (p.connection === 'unauthorized') {
    problems.push(
      problem({
        level: 'warning',
        kind: 'login',
        badge: 'Wrong login',
        title: 'Wrong login',
        value: 'Check the login',
        flag: 'Login',
      }),
    );
  }
  for (const e of p.errorItems) {
    problems.push(
      problem({
        level: e.severity === 'critical' ? 'error' : 'warning',
        kind: 'projectorError',
        badge: `${e.severity === 'critical' ? 'Error' : 'Warning'} ${e.code}`,
        title: e.name ?? 'Projector error',
        value: e.code,
        flag: e.code,
        since: own.find((a) => a.rule === 'error' && a.item === e.code)?.since ?? null,
      }),
    );
  }
  let intake: Projector['status']['intake'] = null;
  let exhaust: Projector['status']['exhaust'] = null;
  for (const a of own) {
    if (a.restoredAt !== null) continue;
    const level = a.severity === 'critical' ? 'error' : 'warning';
    if (a.rule === 'intake-temp' || a.rule === 'exhaust-temp') {
      const isIntake = a.rule === 'intake-temp';
      const t = isIntake ? THRESHOLDS.intake : THRESHOLDS.exhaust;
      if (isIntake) intake = a.severity;
      else exhaust = a.severity;
      problems.push(
        problem({
          level,
          kind: 'temperature',
          badge: isIntake ? 'Intake hot' : 'Exhaust hot',
          title: a.label,
          value: `${a.value}, limit ${a.severity === 'critical' ? t.hot : t.warm} °C`,
          flag: a.value,
          since: a.since,
        }),
      );
    } else if (a.rule === 'signal-lost') {
      problems.push(
        problem({
          level,
          kind: 'signal',
          badge: 'Signal lost',
          title: 'Signal lost',
          value: a.value,
          flag: 'No signal',
          since: a.since,
        }),
      );
    }
  }
  problems.sort((a, b) => LEVEL_RANK[b.level] - LEVEL_RANK[a.level]);
  return {
    level: problems[0]?.level ?? 'none',
    online,
    standby: online && p.power === 'standby',
    intake,
    exhaust,
    problems,
  };
}

/** A spread of alerts over the wall: every rule, new, acknowledged and a returned signal. */
function seedAlerts(projectors: Projector[]): Alert[] {
  const at = (n: number) => projectors[n - 1] as Projector;
  return [
    alert(at(15), 'signal-lost', 'critical', 'No signal on SDI 1', 3),
    alert(at(17), 'signal-lost', 'critical', 'Back after 4 s', 8, {
      restoredAt: new Date(Date.now() - 8 * 60_000 + 4000).toISOString(),
    }),
    alert(at(9), 'error', 'critical', 'Shutter error (F011)', 22, { item: 'F011' }),
    alert(at(9), 'error', 'warning', 'Fan warning (F204)', 22, { item: 'F204' }),
    alert(at(21), 'offline', 'critical', 'No answer', 5),
    alert(at(24), 'offline', 'critical', 'No answer', 5),
    alert(at(5), 'intake-temp', 'warning', '43 °C', 15),
    alert(at(13), 'exhaust-temp', 'critical', '67 °C', 40, { acknowledged: true }),
    alert(at(20), 'error', 'warning', 'Replace the internal clock battery (H001)', 308, {
      item: 'H001',
      acknowledged: true,
    }),
  ];
}

/**
 * A 6×4 wall of 24 projectors (Stage, Balcony, Lobby, one row ungrouped)
 * cloned from the fixture's healthy projector, with a spread of states so
 * sorting, filters and group summaries have something to show.
 */
function wall(): Projector[] {
  const template = load<Projector[]>('projectors').find((p) => p.id === 'n2') as Projector;
  const rowGroup = ['g1', 'g2', 'g3', null];
  return Array.from({ length: 24 }, (_, i) => {
    const row = Math.floor(i / 6);
    const n = String(i + 1).padStart(2, '0');
    const p: Projector = {
      ...template,
      id: `m${n}`,
      name: `PJ-${n}`,
      ip: `192.168.0.${110 + i}`,
      serial: `SH42130${n}`,
      groupId: rowGroup[row] ?? null,
      x: 20 + (i % 6) * 160,
      y: 40 + row * 140,
      runtime: `${8200 + i * 37}H`,
      lightRuntime: `${1400 + i * 11}H`,
      intakeTemp: `${30 + (i % 9)}°C`,
      exhaustTemp: `${42 + (i % 7) * 3}°C`,
      testPattern: ['OTS:07', 'OTS:00', 'OTS:70', 'OTS:00', 'OTS:01', 'OTS:87'][i % 6] ?? null,
    };
    if (i === 3) Object.assign(p, { power: 'cooling', shutter: 'closed' });
    if (i === 4) p.intakeTemp = '43°C';
    if (i === 8) {
      p.errors = 'F011 F204';
      p.errorItems = [ERROR_F011, ERROR_F204];
    }
    if (i === 12) p.exhaustTemp = '67°C';
    if (i === 19) {
      p.errors = 'H001';
      p.errorItems = [ERROR_H001];
    }
    if (i === 10)
      Object.assign(p, { connection: 'unauthorized', power: 'standby', shutter: 'closed' });
    if (i === 14) Object.assign(p, { shutter: 'closed', signal: 'NO SIGNAL' });
    // The longest labels side by side, to check the cards' layout.
    if (i === 16) Object.assign(p, { power: 'standby', shutter: 'closed', signal: 'NO SIGNAL' });
    if (i === 17) Object.assign(p, { power: 'turningOn', shutter: 'closed', signal: 'NO SIGNAL' });
    if (i === 20 || i === 23) {
      Object.assign(p, {
        connection: 'offline',
        power: 'standby',
        shutter: 'closed',
        input: '-',
        signal: '-',
        testPattern: null,
        runtime: '-',
        lightRuntime: '-',
        intakeTemp: '-',
        exhaustTemp: '-',
        acVoltage: '-',
        errors: '-',
        lastSeen: new Date(Date.now() - 5 * 60_000).toISOString(),
      });
    }
    return p;
  });
}

const CARD_W = 140;
const CARD_H = 100;

/** `neighbours()` from `card_layout.dart`: per side the nearest card ≤ 60 px away, overlapping ≥ 50 %. */
function neighbours(f: Projector, all: Projector[], diagonals: boolean): Set<string> {
  const best = new Map<string, [string, number]>();
  const offer = (key: string, id: string, d: number) => {
    const cur = best.get(key);
    if (!cur || d < cur[1]) best.set(key, [id, d]);
  };
  for (const n of all) {
    if (n.id === f.id) continue;
    const hGap = Math.max(n.x - (f.x + CARD_W), f.x - (n.x + CARD_W));
    const vGap = Math.max(n.y - (f.y + CARD_H), f.y - (n.y + CARD_H));
    const hOverlap = Math.min(n.x, f.x) + CARD_W - Math.max(n.x, f.x);
    const vOverlap = Math.min(n.y, f.y) + CARD_H - Math.max(n.y, f.y);
    const right = n.x > f.x;
    const below = n.y > f.y;
    if (hGap <= 60 && vOverlap >= CARD_H / 2 && hGap >= vGap) {
      offer(right ? 'r' : 'l', n.id, hGap);
    } else if (vGap <= 60 && hOverlap >= CARD_W / 2 && vGap > hGap) {
      offer(below ? 'b' : 't', n.id, vGap);
    } else if (diagonals && hGap >= 0 && vGap >= 0 && hGap <= 60 && vGap <= 60) {
      offer(`${below ? 'b' : 't'}${right ? 'r' : 'l'}`, n.id, hGap + vGap);
    }
  }
  return new Set([...best.values()].map(([id]) => id));
}

const PRESET_DEFAULTS: Record<AlignmentPresetId, [string | null, string | null]> = {
  geometry: ['OTS:07', 'OTS:70'],
  color: ['OTS:01', null],
  custom: [null, null],
};

export function mockApi(): Plugin {
  const sessions = new Map<string, Role>();
  const streams = new Set<ServerResponse>();
  /** The session each stream was opened with: some events are for operators alone. */
  const streamTokens = new WeakMap<ServerResponse, string>();
  /** Counts the numbers that got through, like the app. */
  let sentNumbers = 0;
  const projectors = wall();
  const previews = mockPreview(projectors);
  let alertList = seedAlerts(projectors);
  /** The app's default web policy; `POST /api/mock/confirmations` changes it, e.g. `{"power":"never"}`. */
  let confirmations = load<Config>('config').confirmations;
  /**
   * The app's command panel: the golden fixture's two pages with the lens
   * type items on its Lens card, a page of values, one of sliders and one of
   * numbers without a send button; `POST /api/mock/panel` edits it.
   */
  const pagesOf = withLensItems(load<Panel>('panel'));
  let commandPanel: Panel = {
    ...pagesOf,
    pages: [...pagesOf.pages, valuesPage(pagesOf), slidersPage(pagesOf), atOncePage(pagesOf)],
    // A mixed project, by row of the wall: Balcony is a series that skips some
    // items (the panel's lines), and the ungrouped row's model is not known.
    series: Object.fromEntries(
      projectors.map((p, i) => [p.id, ['RQ35K', 'RZ970', 'RQ35K'][Math.floor(i / 6)] ?? null]),
    ),
  };
  const values = mockValues(projectors, () => commandPanel);
  for (const p of projectors) p.status = statusOf(p, alertList);
  const alertsJson = () => ({ now: new Date().toISOString(), alerts: alertList });
  /** A projector's event, with its status worked out again like the app's. */
  const pushProjector = (p: Projector) => {
    p.status = statusOf(p, alertList);
    for (const s of streams) sse(s, 'projector', p);
  };
  const pushAlerts = () => {
    for (const s of streams) sse(s, 'alerts', alertsJson());
    // An alert alone changes a status, as `monitoringStatusProvider` does.
    for (const p of projectors) {
      const next = statusOf(p, alertList);
      if (JSON.stringify(next) !== JSON.stringify(p.status)) pushProjector(p);
    }
  };

  /** Like `parseAlertAcknowledge`; acknowledging a returned signal clears it. */
  function acknowledge(body: AcknowledgeRequest): number | null {
    const test: ((a: Alert) => boolean) | null =
      'ids' in body
        ? (a) => body.ids.includes(a.id)
        : 'projectorId' in body
          ? (a) => a.projectorId === body.projectorId
          : 'rule' in body
            ? (a) => a.rule === body.rule
            : 'all' in body && body.all === true
              ? () => true
              : null;
    if (!test) return null;
    const hits = alertList.filter((a) => !a.acknowledged && test(a));
    alertList = alertList
      .filter((a) => !(hits.includes(a) && a.restoredAt !== null))
      .map((a) => (hits.includes(a) ? { ...a, acknowledged: true } : a));
    pushAlerts();
    return hits.length;
  }

  /**
   * Every 20 s PJ-03 loses its signal, and gets it back 20 s later ("Back
   * after 3 s"), so the toast, the sound and the rail's pulse can be seen.
   */
  let dropout = false;
  function blip() {
    const p = projectors[2] as Projector;
    const id = `${p.id}|signal-lost|`;
    dropout = !dropout;
    if (dropout) {
      alertList = [
        ...alertList.filter((a) => a.id !== id),
        alert(p, 'signal-lost', 'critical', 'No signal on SDI 1', 0),
      ];
    } else {
      alertList = alertList.map((a) =>
        a.id === id && !a.acknowledged
          ? {
              ...a,
              value: 'Back after 3 s',
              restoredAt: new Date(Date.parse(a.since) + 3000).toISOString(),
            }
          : a,
      );
    }
    pushAlerts();
  }

  // ── Alignment mode, like alignment_provider.dart ──────────────────────
  const alignment: Alignment = {
    active: false,
    busy: false,
    focusedId: null,
    roles: {},
    preset: 'geometry',
    focusedPattern: 'OTS:07',
    othersPattern: 'OTS:70',
    showNeighbours: false,
    includeDiagonals: false,
    showAll: false,
    stepOrder: 'layout',
  };
  /** Shutter and pattern on entry, put back on exit. */
  const saved = new Map<string, [Projector['shutter'], string | null]>();

  function applyRoles() {
    if (alignment.active) {
      const scope = projectors.filter((p) => saved.has(p.id));
      const focused = scope.find((p) => p.id === alignment.focusedId);
      const open =
        focused && alignment.showNeighbours && !alignment.showAll
          ? neighbours(focused, scope, alignment.includeDiagonals)
          : new Set<string>();
      alignment.roles = Object.fromEntries(
        scope.map((p) => [
          p.id,
          p.id === alignment.focusedId
            ? 'focused'
            : alignment.showAll || open.has(p.id)
              ? 'shown'
              : 'closed',
        ]),
      );
      for (const p of scope) {
        const role = alignment.roles[p.id];
        if (role === 'closed') p.shutter = 'closed';
        else {
          p.shutter = 'open';
          p.testPattern =
            role === 'focused'
              ? alignment.focusedPattern
              : (alignment.othersPattern ?? alignment.focusedPattern);
        }
        pushProjector(p);
      }
    }
    for (const s of streams) sse(s, 'alignment', alignment);
  }

  async function alignmentOp(op: string, body: Record<string, unknown>) {
    // Projectors are kept in layout order; a stable sort keeps it for a shared IP.
    const ipKey = (ip: string) =>
      ip
        .split('.')
        .map((o) => o.padStart(3, '0'))
        .join('.');
    const scope = projectors.filter((p) => saved.has(p.id));
    const order =
      alignment.stepOrder === 'ip'
        ? [...scope].sort((a, b) => ipKey(a.ip).localeCompare(ipKey(b.ip)))
        : scope;
    const step = (d: number) => {
      const i = order.findIndex((p) => p.id === alignment.focusedId);
      alignment.focusedId = order[(i + d + order.length) % order.length]?.id ?? null;
    };
    switch (op) {
      case 'enter': {
        if (alignment.active) break;
        const targets = (body.targets as string[] | undefined) ?? [];
        const online = projectors.filter(
          (p) =>
            (p.connection === 'connected' || p.connection === 'unprotected') &&
            (targets.length < 2 || targets.includes(p.id)),
        );
        alignment.busy = true;
        applyRoles();
        await new Promise((r) => setTimeout(r, 900));
        for (const p of online) saved.set(p.id, [p.shutter, p.testPattern]);
        alignment.focusedId = (online.find((p) => targets.includes(p.id)) ?? online[0])?.id ?? null;
        Object.assign(alignment, { active: true, busy: false, showAll: false });
        break;
      }
      case 'exit':
        Object.assign(alignment, { active: false, busy: true, roles: {} });
        applyRoles();
        await new Promise((r) => setTimeout(r, 700));
        for (const p of projectors) {
          const s = saved.get(p.id);
          if (!s) continue;
          [p.shutter, p.testPattern] = s;
          pushProjector(p);
        }
        saved.clear();
        Object.assign(alignment, { busy: false, focusedId: null });
        break;
      case 'next':
        step(1);
        break;
      case 'prev':
        step(-1);
        break;
      case 'focus':
        if (saved.has(body.id as string)) alignment.focusedId = body.id as string;
        break;
      case 'neighbours':
        alignment.showNeighbours = !alignment.showNeighbours;
        break;
      case 'diagonals':
        alignment.includeDiagonals = !alignment.includeDiagonals;
        break;
      case 'showAll':
        if (alignment.active) alignment.showAll = !alignment.showAll;
        break;
      case 'preset': {
        const preset = body.preset as AlignmentPresetId;
        const [f, o] = PRESET_DEFAULTS[preset];
        alignment.preset = preset;
        alignment.focusedPattern = f ?? alignment.focusedPattern;
        if (preset !== 'custom') alignment.othersPattern = o;
        break;
      }
      case 'focusedPattern':
        alignment.focusedPattern = body.code as string;
        break;
      case 'othersPattern':
        alignment.othersPattern = body.code as string | null;
        break;
      case 'stepOrder':
        alignment.stepOrder = body.order as AlignmentStepOrder;
        break;
      default:
        return null;
    }
    applyRoles();
    return alignment;
  }

  const send = (res: ServerResponse, status: number, body?: unknown, headers = {}) => {
    res.writeHead(status, { 'content-type': 'application/json', ...headers });
    res.end(body === undefined ? undefined : JSON.stringify(body));
  };
  const sse = (res: ServerResponse, name: string, data: unknown) =>
    res.write(`event: ${name}\ndata: ${JSON.stringify(data)}\n\n`);

  const token = (req: IncomingMessage) =>
    /(?:^|;\s*)pg_session=([^;]+)/.exec(req.headers.cookie ?? '')?.[1] ?? null;

  const readBody = (req: IncomingMessage) =>
    new Promise<string>((done) => {
      let body = '';
      req.on('data', (chunk: Buffer) => (body += chunk.toString()));
      req.on('end', () => done(body));
    });

  function drift() {
    const online = projectors.filter((p) => p.connection !== 'offline');
    const p = online[Math.floor(Math.random() * online.length)];
    if (!p) return;
    const current = Number.parseInt(p.intakeTemp, 10);
    const base = Number.isNaN(current) ? 35 : current;
    p.intakeTemp = `${Math.max(28, Math.min(47, base + (Math.random() < 0.5 ? -1 : 1)))}°C`;
    pushProjector(p);
  }

  /**
   * A press on a panel item, like the app: the item and option must still be
   * on the panel (else null, a 409), the command is never shown, and the
   * projectors are reached the way any other action reaches them. A number the
   * item does not take is null as well (the app answers 400).
   */
  function pressPanel(
    press: Extract<Action, { panel: unknown }>['panel'],
    targets: Projector[],
    named?: string[],
  ) {
    const { item, option, value, step } = press;
    const found = commandPanel.pages
      .flatMap((p) => p.cards)
      .flatMap((c) => c.items)
      .find((i) => i.id === item);
    if (!found || found.kind === 'unknown') return null;
    const choice = found.options.find((o) => o.id === option);
    if (found.kind === 'choice' && !choice) return null;
    if (found.kind === 'value' && (value === undefined || !found.range)) return null;
    if (found.kind === 'step' && step === undefined) return null;
    const words = () => {
      if (found.kind === 'choice') return choice?.label;
      if (found.kind === 'toggle') return option === 'on' ? 'On' : 'Off';
      if (found.kind === 'value') return value?.toFixed(found.range?.decimals);
      return step === '-' ? found.steps?.minus : found.steps?.plus;
    };
    const label = ['choice', 'toggle', 'value', 'step'].includes(found.kind)
      ? `${found.label}: ${words()}`
      : found.label;
    const notOn = choice?.notOn ?? found.notOn;
    const supported = (p: Projector) =>
      (named === undefined || named.includes(p.id)) &&
      !notOn.includes(commandPanel.series[p.id] ?? '');
    // Lens lock holds back the mock panel's items of the lens groups, and its
    // lens throw type (`i-14`).
    const locked = (p: Projector) =>
      (found.confirm.startsWith('lens') || found.id === 'i-14') && p.lensLocked;
    const reachable = targets.filter(
      (p) =>
        (p.connection === 'connected' || p.connection === 'unprotected') &&
        supported(p) &&
        !locked(p),
    );
    const skipped = targets.filter((p) => !reachable.includes(p));
    for (const p of reachable) values.sent(p.id, found, option ?? null, value ?? null);
    if (found.send === 'atOnce' && found.entry && value !== undefined) {
      for (const p of reachable) {
        const sent = { entry: found.entry, projector: p.id, value, seq: ++sentNumbers };
        for (const s of streams) {
          if (sessions.get(streamTokens.get(s) ?? '') === 'operator') sse(s, 'panelSent', sent);
        }
      }
    }
    return {
      command: item,
      label,
      ok: reachable.length,
      total: targets.length,
      failed: [],
      skipped: skipped.map((p) => ({ id: p.id, name: p.name })),
      lensLocked: targets.filter((p) => supported(p) && locked(p)).map((p) => p.id),
      summary: `${label} - ${reachable.length}/${targets.length} OK`,
      seq: sentNumbers,
    };
  }

  /** Changes the mock projectors like a real command would and reports like the app. */
  function applyAction(action: Exclude<Action, { panel: unknown }>, targets: Projector[]) {
    if ('lensLock' in action) {
      for (const p of targets) {
        p.lensLocked = action.lensLock;
        pushProjector(p);
      }
      const label = action.lensLock ? 'Lens Lock' : 'Lens Unlock';
      const n = targets.length;
      return {
        command: action.lensLock ? 'lensLock' : 'lensUnlock',
        label,
        ok: n,
        total: n,
        failed: [],
        skipped: [],
        summary: `${label} — ${n}/${n} OK`,
      };
    }
    // Every lens motor action: steps, home, calibration (as the app's isLensMotionCommand).
    const lensMotion = 'lens' in action || 'lensCalibration' in action;
    const reachable = targets.filter(
      (p) =>
        (p.connection === 'connected' || p.connection === 'unprotected') &&
        !(lensMotion && p.lensLocked),
    );
    const skipped = targets.filter((p) => !reachable.includes(p));
    let label = 'Lens Step';
    for (const p of reachable) {
      if ('power' in action) {
        label = action.power === 'on' ? 'Power On' : 'Power Standby';
        p.power = action.power === 'on' ? 'on' : 'standby';
      } else if ('shutter' in action) {
        label = { open: 'Shutter Open', close: 'Shutter Close', toggle: 'Shutter Toggle' }[
          action.shutter
        ];
        const opens =
          action.shutter === 'toggle' ? p.shutter !== 'open' : action.shutter === 'open';
        p.shutter = opens ? 'open' : 'closed';
      } else if ('testPattern' in action) {
        label = action.testPattern === 'OTS:00' ? 'Test Pattern Off' : 'Test Pattern';
        p.testPattern = action.testPattern;
      } else if ('osd' in action) {
        label = action.osd === 'on' ? 'OSD On' : 'OSD Off';
      } else if ('input' in action) {
        label = `Input: ${action.input.slice(4)}`;
        p.input = action.input.slice(4);
      } else if ('lensCalibration' in action) {
        label = 'Lens Calibration';
      } else if (action.lens === 'home') {
        label = 'Lens Home';
      }
      pushProjector(p);
    }
    const ref = (p: Projector) => ({ id: p.id, name: p.name });
    const counts = [
      `${reachable.length}/${targets.length} OK`,
      ...(skipped.length ? [`${skipped.length} skipped`] : []),
    ].join(' · ');
    const skippedNames = skipped.length
      ? `. Skipped: ${skipped.map((p) => p.name).join(', ')}`
      : '';
    return {
      command: 'mock',
      label,
      ok: reachable.length,
      total: targets.length,
      failed: [],
      skipped: skipped.map(ref),
      lensLocked: skipped.filter((p) => lensMotion && p.lensLocked).map((p) => p.id),
      summary: `${label} — ${counts}${skippedNames}`,
    };
  }

  async function handle(req: IncomingMessage, res: ServerResponse) {
    const path = req.url?.split('?')[0];
    const t = token(req) ?? '';
    const role = sessions.get(t);
    const readPin = async () =>
      (JSON.parse((await readBody(req)) || '{}') as { pin?: unknown }).pin;

    if (req.method === 'POST' && path === '/api/login') {
      const pin = await readPin();
      const newRole = pin === OPERATOR_PIN ? 'operator' : pin === VIEWER_PIN ? 'viewer' : null;
      if (!newRole) return send(res, 401, { error: 'invalid_pin' });
      const newToken = randomUUID();
      sessions.set(newToken, newRole);
      return send(
        res,
        200,
        { token: newToken, role: newRole, controlAllowed: true },
        { 'set-cookie': `pg_session=${newToken}; Path=/; HttpOnly; SameSite=Strict` },
      );
    }
    if (path === '/api/session') {
      return send(res, 200, {
        projectName: 'Main Hall (mock)',
        authenticated: role !== undefined,
        ...(role ? { role } : {}),
        controlAllowed: true,
      });
    }
    if (!role) return send(res, 401, { error: 'unauthorized' });

    const pv = /^\/api\/preview\/([^/]+)(?:\/(retry|preshow))?$/.exec(path ?? '');
    if (pv) {
      const id = decodeURIComponent(pv[1] ?? '');
      if (pv[2] === 'retry') {
        return previews.retry(id) ? send(res, 204) : send(res, 404, { error: 'not_found' });
      }
      if (pv[2] === 'preshow') {
        if (role !== 'operator') return send(res, 403, { error: 'forbidden' });
        const on = (JSON.parse((await readBody(req)) || '{}') as { on?: unknown }).on;
        return typeof on === 'boolean' && previews.preShow(id, on)
          ? send(res, 200, { on })
          : send(res, 400, { error: 'bad_request' });
      }
      if (!previews.stream(req, res, id)) send(res, 404, { error: 'not_found' });
      return;
    }

    if (req.method === 'POST' && path?.startsWith('/api/alignment/')) {
      if (role !== 'operator') return send(res, 403, { error: 'forbidden' });
      const body = JSON.parse((await readBody(req)) || '{}') as Record<string, unknown>;
      const result = await alignmentOp(path.slice('/api/alignment/'.length), body);
      return result ? send(res, 200, result) : send(res, 400, { error: 'bad_request' });
    }

    switch (path) {
      case '/api/alignment':
        return send(res, 200, alignment);
      case '/api/unlock':
        if ((await readPin()) !== OPERATOR_PIN) return send(res, 401, { error: 'invalid_pin' });
        sessions.set(t, 'operator');
        return send(res, 200, { role: 'operator', controlAllowed: true });
      case '/api/lock':
        sessions.set(t, 'viewer');
        return send(res, 200, { role: 'viewer', controlAllowed: true });
      case '/api/actions': {
        if (role !== 'operator') return send(res, 403, { error: 'forbidden' });
        const body = JSON.parse((await readBody(req)) || '{}') as ActionRequest;
        const targets =
          body.targets === 'all'
            ? projectors
            : Array.isArray(body.targets)
              ? projectors.filter((p) => (body.targets as string[]).includes(p.id))
              : projectors.filter((p) => p.groupId === (body.targets as { group: string }).group);
        if ('panel' in body.action) {
          const pressed = pressPanel(body.action.panel, targets, body.named);
          return pressed ? send(res, 200, pressed) : send(res, 409, { error: 'conflict' });
        }
        return send(res, 200, applyAction(body.action, targets));
      }
      case '/api/panel':
        if (role !== 'operator') return send(res, 403, { error: 'forbidden' });
        return send(res, 200, commandPanel);
      case '/api/panel/values': {
        if (role !== 'operator') return send(res, 403, { error: 'forbidden' });
        const d = values.ask(JSON.parse(await readBody(req)) as PanelValuesRequest);
        return d ? send(res, 200, d) : send(res, 409, { error: 'conflict' });
      }
      case '/api/mock/values': {
        const set = JSON.parse(await readBody(req)) as {
          projector: string;
          values: Record<string, PanelValue | null>;
        };
        values.set(set.projector, set.values);
        return send(res, 204);
      }
      case '/api/mock/panel': {
        // Stands in for editing the panel in the app: `{"removeItem":"i-1"}`
        // drops an item, which makes a page that still shows it get a 409.
        const edit = JSON.parse((await readBody(req)) || '{}') as { removeItem?: string };
        commandPanel = {
          ...commandPanel,
          pages: commandPanel.pages.map((p) => ({
            ...p,
            cards: p.cards.map((c) => ({
              ...c,
              items: c.items.filter((i) => i.id !== edit.removeItem),
            })),
          })),
        };
        for (const s of streams) sse(s, 'panel', {});
        return send(res, 200, commandPanel);
      }
      case '/api/refresh':
        if (role !== 'operator') return send(res, 403, { error: 'forbidden' });
        // About as long as a real cycle over a small project.
        await new Promise((r) => setTimeout(r, 1500));
        return send(res, 200, { polled: true });
      case '/api/logout':
        sessions.delete(token(req) ?? '');
        return send(res, 204, undefined, { 'set-cookie': 'pg_session=; Path=/; Max-Age=0' });
      case '/api/config':
        return send(res, 200, {
          ...load<object>('config'),
          projectName: 'Main Hall (mock)',
          confirmations,
        });
      case '/api/mock/confirmations': {
        // Stands in for the app's Preferences: merges the posted choices into
        // the policy and tells every open page, as the real server does.
        confirmations = {
          ...confirmations,
          ...(JSON.parse((await readBody(req)) || '{}') as Partial<Confirmations>),
        };
        for (const s of streams) sse(s, 'confirmations', confirmations);
        return send(res, 200, confirmations);
      }
      case '/api/projectors':
        return send(res, 200, projectors);
      case '/api/groups':
        return send(res, 200, GROUPS);
      case '/api/alerts':
        return send(res, 200, alertsJson());
      case '/api/alerts/acknowledge': {
        if (role !== 'operator') return send(res, 403, { error: 'forbidden' });
        const n = acknowledge(JSON.parse((await readBody(req)) || '{}') as AcknowledgeRequest);
        return n === null
          ? send(res, 400, { error: 'bad_request' })
          : send(res, 200, { acknowledged: n });
      }
      case '/api/events': {
        res.writeHead(200, { 'content-type': 'text/event-stream', 'cache-control': 'no-store' });
        res.write('retry: 3000\n\n');
        sse(res, 'access', { role, controlAllowed: true });
        sse(res, 'snapshot', {
          projectName: 'Main Hall (mock)',
          generation: 1,
          projectors,
          groups: GROUPS,
        });
        sse(res, 'alignment', alignment);
        sse(res, 'alerts', alertsJson());
        sse(res, 'confirmations', confirmations);
        sse(res, 'panel', {});
        const tab = values.open((d) => sse(res, 'panelValues', d));
        sse(res, 'stream', tab.event);
        streams.add(res);
        streamTokens.set(res, t);
        req.on('close', () => {
          streams.delete(res);
          tab.close();
        });
        return;
      }
      default:
        return send(res, 404, { error: 'not_found' });
    }
  }

  return {
    name: 'projector-grid-mock-api',
    configureServer(server) {
      const timer = setInterval(drift, 2000);
      const blipTimer = setInterval(blip, 20_000);
      server.httpServer?.on('close', () => {
        clearInterval(timer);
        clearInterval(blipTimer);
      });
      server.middlewares.use((req, res, next) => {
        if (req.url?.startsWith('/api/')) void handle(req, res);
        else next();
      });
    },
  };
}
