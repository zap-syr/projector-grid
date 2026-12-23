/**
 * The mock's current values (`POST /api/panel/values` and the `panelValues`
 * events): every projector has a value of its own for each panel item, read
 * one after another like the app does, and a command changes it after a while.
 *
 * Of each row of the wall the third projector does not say what it has, and
 * the fourth does not take what it is sent.
 */
import { randomUUID } from 'node:crypto';

import type {
  Panel,
  PanelItem,
  PanelValue,
  PanelValues,
  PanelValuesRequest,
  Projector,
} from '../src/lib/api/types.ts';

const RENEW_WITHIN = 60;
/** The app waits this long after another projector is named, then reads. */
const SETTLE_MS = 300;
const ANSWER_MS = 80;
/** From a command to the answer that shows what came of it. */
const TAKES_MS = 1200;

const LENSES = ['ET-D75LE20', 'ET-D3LEW60', 'ET-D75LE95'];

type Reading = Pick<PanelValue, 'state' | 'option' | 'number'>;

const NOTHING: Reading = { state: 'awaited', option: null, number: null };
const NOT_READABLE: Reading = { state: 'notReadable', option: null, number: null };

interface Tab {
  tell: (d: PanelValues) => void;
  revision: number;
  ask: PanelValuesRequest | null;
  timers: NodeJS.Timeout[];
}

export function mockValues(projectors: Projector[], panel: () => Panel) {
  /** By projector, then item: what it has, and what of it has been read. */
  const has = new Map<string, Map<string, Reading>>();
  const read = new Map<string, Map<string, PanelValue>>();
  const tabs = new Map<string, Tab>();

  const of = <T>(all: Map<string, Map<string, T>>, id: string): Map<string, T> => {
    const mine = all.get(id) ?? new Map<string, T>();
    all.set(id, mine);
    return mine;
  };
  const row = (id: string) => projectors.findIndex((p) => p.id === id) % 6;
  const items = () => panel().pages.flatMap((p) => p.cards.flatMap((c) => c.items));

  /** A value that differs from projector to projector. */
  function first(projector: string, item: PanelItem): Reading {
    const n = projectors.findIndex((p) => p.id === projector);
    if (row(projector) === 2 && item.kind !== 'toggle') return NOT_READABLE;
    if (item.kind === 'choice') {
      const option = item.options[(n + 3) % item.options.length]?.id ?? null;
      return { state: 'known', option, number: null };
    }
    if (item.kind === 'toggle') {
      return { state: 'known', option: n % 2 === 0 ? 'on' : 'off', number: null };
    }
    return { state: 'known', option: null, number: item.range?.value ?? item.range?.start ?? 0 };
  }

  function now(projector: string, item: PanelItem): Reading {
    const mine = of(has, projector);
    const value = mine.get(item.id) ?? first(projector, item);
    mine.set(item.id, value);
    return value;
  }

  function word(tab: Tab): PanelValues {
    const projector = tab.ask?.projector ?? null;
    const known = projector === null ? undefined : read.get(projector);
    return {
      revision: ++tab.revision,
      projector,
      values: Object.fromEntries(
        (tab.ask?.items ?? []).flatMap((id) => {
          const value = known?.get(id);
          return value ? [[id, value] as const] : [];
        }),
      ),
      lens:
        tab.ask?.lens && projector !== null && row(projector) !== 2
          ? (LENSES[row(projector) % LENSES.length] ?? null)
          : null,
    };
  }

  const tell = (projector: string) => {
    for (const tab of tabs.values()) if (tab.ask?.projector === projector) tab.tell(word(tab));
  };

  /** Reads [ids] of the tab's projector one by one, those that are not known yet. */
  function readFor(tab: Tab, wait: number) {
    const projector = tab.ask?.projector;
    if (!projector) return;
    const missing = items().filter(
      (i) => i.hasValue && tab.ask?.items.includes(i.id) && !of(read, projector).has(i.id),
    );
    for (const [n, item] of missing.entries()) {
      tab.timers.push(
        setTimeout(
          () => {
            of(read, projector).set(item.id, { ...now(projector, item), sent: null });
            tell(projector);
          },
          wait + (n + 1) * ANSWER_MS,
        ),
      );
    }
  }

  function forget(tab: Tab) {
    for (const t of tab.timers) clearTimeout(t);
    tab.timers = [];
  }

  return {
    /** A new event stream: what its `stream` event says, and how it ends. */
    open(tellTab: Tab['tell']) {
      const id = randomUUID();
      const tab: Tab = { tell: tellTab, revision: 0, ask: null, timers: [] };
      tabs.set(id, tab);
      return {
        event: { id, renewWithin: RENEW_WITHIN },
        close: () => {
          forget(tab);
          tabs.delete(id);
        },
      };
    },

    /** Null for a stream that is not open. */
    ask(req: PanelValuesRequest): PanelValues | null {
      const tab = tabs.get(req.stream);
      if (!tab) return null;
      const same = tab.ask?.projector === req.projector;
      forget(tab);
      tab.ask = projectors.some((p) => p.id === req.projector) ? req : null;
      readFor(tab, same ? 0 : SETTLE_MS);
      return word(tab);
    },

    /** A command for [item] got through to [projector]. */
    sent(projector: string, item: PanelItem, option: string | null, number: number | null) {
      if (!item.hasValue) return;
      const mine = of(read, projector);
      const before = mine.get(item.id) ?? NOTHING;
      const what = { option, number };
      mine.set(item.id, { ...before, sent: { ...what, outcome: 'awaited' } });
      tell(projector);
      setTimeout(() => {
        const had = now(projector, item);
        if (had.state === 'notReadable') {
          mine.set(item.id, { ...had, sent: { ...what, outcome: 'notReadable' } });
        } else if (row(projector) === 3) {
          mine.set(item.id, { ...had, sent: { ...what, outcome: 'notTaken' } });
        } else {
          of(has, projector).set(item.id, { state: 'known', ...what });
          mine.set(item.id, { state: 'known', ...what, sent: null });
        }
        tell(projector);
      }, TAKES_MS);
    },

    /** `POST /api/mock/values`: [projector] has [values] from now on, as another remote sets them. */
    set(projector: string, values: Record<string, PanelValue | null>) {
      for (const [id, value] of Object.entries(values)) {
        if (value === null) {
          of(read, projector).delete(id);
          continue;
        }
        const { state, option, number } = value;
        of(has, projector).set(id, { state, option, number });
        of(read, projector).set(id, value);
      }
      tell(projector);
    },
  };
}
