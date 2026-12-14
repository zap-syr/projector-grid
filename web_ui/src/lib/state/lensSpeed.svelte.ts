import type { LensSpeed } from '../logic/actions';

const KEY = 'pg.lensSpeed.v1';

const SPEEDS: LensSpeed[] = ['slow', 'normal', 'fast'];

function read(): LensSpeed {
  try {
    const v = sessionStorage.getItem(KEY);
    return SPEEDS.find((s) => s === v) ?? 'normal';
  } catch {
    return 'normal';
  }
}

/**
 * The touch lens step speed. Kept in sessionStorage, not localStorage: it
 * outlives the bottom sheet and a reload, but a new tab starts at Normal.
 */
class LensSpeedState {
  value = $state<LensSpeed>(read());

  set(speed: LensSpeed): void {
    this.value = speed;
    try {
      sessionStorage.setItem(KEY, speed);
    } catch {
      // No storage: the choice lasts until reload.
    }
  }
}

export const lensSpeed = new LensSpeedState();
