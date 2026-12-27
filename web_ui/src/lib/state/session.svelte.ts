import { api, ApiError, Unreachable } from '../api/client';
import type { Access, Role } from '../api/types';

type Status = 'loading' | 'signedOut' | 'signedIn';

/** The message under a PIN field for a refused login / unlock. */
function pinRefused(e: unknown, fallback: string): string {
  if (e instanceof Unreachable) return e.message;
  if (!(e instanceof ApiError)) throw e;
  if (e.body?.error === 'locked_out') {
    return `Too many attempts, try again in ${e.body.retryAfter} s`;
  }
  return e.body?.error === 'invalid_pin' ? 'Wrong PIN' : fallback;
}

class SessionState {
  #signedOutHooks: (() => void)[] = [];
  #replacedHooks: (() => void)[] = [];
  /** The app's number of the project on screen; null until it has said one. */
  #generation: number | null = null;
  status = $state<Status>('loading');
  projectName = $state('');
  role = $state<Role | null>(null);
  /** *Allow control* is on in the app, so *Unlock control* is offered. */
  controlAllowed = $state(false);
  /** Shown on the login page after the server ended the session. */
  notice = $state<string | null>(null);

  /**
   * [hook] runs whenever the page is signed out (a logout, or the session
   * found gone), so state that belongs to one sign-in doesn't reach the next.
   * Registered by the state modules themselves: they import this one, not
   * the other way round.
   */
  onSignedOut(hook: () => void): void {
    this.#signedOutHooks.push(hook);
  }

  /**
   * [hook] runs when the app has opened or started another project, so state
   * that belongs to one doesn't reach the next. Registered like [onSignedOut];
   * a component takes its own back with what this returns.
   */
  onProjectReplaced(hook: () => void): () => void {
    this.#replacedHooks.push(hook);
    return () => {
      this.#replacedHooks = this.#replacedHooks.filter((h) => h !== hook);
    };
  }

  /**
   * What the stream says [generation] is; true when another project has
   * replaced the one on screen. Save As keeps it, and the first one has nothing
   * to replace.
   */
  projectSeen(generation: number | undefined): boolean {
    // An older app says none.
    if (generation === undefined) return false;
    const replaced = this.#generation !== null && generation !== this.#generation;
    this.#generation = generation;
    if (replaced) for (const hook of this.#replacedHooks) hook();
    return replaced;
  }

  #signedOut(): void {
    this.status = 'signedOut';
    for (const hook of this.#signedOutHooks) hook();
  }

  /** Nothing changes while the app cannot be reached. */
  async refresh(): Promise<void> {
    let s;
    try {
      s = await api.session();
    } catch (e) {
      if (e instanceof Unreachable) return;
      throw e;
    }
    this.projectName = s.projectName;
    this.role = s.role ?? null;
    this.controlAllowed = s.controlAllowed;
    if (s.authenticated) this.status = 'signedIn';
    else this.#signedOut();
  }

  /** Null on success, else the message to show under the PIN field. */
  async login(pin: string): Promise<string | null> {
    try {
      const res = await api.login(pin);
      this.applyAccess(res);
      this.notice = null;
      this.status = 'signedIn';
      return null;
    } catch (e) {
      return pinRefused(e, 'Sign-in failed');
    }
  }

  /** *Unlock control* with the Operator PIN; null on success, else the message. */
  async unlock(pin: string): Promise<string | null> {
    try {
      this.applyAccess(await api.unlock(pin));
      return null;
    } catch (e) {
      return pinRefused(e, 'Unlock failed');
    }
  }

  async lock(): Promise<void> {
    this.applyAccess(await api.lock());
  }

  /** From our own unlock / lock, or the `access` event (another tab, the app's settings). */
  applyAccess(a: Access): void {
    this.role = a.role;
    this.controlAllowed = a.controlAllowed;
  }

  async logout(): Promise<void> {
    await api.logout();
    this.role = null;
    this.#signedOut();
  }

  /** The server closed our session (PIN changed, signed out, app restarted). */
  async ended(): Promise<void> {
    await this.refresh();
    if (this.status === 'signedOut') this.notice = 'Signed out by the app';
  }
}

export const session = new SessionState();
