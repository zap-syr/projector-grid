import { api, Unreachable } from '../api/client';
import type { Config } from '../api/types';
import { confirmations } from './confirmations.svelte';

/** `/api/config`: column catalogue, thresholds, test patterns. Loaded once per sign-in. */
class ConfigState {
  value = $state<Config | null>(null);

  /** Stays unloaded while the app cannot be reached. */
  async load(): Promise<void> {
    let loaded;
    try {
      loaded = await api.config();
    } catch (e) {
      if (e instanceof Unreachable) return;
      throw e;
    }
    this.value = loaded;
    confirmations.fromConfig(loaded.confirmations);
  }
}

export const config = new ConfigState();
