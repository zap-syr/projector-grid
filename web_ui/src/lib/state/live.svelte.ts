import { connectEvents } from '../api/events';
import type {
  Alignment,
  Group,
  PanelSentEvent,
  PanelValues,
  Projector,
  StreamEvent,
} from '../api/types';
import { alerts } from './alerts.svelte';
import { commandPanel } from './commandPanel.svelte';
import { confirmations } from './confirmations.svelte';
import { session } from './session.svelte';

type Connection = 'connecting' | 'live' | 'reconnecting';

/** What the stream says that matters to the panel's current values. */
export interface ValuesListener {
  /** A stream has begun; [stream] follows, unless the app is an older one. */
  began(): void;
  stream(d: StreamEvent): void;
  values(d: PanelValues): void;
  /** Control was locked, unlocked, allowed or switched off. */
  access(): void;
  /** The stream has ended, whether or not another one follows. */
  ended(): void;
}

/** What the stream says of the numbers that got to the projectors. */
export interface SentListener {
  /** A stream has begun: what got through while there was none is not known. */
  began(): void;
  sent(d: PanelSentEvent): void;
}

/**
 * Projectors and groups as the app reports them. The SSE stream is the only
 * writer; components just read.
 */
class LiveState {
  projectors = $state<Projector[]>([]);
  groups = $state<Group[]>([]);
  /** The app's Alignment mode; null until the stream sends it. */
  alignment = $state<Alignment | null>(null);
  connection = $state<Connection>('connecting');
  /**
   * Counts the `project` events: another project can have the same name and the
   * same projectors.
   */
  projectEvents = $state(0);
  #close: (() => void) | null = null;
  #values: ValuesListener | null = null;
  #sent: SentListener | null = null;

  /** Registered by the state of the numbers that are sent at once, as [onValues] is. */
  onSent(listener: SentListener): void {
    this.#sent = listener;
  }

  /**
   * Registered by the state that keeps the values (`panelValues`): it imports
   * this module, not the other way round.
   */
  onValues(listener: ValuesListener): void {
    this.#values = listener;
  }

  connect(): void {
    this.disconnect();
    this.connection = 'connecting';
    alerts.reset();
    this.#close = connectEvents({
      snapshot: (d) => {
        // The mode of the project before must not pick in this one: a copy has
        // the same ids. The app's own `alignment` follows the snapshot. (At a
        // `project` event it has come already, and busy stays on screen.)
        if (session.projectSeen(d.generation)) this.alignment = null;
        this.projectors = d.projectors;
        this.groups = d.groups;
        session.projectName = d.projectName;
        this.connection = 'live';
        this.#values?.began();
        this.#sent?.began();
      },
      projectors: (d) => (this.projectors = d),
      projector: (d) => {
        const i = this.projectors.findIndex((p) => p.id === d.id);
        if (i >= 0) this.projectors[i] = d;
      },
      groups: (d) => (this.groups = d),
      project: (d) => {
        session.projectName = d.name;
        this.projectEvents++;
        session.projectSeen(d.generation);
      },
      alignment: (d) => (this.alignment = d),
      alerts: (d) => alerts.apply(d),
      confirmations: (d) => confirmations.fromStream(d),
      panel: () => void commandPanel.refresh(),
      stream: (d) => this.#values?.stream(d),
      panelValues: (d) => this.#values?.values(d),
      panelSent: (d) => this.#sent?.sent(d),
      access: (d) => {
        session.applyAccess(d);
        this.#values?.access();
      },
      signedOut: () => void session.ended(),
      reconnecting: () => {
        this.connection = 'reconnecting';
        this.#values?.ended();
        // Alerts raised while the page was away shouldn't all go off at once.
        alerts.reset();
      },
      closed: () => void session.ended(),
    });
  }

  disconnect(): void {
    this.#close?.();
    this.#close = null;
    this.#values?.ended();
    confirmations.streamClosed();
  }
}

export const live = new LiveState();
