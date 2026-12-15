import { api } from '../api/client';
import type { Config } from '../api/types';
import { confirmations } from './confirmations.svelte';

/** `/api/config`: column catalogue, thresholds, test patterns. Loaded once per sign-in. */
class ConfigState {
  value = $state<Config | null>(null);

  async load(): Promise<void> {
    const loaded = await api.config();
    this.value = loaded;
    confirmations.fromConfig(loaded.confirmations);
  }
}

export const config = new ConfigState();
