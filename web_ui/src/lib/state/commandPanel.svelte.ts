import { api, ApiError } from '../api/client';
import type { Panel, PanelCard, PanelItem, PanelPage } from '../api/types';
import { pageToShow } from '../logic/panel';
import { session } from './session.svelte';

const KEY = 'pg.commandPanel.v1';

export type ControlTab = 'control' | 'panel';

interface Stored {
  tab: ControlTab;
  page: string | null;
  /** Card id to whether this tab folded it; a card not listed follows the app. */
  folded: Record<string, boolean>;
}

function read(): Stored {
  const none: Stored = { tab: 'control', page: null, folded: {} };
  try {
    const raw = JSON.parse(sessionStorage.getItem(KEY) ?? '{}') as Partial<Stored>;
    return {
      tab: raw.tab === 'panel' ? 'panel' : 'control',
      page: typeof raw.page === 'string' ? raw.page : null,
      folded: raw.folded && typeof raw.folded === 'object' ? raw.folded : {},
    };
  } catch {
    return none;
  }
}

/**
 * The app's command panel, as the operator's page shows it. The app is
 * the only editor: this page reads it (`GET /api/panel`, again on every
 * `panel` event) and presses its items.
 *
 * What the operator does here (the tab, the page, folded cards) is kept per
 * browser tab in sessionStorage and starts from the app's own state, which
 * it never changes: folding a card here does not fold it in the app.
 */
class CommandPanelState {
  /** Null until fetched, and after a refusal (control locked or switched off). */
  data = $state<Panel | null>(null);
  tab = $state<ControlTab>('control');
  #page = $state<string | null>(null);
  #folded = $state<Record<string, boolean>>({});
  /** The dropdown choices of this page, by item id; the app's pick is only a start. */
  #picks = $state<Record<string, string>>({});
  #loading: Promise<void> | null = null;
  #again = false;
  #fetchedHooks: ((panel: Panel) => void)[] = [];

  constructor() {
    this.restore();
  }

  /** Takes this browser tab's choices from sessionStorage: what a tab does as it opens. */
  restore(): void {
    const s = read();
    this.tab = s.tab;
    this.#page = s.page;
    this.#folded = s.folded;
  }

  /** The page on show, or null for a panel with none. */
  get page(): PanelPage | null {
    return this.data ? pageToShow(this.data, this.#page) : null;
  }

  collapsed(card: PanelCard): boolean {
    return this.#folded[card.id] ?? card.collapsed;
  }

  /** The option a dropdown item shows: this tab's choice, else the app's pick, else the first. */
  picked(item: PanelItem): string {
    const has = (id: string | undefined) => item.options.some((o) => o.id === id);
    const mine = this.#picks[item.id];
    if (has(mine)) return mine as string;
    return has(item.pick ?? undefined) ? (item.pick as string) : (item.options[0]?.id ?? '');
  }

  setTab(tab: ControlTab): void {
    this.tab = tab;
    this.#save();
  }

  selectPage(id: string): void {
    this.#page = id;
    this.#save();
  }

  toggleCard(card: PanelCard): void {
    this.#folded = { ...this.#folded, [card.id]: !this.collapsed(card) };
    this.#save();
  }

  setPick(item: PanelItem, option: string): void {
    this.#picks = { ...this.#picks, [item.id]: option };
  }

  /**
   * Fetches the panel; operators only (a viewer is refused, so none asks).
   * A call while one is out asks once more afterwards: the panel may have
   * changed since the first request left.
   */
  refresh(): Promise<void> {
    if (session.role !== 'operator') return Promise.resolve();
    if (this.#loading) {
      this.#again = true;
      return this.#loading;
    }
    this.#loading = this.#fetch().finally(() => {
      this.#loading = null;
      if (this.#again) {
        this.#again = false;
        void this.refresh();
      }
    });
    return this.#loading;
  }

  /**
   * [hook] runs with every panel fetched. Registered by the state that acts on
   * the panel (`control`): it imports this module, not the other way round.
   */
  onFetched(hook: (panel: Panel) => void): void {
    this.#fetchedHooks.push(hook);
  }

  /** Signed out: the panel belongs to that sign-in. The tab's own choices stay. */
  reset(): void {
    this.data = null;
    this.#picks = {};
  }

  async #fetch(): Promise<void> {
    try {
      const panel = await api.panel();
      this.data = panel;
      for (const hook of this.#fetchedHooks) hook(panel);
    } catch (e) {
      if (!(e instanceof ApiError)) throw e;
      // 403/404: control was locked or switched off meanwhile; the access
      // event updates the page.
      this.data = null;
    }
  }

  #save(): void {
    try {
      const s: Stored = { tab: this.tab, page: this.#page, folded: this.#folded };
      sessionStorage.setItem(KEY, JSON.stringify(s));
    } catch {
      // No storage: the choices last until reload.
    }
  }
}

export const commandPanel = new CommandPanelState();
session.onSignedOut(() => commandPanel.reset());
