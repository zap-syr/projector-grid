<!--
  The slider of a value item. It only picks a number and tells the row, which
  keeps it: nothing is sent or stored from here.

  The thumb is filled while the number is what the projector has, hollow for a
  number of this tab or the app, and not there without a number. A tick marks
  what the projector has while the thumb is somewhere else.

  A mouse takes the thumb or presses anywhere on the line. A finger moves only
  the thumb, and only sideways, so scrolling the panel never changes a number.
  That is why it is no `<input type="range">`, which jumps to any press and
  always has a thumb.

  Of a number that is sent at once ([onempty]) a mouse takes only the thumb too,
  and a click or a tap on a line without one tells the row, which shows a number.
-->
<script lang="ts">
  import type { PanelRange } from '../../api/types';
  import { formatNumber, fractionOf, numberAt, rangeText } from '../../logic/panelValue';

  let {
    range,
    value,
    current,
    now,
    label,
    touch,
    disabled,
    sliding,
    onstart,
    onslide,
    onend,
    oncancel,
    onempty,
    onkeydown,
    onkeyup,
    onfocus,
    onblur,
  }: {
    range: PanelRange;
    /** The number the thumb stands on, held to the range; null for none. */
    value: number | null;
    /** The projector has [value]. */
    current: boolean;
    /** What the projector has while [value] is another number. */
    now: number | null;
    label: string;
    touch: boolean;
    disabled: boolean;
    /** The number follows the pointer. The row can end this with the pointer still down. */
    sliding: boolean;
    /**
     * Around one press: [onstart], [onslide] for every number, then [onend], or
     * [oncancel] when the press was taken away. They go on until the pointer is
     * up, also when the row has ended the slide.
     */
    onstart: () => void;
    onslide: (n: number) => void;
    onend: () => void;
    oncancel: () => void;
    /** A click or a tap on the line while there is no thumb, in place of one being put there. */
    onempty?: () => void;
    onkeydown: (e: KeyboardEvent) => void;
    onkeyup: (e: KeyboardEvent) => void;
    onfocus: () => void;
    onblur: () => void;
  } = $props();

  /** How far around the thumb's middle a finger takes it. */
  const FINGER_REACH = 22;
  /** A finger that moved this far has decided: sideways it drags, else it scrolls. */
  const SLOP = 8;
  /** From the slider up to the bubble. */
  const BUBBLE_GAP = 10;

  const radius = $derived(touch ? 10 : 6);
  const place = (n: number): string => `${fractionOf(range, n) * 100}%`;
  /** The fill starts at zero where the range has one inside, else at the left end. */
  const zero = $derived(range.min < 0 && range.max > 0 ? fractionOf(range, 0) : 0);
  const at = $derived(value === null ? zero : fractionOf(range, value));

  let line = $state<HTMLElement>();
  let box = $state<HTMLElement>();
  /** Where the slider is on the screen, while a finger drags: the bubble floats over the panel. */
  let over = $state<{ left: number; top: number; width: number } | null>(null);

  /**
   * The pointer that is down. A finger is `waiting` until it has moved
   * sideways, or is lifted: a tap places a thumb that is not there. So is a
   * mouse that can only click the line.
   */
  let press: {
    id: number;
    x: number;
    y: number;
    waiting: boolean;
    /** Whether it may drag the thumb; else it can only place one. */
    onThumb: boolean;
    /** From the thumb's middle to where it was taken. */
    grab: number;
  } | null = null;

  const thumbX = (): number | null => {
    if (value === null || !line) return null;
    const r = line.getBoundingClientRect();
    return r.left + fractionOf(range, value) * r.width;
  };

  function slideTo(x: number) {
    if (!line || !press) return;
    const r = line.getBoundingClientRect();
    onslide(numberAt(range, (x - press.grab - r.left) / r.width));
  }

  function start() {
    // The keys are the slider's from now on, as after a click on a field.
    box?.focus({ preventScroll: true });
    onstart();
  }

  function onpointerdown(e: PointerEvent) {
    if (press || disabled || sliding || e.button !== 0) return;
    const thumb = thumbX();
    const off = thumb === null ? null : e.clientX - thumb;
    const mouse = e.pointerType === 'mouse';
    const onThumb = off !== null && Math.abs(off) <= (mouse ? radius : FINGER_REACH);
    // A finger on the line beside the thumb is a scroll, or nothing.
    if ((!mouse || onempty) && off !== null && !onThumb) return;
    const waiting = !mouse || (onempty !== undefined && off === null);
    press = {
      id: e.pointerId,
      x: e.clientX,
      y: e.clientY,
      waiting,
      onThumb,
      grab: mouse && onThumb ? (off ?? 0) : 0,
    };
    box?.setPointerCapture?.(e.pointerId);
    if (waiting) return;
    start();
    if (!onThumb) slideTo(e.clientX);
  }

  function onpointermove(e: PointerEvent) {
    if (press?.id !== e.pointerId) return;
    if (press.waiting) {
      const dx = Math.abs(e.clientX - press.x);
      const dy = Math.abs(e.clientY - press.y);
      if (Math.max(dx, dy) < SLOP) return;
      if (dy >= dx || !press.onThumb) {
        press = null;
        return;
      }
      press.waiting = false;
      // The number runs from where it is: the way to here only told a drag
      // from a scroll.
      press.grab = e.clientX - (thumbX() ?? e.clientX);
      start();
      float();
      return;
    }
    slideTo(e.clientX);
    if (over) float();
  }

  function float() {
    if (!line || !box) return;
    const r = line.getBoundingClientRect();
    over = { left: r.left, top: box.getBoundingClientRect().top, width: r.width };
  }

  function onpointerup(e: PointerEvent) {
    if (press?.id !== e.pointerId) return;
    if (!press.waiting) {
      letGo();
      onend();
      return;
    }
    if (!press.onThumb && value === null && !disabled) {
      if (onempty) {
        box?.focus({ preventScroll: true });
        onempty();
        letGo();
        return;
      }
      start();
      slideTo(e.clientX);
      onend();
    }
    letGo();
  }

  /** The press was taken away: the browser scrolls, or another window came. */
  function cancel() {
    if (!press) return;
    const slid = !press.waiting;
    letGo();
    if (slid) oncancel();
  }

  function letGo() {
    press = null;
    over = null;
  }

  /** The pointer that is down does nothing any more: it was put down for something else. */
  export const drop = letGo;
  /** Whether a pointer is down on it, that may be about to take the focus here. */
  export const pressed = (): boolean => press !== null;

  const oncancelled = (e: PointerEvent) => {
    if (press?.id === e.pointerId) cancel();
  };

  /** A press takes the focus itself, and only when it does something. */
  const ownFocus = (e: MouseEvent) => {
    if (!disabled) e.preventDefault();
  };
</script>

<svelte:window onblur={cancel} />

<!-- Switched off it keeps the focus it has: on the page its keys would drive the lens. -->
<div
  bind:this={box}
  class="sl"
  class:touch
  class:off={disabled}
  class:none={value === null}
  role="slider"
  tabindex={disabled ? -1 : 0}
  aria-label={label}
  aria-disabled={disabled}
  aria-valuemin={range.min}
  aria-valuemax={range.max}
  aria-valuenow={value ?? undefined}
  aria-valuetext={value === null ? rangeText(range) : formatNumber(range, value)}
  data-own-escape={disabled ? undefined : ''}
  {onpointerdown}
  {onpointermove}
  {onpointerup}
  onpointercancel={oncancelled}
  onlostpointercapture={oncancelled}
  onmousedown={ownFocus}
  {onkeydown}
  {onkeyup}
  {onfocus}
  onblur={() => {
    // Another window in front leaves the focus here, and is told after this.
    if (document.activeElement === box) cancel();
    onblur();
  }}
>
  <span class="line" bind:this={line}>
    {#if value !== null}
      <i
        class="fill"
        style:left="{Math.min(zero, at) * 100}%"
        style:width="{Math.abs(at - zero) * 100}%"
      ></i>
    {/if}
    {#if now !== null}<i class="now" style:left={place(now)}></i>{/if}
    {#if value !== null}
      <i class="thumb" class:open={!current} class:sliding style:left={place(value)}></i>
    {/if}
  </span>
  {#if over && sliding && value !== null}
    <!-- A finger covers the thumb and often the field. -->
    <span
      class="bubble"
      aria-hidden="true"
      style:left="{over.left + fractionOf(range, value) * over.width}px"
      style:top="{over.top - BUBBLE_GAP}px">{formatNumber(range, value)}</span
    >
  {/if}
</div>

<style>
  .sl {
    --r: 6px;
    position: relative;
    min-width: 0;
    height: 36px;
    cursor: pointer;
    user-select: none;
    -webkit-user-select: none;
    /* Up and down is the panel's scroll, also from the thumb. */
    touch-action: pan-y pinch-zoom;
  }

  .sl.touch {
    --r: 10px;
    height: 44px;
  }

  .sl.off {
    opacity: 0.45;
    cursor: default;
  }

  .sl:focus-visible {
    outline: none;
  }

  /* It ends one thumb radius inside the box, so the thumb stays in it. */
  .line {
    position: absolute;
    inset: 0 var(--r);
    pointer-events: none;
  }

  .line::before,
  .fill {
    content: '';
    position: absolute;
    top: 50%;
    height: 2px;
    margin-top: -1px;
    border-radius: 1px;
  }

  .line::before {
    left: 0;
    right: 0;
    background: var(--outline-variant);
  }

  .fill {
    background: var(--accent);
  }

  .now {
    position: absolute;
    top: 50%;
    width: 2px;
    height: 10px;
    margin: -5px 0 0 -1px;
    border-radius: 1px;
    background: var(--accent);
  }

  .touch .now {
    height: 16px;
    margin-top: -8px;
  }

  .thumb {
    position: absolute;
    top: 50%;
    width: calc(2 * var(--r));
    height: calc(2 * var(--r));
    margin: calc(-1 * var(--r)) 0 0 calc(-1 * var(--r));
    border: 2px solid var(--accent);
    border-radius: 50%;
    background: var(--accent);
  }

  .touch .thumb {
    border-width: 2.5px;
  }

  .thumb.open {
    background: var(--card);
  }

  .thumb.sliding {
    box-shadow: 0 0 0 9px color-mix(in srgb, var(--accent) 16%, transparent);
  }

  /* The ring is the thumb's, or the line's while there is none. */
  .sl:focus-visible .thumb {
    outline: 2px solid var(--accent);
    outline-offset: 3px;
  }

  .none:focus-visible .line::after {
    content: '';
    position: absolute;
    inset: calc(50% - var(--r)) calc(-1 * var(--r));
    border: 2px solid var(--accent);
    border-radius: 999px;
  }

  /* Fixed: the edge of the list would cut it. */
  .bubble {
    position: fixed;
    z-index: 6;
    display: flex;
    align-items: center;
    justify-content: center;
    min-width: 56px;
    height: 36px;
    padding: 0 12px;
    border: 1px solid var(--tip-line);
    border-radius: 9px;
    background: var(--tip);
    box-shadow: var(--sh-2);
    color: var(--text);
    font-family: var(--mono);
    font-size: 15px;
    font-weight: 600;
    pointer-events: none;
    transform: translate(-50%, -100%);
  }
</style>
