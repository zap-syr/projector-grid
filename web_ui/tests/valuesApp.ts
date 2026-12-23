/**
 * The app as the panel's current values see it: an event stream the test plays,
 * and `POST /api/panel/values`, answered by hand or from what the test says the
 * projectors have.
 */
import { flushSync } from 'svelte';
import { vi } from 'vitest';

import { api, ApiError } from '../src/lib/api/client';
import type { PanelValue, PanelValues, PanelValuesRequest, Projector } from '../src/lib/api/types';
import { live } from '../src/lib/state/live.svelte';

/** `EventSource` stand-in. */
export class FakeSource {
  static last: FakeSource;
  static readonly CLOSED = 2;
  readyState = 1;
  onerror: (() => void) | null = null;
  #listeners = new Map<string, (e: MessageEvent<string>) => void>();

  constructor() {
    FakeSource.last = this;
  }
  addEventListener(name: string, fn: (e: MessageEvent<string>) => void) {
    this.#listeners.set(name, fn);
  }
  emit(name: string, data: unknown) {
    this.#listeners.get(name)?.({ data: JSON.stringify(data) } as MessageEvent<string>);
    flushSync();
  }
  close() {}
}

/** A request as it left the page, and the ways to answer it. */
export interface Asked extends PanelValuesRequest {
  signal: AbortSignal;
  answer(d: PanelValues): Promise<void>;
  refuse(status: number): Promise<void>;
  /** The network failed. */
  fail(): Promise<void>;
}

/** Lets the requests that wait for the end of the present change go out. */
export async function settle(): Promise<void> {
  flushSync();
  for (let i = 0; i < 10; i++) await Promise.resolve();
  flushSync();
}

export const known = (reading: string | number): PanelValue => ({
  state: 'known',
  option: typeof reading === 'string' ? reading : null,
  number: typeof reading === 'number' ? reading : null,
  sent: null,
});

export const notReadable: PanelValue = {
  state: 'notReadable',
  option: null,
  number: null,
  sent: null,
};

export class ValuesApp {
  /** Every request of the page, in order. */
  asked: Asked[] = [];
  /** The revision of the last word of the app. */
  revision = 0;
  /**
   * What each projector has, by item id. While it is set, every request is
   * answered at once from it.
   */
  has: Record<string, Record<string, PanelValue>> | null = null;
  lens: string | null = null;

  constructor() {
    vi.stubGlobal('EventSource', FakeSource);
    vi.spyOn(api, 'panelValues').mockImplementation(
      (req, signal) =>
        new Promise((resolve, reject) => {
          const done = (then: () => void) => {
            then();
            return settle();
          };
          this.asked.push({
            ...req,
            signal,
            answer: (d) => done(() => resolve(d)),
            refuse: (status) => done(() => reject(new ApiError(status, null))),
            fail: () => done(() => reject(new TypeError('Failed to fetch'))),
          });
          signal.addEventListener('abort', () => reject(new DOMException('', 'AbortError')));
          if (this.has) resolve(this.word(req.projector));
        }),
    );
  }

  get last(): Asked {
    return this.asked.at(-1) as Asked;
  }

  /** What the app says of [projector] now, or of nothing. */
  word(projector: string | null, values = this.has?.[projector ?? ''] ?? {}): PanelValues {
    return {
      revision: ++this.revision,
      projector,
      values: projector === null ? {} : values,
      lens: projector === null ? null : this.lens,
    };
  }

  /** The page's event stream opens and says its id; an older app says none. */
  async connect(projectors: Projector[], id: string | null = 's1'): Promise<void> {
    live.connect();
    await this.begin(projectors, id);
  }

  /** The first events of a stream. */
  async begin(projectors: Projector[], id: string | null): Promise<void> {
    FakeSource.last.emit('snapshot', { projectName: 'Hall', projectors, groups: [] });
    if (id !== null) FakeSource.last.emit('stream', { id, renewWithin: 60 });
    await settle();
  }

  /** The connection is lost; the browser tries again by itself. */
  async drop(): Promise<void> {
    FakeSource.last.onerror?.();
    await settle();
  }

  /** A `panelValues` event about [projector]. */
  async say(
    projector: string | null,
    values?: Record<string, PanelValue>,
    revision?: number,
  ): Promise<void> {
    const word = this.word(projector, values);
    FakeSource.last.emit('panelValues', { ...word, revision: revision ?? word.revision });
    await settle();
  }
}
