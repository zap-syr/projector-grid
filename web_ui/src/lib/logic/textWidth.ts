let canvas: HTMLCanvasElement | undefined;

/**
 * The width in CSS px that [text] takes on one line in [font] (a CSS font
 * shorthand, as `getComputedStyle(el).font` gives it) with [spacing] px after
 * each character, which the font does not tell: what a label needs before it is
 * drawn, to decide a layout from it.
 */
export function textWidth(text: string, font: string, spacing: number): number {
  canvas ??= document.createElement('canvas');
  const ctx = canvas.getContext('2d');
  if (!ctx) return 0;
  ctx.font = font;
  return ctx.measureText(text).width + text.length * spacing;
}
