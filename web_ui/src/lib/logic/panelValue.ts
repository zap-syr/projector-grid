import type { PanelRange } from '../api/types';

/**
 * The numbers of a `value` item, by the app's rules. A range with decimals is
 * counted in whole steps, so 1.01 - 0.01 is 1 and not 0.9999999999999999.
 */

const NUMBER = /^([+-])?(\d+)(?:\.(\d*))?$/;

const scaleOf = (range: PanelRange): number => 10 ** range.decimals;

/**
 * The number [text] reads as, not held to the range; a comma counts as the
 * decimal point. Null for text that is no number.
 */
export function parseNumber(range: PanelRange, text: string): number | null {
  const plain = text.trim().replaceAll(',', '.');
  const match = NUMBER.exec(plain);
  if (!match || (match[3] ?? '').length > range.decimals) return null;
  return Number(plain);
}

/** The number as the field, the question and the toast show it. */
export const formatNumber = (range: PanelRange, n: number): string => n.toFixed(range.decimals);

/** The range as the placeholder of an empty field: `1 to 63`. */
export const rangeText = (range: PanelRange): string =>
  `${formatNumber(range, range.min)} to ${formatNumber(range, range.max)}`;

export const clampNumber = (range: PanelRange, n: number): number =>
  Math.min(range.max, Math.max(range.min, n));

/** Whether [n] is a number the item can send: in the range and on a step. */
export function rangeHolds(range: PanelRange, n: number): boolean {
  const scaled = n * scaleOf(range);
  return n >= range.min && n <= range.max && Math.abs(scaled - Math.round(scaled)) < 1e-6;
}

/** One press of - or + from [current]; without a number it lands on the start number. */
export function stepped(range: PanelRange, current: number | null, delta: 1 | -1): number {
  if (current === null) return range.start;
  const scale = scaleOf(range);
  const steps = Math.round(clampNumber(range, current) * scale) + delta;
  return clampNumber(range, steps / scale);
}

/** Where [n] stands on a slider of the range, from 0 to 1. */
export const fractionOf = (range: PanelRange, n: number): number =>
  (clampNumber(range, n) - range.min) / (range.max - range.min);

/** The number nearest to [fraction] of a slider, which may be past its ends. */
export function numberAt(range: PanelRange, fraction: number): number {
  const scale = scaleOf(range);
  const steps = Math.round(clampFraction(fraction) * (range.max - range.min) * scale);
  return (Math.round(range.min * scale) + steps) / scale;
}

const clampFraction = (f: number): number => Math.min(1, Math.max(0, f));

/**
 * Whether [text] is on the way to a number of this range: digits, a minus sign
 * only for a range that goes below zero, a point or a comma only for decimals.
 */
export function typingAllowed(range: PanelRange, text: string): boolean {
  const whole = Math.max(
    ...[range.min, range.max].map((n) => String(Math.trunc(Math.abs(n))).length),
  );
  const sign = range.min < 0 ? '-?' : '';
  const fraction = range.decimals > 0 ? `([.,]\\d{0,${range.decimals}})?` : '';
  return new RegExp(`^${sign}\\d{0,${whole}}${fraction}$`).test(text);
}

/** The keyboard a touch screen shows: a number pad has no minus sign. */
export function numberInputMode(range: PanelRange): 'numeric' | 'decimal' | 'text' {
  if (range.min < 0) return 'text';
  return range.decimals > 0 ? 'decimal' : 'numeric';
}
