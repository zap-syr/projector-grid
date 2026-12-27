import type {
  Access,
  Alerts,
  Alignment,
  Confirmations,
  Group,
  PanelSentEvent,
  PanelValues,
  PreviewFrame,
  PreviewStatus,
  ProjectEvent,
  Projector,
  SnapshotEvent,
  StreamEvent,
} from './types';

/** `/api/events` handlers, one per event in openapi.yaml, plus connection state. */
export interface EventHandlers {
  snapshot(data: SnapshotEvent): void;
  projectors(data: Projector[]): void;
  projector(data: Projector): void;
  groups(data: Group[]): void;
  project(data: ProjectEvent): void;
  alignment(data: Alignment): void;
  alerts(data: Alerts): void;
  confirmations(data: Confirmations): void;
  /** The app's panel changed: no data, fetch it again. */
  panel(): void;
  /** This stream's own id, for `POST /api/panel/values`. An older app sends none. */
  stream(data: StreamEvent): void;
  /** The values this tab asked for. */
  panelValues(data: PanelValues): void;
  /** A projector took a number of an item that sends at once. An older app sends none. */
  panelSent(data: PanelSentEvent): void;
  access(data: Access): void;
  signedOut(): void;
  /** The browser is retrying on its own (network blip, app restarting). */
  reconnecting(): void;
  /** The server refused the stream (session gone); no retries follow. */
  closed(): void;
}

/** Opens the event stream; returns a function that closes it. */
export function connectEvents(h: EventHandlers): () => void {
  const source = new EventSource('/api/events');
  const on = <T>(name: string, handler: (data: T) => void) =>
    source.addEventListener(name, (e) => handler(JSON.parse((e as MessageEvent<string>).data)));

  on<SnapshotEvent>('snapshot', h.snapshot);
  on<Projector[]>('projectors', h.projectors);
  on<Projector>('projector', h.projector);
  on<Group[]>('groups', h.groups);
  on<ProjectEvent>('project', h.project);
  on<Alignment>('alignment', h.alignment);
  on<Alerts>('alerts', h.alerts);
  on<Confirmations>('confirmations', h.confirmations);
  source.addEventListener('panel', () => h.panel());
  on<StreamEvent>('stream', h.stream);
  on<PanelValues>('panelValues', h.panelValues);
  on<PanelSentEvent>('panelSent', h.panelSent);
  on<Access>('access', h.access);
  source.addEventListener('signedOut', () => {
    source.close();
    h.signedOut();
  });
  source.onerror = () => {
    if (source.readyState === EventSource.CLOSED) h.closed();
    else h.reconnecting();
  };
  return () => source.close();
}

/** `/api/preview/{id}` handlers. */
export interface PreviewHandlers {
  status(data: PreviewStatus): void;
  frame(data: PreviewFrame): void;
  /** The stream dropped: [refused] when the browser won't retry on its own. */
  lost(refused: boolean): void;
}

/** Opens one projector's preview stream; returns a function that closes it. */
export function connectPreview(id: string, h: PreviewHandlers): () => void {
  const source = new EventSource(`/api/preview/${encodeURIComponent(id)}`);
  const on = <T>(name: string, handler: (data: T) => void) =>
    source.addEventListener(name, (e) => handler(JSON.parse((e as MessageEvent<string>).data)));
  on<PreviewStatus>('status', h.status);
  on<PreviewFrame>('frame', h.frame);
  source.onerror = () => h.lost(source.readyState === EventSource.CLOSED);
  return () => source.close();
}
