<!--
  A value item without a send button: every finished press on -, +, an arrow key
  or the slider's thumb sends its number, by the app's rules. The controls take
  the whole row. `PanelValueRow` is the one with a button.

  A press changes the number on the row alone and sends it when it is let go.
  Whatever else ends it (the pointer taken away, a scroll, the focus, another
  window, any change of the selection or of the item, the app out of reach)
  gives the earlier number back and sends nothing. While the row shows no number
  a press only brings one, and while the projector's own is about to come it does
  nothing at all. Nothing but what is sent is kept.

  While the app is away a press leaves the row as it is, and says once, when it
  is let go, that nothing was sent.

  On a computer the number can be typed: Enter sends it, leaving the field gives
  the earlier one back. A touch screen only shows it, so no keyboard comes.
-->
<script lang="ts">
  import { onDestroy, type Snippet, untrack } from 'svelte';

  import type { PanelItem, PanelRange } from '../../api/types';
  import { dropRepeats } from '../../logic/heldKey';
  import { commandMake, showsAsSlider } from '../../logic/panel';
  import { EMPTIED, panelItemFace, quietFace, readingNow, spoken } from '../../logic/panelFace';
  import {
    clampNumber,
    formatNumber,
    parseNumber,
    rangeText,
    stepped,
    typingAllowed,
  } from '../../logic/panelValue';
  import { commandPanel } from '../../state/commandPanel.svelte';
  import { control } from '../../state/control.svelte';
  import { panelAtOnce } from '../../state/panelAtOnce.svelte';
  import { panelPicks } from '../../state/panelPicks.svelte';
  import { panelValues } from '../../state/panelValues.svelte';
  import PanelLabel from './PanelLabel.svelte';
  import PanelNumberField from './PanelNumberField.svelte';
  import PanelStepButton from './PanelStepButton.svelte';
  import PanelValueSlider from './PanelValueSlider.svelte';

  let {
    item,
    projector = null,
    touch = false,
    disabled = false,
    caption,
  }: {
    /** A `value` item: its `range` is set. */
    item: PanelItem;
    /** The projector whose number shows; null for none, several, or one that cannot be asked. */
    projector?: string | null;
    touch?: boolean;
    /** No selected projector takes the item: the whole row is off. */
    disabled?: boolean;
    /** The item's name as the panel draws it (the find bar tints its matches). */
    caption: Snippet;
  } = $props();

  /** A held - or + waits this long, then steps this often: the app's timing. */
  const HOLD_MS = 400;
  const REPEAT_MS = 50;
  /** A finger on - or + that went further than this means to scroll. */
  const FINGER_SLOP = 18;

  const range = $derived(item.range as PanelRange);
  const asSlider = $derived(showsAsSlider(item));
  const value = $derived(projector === null ? undefined : panelPicks.value(projector, item.id));
  /** How the number on show stands with the projector while nothing is pressed or typed. */
  const settled = $derived(
    projector === null
      ? null
      : panelItemFace(item, value, panelPicks.pick(projector, item.id), panelValues.wait(item.id)),
  );
  /** The first answer after the selection is still to come: only a typed number can be sent. */
  const awaiting = $derived(projector !== null && panelValues.awaits(item.id));
  /** The number for a selection without a projector to ask. */
  const own = $derived(projector === null ? panelAtOnce.number(item.id) : null);
  /** The number the row shows on its own. */
  const kept = $derived.by(() => {
    if (settled === null) return own?.value ?? null;
    return typeof settled.shown === 'number' ? settled.shown : null;
  });

  /** One press, from when it goes down until it is let go or broken off. */
  interface Press {
    /** [stand] when it began. */
    stand: string;
    /** The number it steps from; null when the row showed none. */
    from: number | null;
    /** The number it has reached; null before its first step. */
    number: number | null;
    /** What the row showed when it began: nothing that comes meanwhile takes its place. */
    text: string;
    /** The number runs under a held button or key, or follows the thumb. */
    runs: boolean;
    key: string | null;
    /** The pointer on the - (-1) or + (1), and where it went down. */
    pointer: { id: number; x: number; y: number } | null;
    button: 1 | -1 | 0;
    sliding: boolean;
    /** Made while the app was away: its numbers are not shown and go nowhere. */
    away: boolean;
  }
  let press = $state<Press | null>(null);
  /** What has been typed and not sent, else null. */
  let draft = $state<string | null>(null);
  /** A typed number went with the app; the Enter meant for it says so. */
  let lost = false;

  const text = $derived.by(() => {
    if (press) {
      const still = press.away || press.number === null;
      return still ? press.text : formatNumber(range, press.number as number);
    }
    return draft ?? (kept === null ? '' : formatNumber(range, kept));
  });
  /** The number on show, held to the range; null for none, unfinished text included. */
  const number = $derived.by(() => {
    const n = parseNumber(range, text);
    return n === null ? null : clampNumber(range, n);
  });

  /**
   * What a press and a typed number are for: the projectors, the item and the
   * row as they are on screen. A change of any of it ends both.
   */
  const stand = $derived(
    JSON.stringify([
      panelAtOnce.selection,
      panelAtOnce.open,
      projector,
      disabled,
      touch,
      asSlider,
      commandMake(item),
    ]),
  );
  let drawn = untrack(() => stand);
  $effect.pre(() => {
    if (stand === drawn) return;
    drawn = stand;
    untrack(() => {
      // A changed number under a press is lost with the stream.
      if (press && !press.away && changes(press) && press.from !== null && control.away) {
        control.notifyUnreached();
      }
      lost = draft !== null && number !== null && appAway();
      breakOff();
      // A finger that has not moved yet is no press.
      slider?.drop();
      draft = null;
    });
  });

  let root = $state<HTMLElement>();
  let field = $state<HTMLInputElement>();
  let slider = $state<ReturnType<typeof PanelValueSlider>>();
  $effect.pre(() => {
    void awaiting;
    // Nor is one that went down on the line before the answer came.
    untrack(() => {
      if (!press) slider?.drop();
    });
  });
  const focused = () => field !== undefined && document.activeElement === field;

  // Typing replaces every number that was not typed.
  $effect(() => {
    void text;
    untrack(() => {
      if ((draft === null || press !== null) && focused()) field?.select();
    });
  });

  /** Whether the row on screen is still what a press on it is meant for. */
  const mayPress = () => panelAtOnce.open && !disabled && stand === drawn;

  /** The app is away and nothing else holds a press on this row back. */
  const appAway = () => control.away && !disabled;

  /** Whether [p] has a number to show or send. */
  const changes = (p: Press): boolean => p.number !== null && p.number !== p.from;

  /** A press begins, unless another one is under way; whether it counts. */
  function start(how: Partial<Press>): boolean {
    // While the app is away it is followed like any other, to say at its end
    // that nothing was sent: a finger that scrolls instead has made no press.
    const away = appAway();
    if (press || (!away && (awaiting || !mayPress()))) return false;
    // The second half of a double click on a question's button is no press.
    if (how.key === undefined && control.answeredJustNow) return false;
    press = {
      stand,
      from: number,
      number: null,
      text,
      runs: false,
      key: null,
      pointer: null,
      button: 0,
      sliding: false,
      away,
      ...how,
    };
    return true;
  }

  /** The number that a row without one shows first. */
  const firstNumber = (): number => kept ?? commandPanel.number(item) ?? range.start;

  function step(delta: 1 | -1) {
    if (!press) return;
    if (press.from === null) {
      // However long it is held.
      press.number ??= firstNumber();
      return;
    }
    press.runs = press.number !== null;
    press.number = stepped(range, press.number ?? press.from, delta);
  }

  /** The press is let go: its number is sent, or shown where there was none. */
  function finish() {
    const p = press;
    if (!p) return;
    end();
    if (p.away) {
      if (changes(p) && p.stand === stand) control.notifyUnreached();
    } else if (p.number === null || p.stand !== stand) {
      draft = null;
    } else if (p.from === null) {
      showFirst();
    } else if (p.number !== p.from) {
      draft = null;
      panelAtOnce.send(item, p.number, projector);
    } else if (!focused()) {
      // Nothing changed: at the end of the range, or the thumb is back. What was
      // typed stays while the field is in use.
      draft = null;
    }
  }

  /** The row without a number shows one, and sends nothing. */
  function showFirst() {
    draft = null;
    // Else only the text was gone, and the row has its number again.
    if (kept === null) panelAtOnce.show(item, firstNumber(), projector);
  }

  /** The press ends without being let go: the earlier number is back. */
  function breakOff() {
    if (!press) return;
    const { key } = press;
    end();
    draft = null;
    if (key !== null) dropRepeats(key);
  }

  let delay: ReturnType<typeof setTimeout> | undefined;
  let repeat: ReturnType<typeof setInterval> | undefined;

  function stopTimers() {
    clearTimeout(delay);
    clearInterval(repeat);
  }

  /** What is still down steps, slides and ends nothing any more. */
  function end() {
    stopTimers();
    press = null;
    slider?.drop();
  }

  function onpointerdown(e: PointerEvent & { currentTarget: HTMLElement }, delta: 1 | -1) {
    if (e.button !== 0) return;
    const pointer = { id: e.pointerId, x: e.clientX, y: e.clientY };
    if (!start({ pointer, button: delta })) return;
    e.currentTarget.setPointerCapture?.(e.pointerId);
    step(delta);
    delay = setTimeout(() => (repeat = setInterval(() => step(delta), REPEAT_MS)), HOLD_MS);
  }

  function onpointermove(e: PointerEvent) {
    if (press?.pointer?.id !== e.pointerId || e.pointerType === 'mouse') return;
    const { x, y } = press.pointer;
    if (Math.hypot(e.clientX - x, e.clientY - y) > FINGER_SLOP) breakOff();
  }

  function onpointerup(e: PointerEvent & { currentTarget: HTMLElement }) {
    if (press?.pointer?.id !== e.pointerId) return;
    // A mouse that is let go somewhere else takes its press back, as on any button.
    const r = e.currentTarget.getBoundingClientRect();
    const inside =
      e.clientX >= r.left && e.clientX <= r.right && e.clientY >= r.top && e.clientY <= r.bottom;
    if (inside || e.pointerType !== 'mouse') finish();
    else breakOff();
  }

  function ontaken(e: PointerEvent) {
    if (press?.pointer?.id === e.pointerId) breakOff();
  }

  /** A key that steps, down or repeated. Only the repeats of its own press count. */
  function keyDown(e: KeyboardEvent, delta: 1 | -1, button: 1 | -1 | 0 = 0) {
    if (e.repeat) {
      if (press?.key === e.key) step(delta);
      return;
    }
    if (press?.key === e.key) {
      // Its release went somewhere else.
      end();
      draft = null;
    }
    if (start({ key: e.key, button })) step(delta);
  }

  function onkeyup(e: KeyboardEvent) {
    if (press?.key === e.key) finish();
  }

  const isPressKey = (e: KeyboardEvent) => e.key === 'Enter' || e.key === ' ';

  function onButtonKey(e: KeyboardEvent, delta: 1 | -1) {
    if (!isPressKey(e)) return;
    e.preventDefault();
    keyDown(e, delta, delta);
  }

  function onButtonKeyUp(e: KeyboardEvent) {
    // Else a browser clicks with Space.
    if (isPressKey(e)) e.preventDefault();
    onkeyup(e);
  }

  /** A press without a pointer or a key, of a screen reader (no click count). */
  function onclick(e: MouseEvent, delta: 1 | -1) {
    if (e.detail !== 0 || !start({ button: delta })) return;
    step(delta);
    finish();
  }

  const ARROWS: Record<string, 1 | -1> = {
    ArrowUp: 1,
    ArrowRight: 1,
    ArrowDown: -1,
    ArrowLeft: -1,
  };

  /**
   * An arrow key. The page does not hear of it: its arrows drive the lens. Alt
   * with one stays the browser's, and with Ctrl or Cmd it is no step.
   */
  function onArrow(e: KeyboardEvent, delta: 1 | -1) {
    if (e.altKey) return;
    e.preventDefault();
    if (!e.ctrlKey && !e.metaKey) keyDown(e, delta);
  }

  /** The control's own: what is around it (a sheet, the find bar) stays. */
  function leaveByEscape(e: KeyboardEvent) {
    e.preventDefault();
    e.stopPropagation();
    draft = null;
    (e.currentTarget as HTMLElement).blur();
  }

  function onFieldKey(e: KeyboardEvent) {
    if (e.key === 'ArrowUp' || e.key === 'ArrowDown') {
      onArrow(e, ARROWS[e.key] as 1 | -1);
    } else if (e.key === 'Enter') {
      e.preventDefault();
      if (!e.repeat) enter();
    } else if (e.key === ' ') {
      // No number holds one, and refusing it as text would drop the selection.
      e.preventDefault();
    } else if (e.key === 'Escape') {
      leaveByEscape(e);
    }
  }

  function onSliderKey(e: KeyboardEvent) {
    const delta = ARROWS[e.key];
    if (delta !== undefined) onArrow(e, delta);
    else if (isPressKey(e)) e.preventDefault();
    else if (e.key === 'Escape' && !disabled) leaveByEscape(e);
  }

  /**
   * Enter in the field. A number that the projector has, or was sent, does not
   * go again: Enter pressed once more on a - or + that went off at its limit
   * comes here.
   */
  function enter() {
    if (press) return;
    if (lost) {
      lost = false;
      control.notifyUnreached();
      return;
    }
    if (draft === null && face?.state !== 'notSent' && face?.state !== 'notTaken') return;
    const n = number;
    const may = mayPress();
    draft = null;
    if (n === null) return;
    if (may) panelAtOnce.send(item, n, projector);
    else if (appAway()) control.notifyUnreached();
  }

  function oninput(e: Event & { currentTarget: HTMLInputElement }) {
    const next = e.currentTarget.value;
    if (!typingAllowed(range, next)) {
      e.currentTarget.value = text;
      return;
    }
    // Typed text waits for Enter, also under a held key or button.
    breakOff();
    draft = next;
    lost = false;
  }

  /** A control of the row loses the focus. */
  function onblur() {
    // To the slider, whose press goes on from what is typed.
    if (!press && slider?.pressed()) return;
    breakOff();
    draft = null;
    lost = false;
  }

  /** The focus goes somewhere else, such as to a question. */
  function onfocusin(e: FocusEvent) {
    if (press && e.target instanceof Node && !root?.contains(e.target)) breakOff();
  }

  /** The panel, or what is around it, is scrolled. */
  function onscroll(e: Event) {
    if (press && e.target instanceof Node && root && e.target.contains(root)) breakOff();
  }

  /** Something is typed elsewhere: a mouse on - or + leaves the focus where it was. */
  function ontyped(e: Event) {
    if (press && e.target instanceof Node && !root?.contains(e.target)) breakOff();
  }

  /** A Mac does not tell of the release of a key while Cmd is down. */
  function onCmd(e: KeyboardEvent) {
    if (e.key === 'Meta' && press?.key) breakOff();
  }

  /** A click elsewhere may leave the focus in the field, but not what is typed there. */
  function onelsewhere(e: PointerEvent) {
    if (press || (e.target instanceof Node && root?.contains(e.target))) return;
    draft = null;
    lost = false;
  }

  function onEscape(e: KeyboardEvent) {
    onCmd(e);
    if (!press || e.key !== 'Escape') return;
    e.preventDefault();
    e.stopPropagation();
    breakOff();
    dropRepeats('Escape');
  }

  function onhidden() {
    if (document.visibilityState !== 'hidden') return;
    breakOff();
    slider?.drop();
  }

  function startSlide() {
    if (!start({ sliding: true })) draft = null;
  }

  function slide(n: number) {
    if (!press?.sliding || n === (press.number ?? press.from)) return;
    press.number = n;
    press.runs = true;
  }

  function endSlide() {
    if (press?.sliding) finish();
  }

  /** A click or a tap on the line while there is no thumb. */
  function onempty() {
    if (press || control.answeredJustNow) return;
    if (appAway()) control.notifyUnreached();
    else if (!awaiting && mayPress()) showFirst();
  }

  onDestroy(() => {
    stopTimers();
    if (press?.key) dropRepeats(press.key);
  });

  /**
   * Nothing is said while a number goes out, nor at a short press: the words
   * would flash at every step.
   */
  const quiet = $derived(
    press
      ? !press.away && press.from !== null && press.number !== null && !press.runs
      : draft === null && panelAtOnce.sending(item.id),
  );
  const face = $derived.by(() => {
    const moved = press !== null && !press.away && press.number !== null;
    const changed = draft !== null || moved;
    if (projector === null) {
      const unsent = changed || own?.sent === false;
      return unsent && !quiet && number !== null ? panelItemFace(item, undefined, number) : null;
    }
    if (quiet) return quietFace(number);
    // An emptied field is a choice too, of no number yet.
    return changed ? panelItemFace(item, value, number ?? EMPTIED) : settled;
  });
  /** What the projector has while the row shows something else. */
  const now = $derived.by(() => {
    const reading = face === null || quiet ? null : readingNow(face, value);
    return typeof reading === 'number' ? reading : null;
  });
  const label = $derived(spoken(item.label, face?.words ?? ''));

  const atLimit = (delta: 1 | -1): boolean =>
    number !== null && (delta < 0 ? number <= range.min : number >= range.max);

  // Keeping the focus in the field: its buttons belong to it.
  const keepFocus = (e: MouseEvent) => e.preventDefault();
</script>

<svelte:window
  onblur={breakOff}
  onscrollcapture={onscroll}
  onpointerdowncapture={onelsewhere}
  onkeydowncapture={onEscape}
  onkeyupcapture={onCmd}
  oninputcapture={ontyped}
/>
<svelte:document {onfocusin} onvisibilitychange={onhidden} />

{#snippet stepButton(delta: 1 | -1)}
  <!-- On until it is let go, also at its limit: the press ends there. -->
  <PanelStepButton
    name={item.label}
    {delta}
    {touch}
    scrolls
    disabled={disabled || (atLimit(delta) && press?.button !== delta)}
    data-own-escape={press ? '' : undefined}
    onpointerdown={(e) => onpointerdown(e, delta)}
    {onpointermove}
    {onpointerup}
    onpointercancel={ontaken}
    onlostpointercapture={ontaken}
    onmousedown={keepFocus}
    oncontextmenu={keepFocus}
    onkeydown={(e) => onButtonKey(e, delta)}
    onkeyup={onButtonKeyUp}
    {onblur}
    onclick={(e) => onclick(e, delta)}
  />
{/snippet}

{#snippet numberField()}
  <PanelNumberField
    bind:el={field}
    {range}
    {text}
    {label}
    {touch}
    tight={asSlider}
    {disabled}
    {oninput}
    onkeydown={onFieldKey}
    {onkeyup}
    {onblur}
  />
{/snippet}

<div class="ar" class:touch bind:this={root}>
  <PanelLabel
    name={item.label}
    {caption}
    {face}
    number={touch && asSlider
      ? { text: number === null ? rangeText(range) : text, range: number === null }
      : null}
    off={disabled}
  />
  <div class="row" class:slid={asSlider} class:decimals={range.decimals > 0}>
    {#if touch || !asSlider}{@render stepButton(-1)}{/if}
    {#if asSlider}
      <PanelValueSlider
        bind:this={slider}
        {range}
        value={number}
        current={face?.state === 'current'}
        {now}
        {label}
        {touch}
        {disabled}
        sliding={press?.sliding ?? false}
        onstart={startSlide}
        onslide={slide}
        onend={endSlide}
        oncancel={breakOff}
        {onempty}
        onkeydown={onSliderKey}
        {onkeyup}
        onfocus={() => {}}
        {onblur}
      />
      {#if !touch}{@render numberField()}{/if}
    {:else if touch}
      <output class:none={number === null} class:off={disabled} aria-label={label}
        >{number === null ? rangeText(range) : text}</output
      >
    {:else}
      {@render numberField()}
    {/if}
    {#if touch || !asSlider}{@render stepButton(1)}{/if}
  </div>
</div>

<style>
  .ar {
    display: flex;
    flex-direction: column;
    gap: 6px;
  }

  .row {
    display: grid;
    grid-template-columns: 36px minmax(0, 1fr) 36px;
    gap: 6px;
  }

  .touch .row {
    grid-template-columns: 44px minmax(0, 1fr) 44px;
  }

  /* As wide as beside a send button (PanelValueRow). */
  .row.slid {
    grid-template-columns: minmax(0, 1fr) 80px;
    gap: 8px;
  }

  .row.slid.decimals {
    grid-template-columns: minmax(0, 1fr) 112px;
  }

  .touch .row.slid {
    grid-template-columns: 44px minmax(0, 1fr) 44px;
  }

  /* Without a frame it does not look like a field that can be tapped. */
  output {
    height: 44px;
    display: flex;
    align-items: center;
    justify-content: center;
    color: var(--text);
    font-family: var(--mono);
    font-size: 17px;
    font-weight: 600;
    user-select: none;
    -webkit-user-select: none;
  }

  output.none {
    color: var(--faint);
    font-size: 15px;
    font-weight: 400;
  }

  output.off {
    opacity: 0.45;
  }
</style>
