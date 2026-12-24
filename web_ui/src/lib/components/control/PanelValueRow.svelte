<!--
  A value item: its name, then -, the number field, + and Set, by the app's
  rules. Only Set sends. -, +, the Up and Down keys and typing change the
  number, which belongs to this browser tab (state/commandPanel) and starts
  from the app's. An item without a number shows an empty field with the range
  as its placeholder, and Set waits for one.

  For one selected projector the field shows the number that projector has,
  until another one is typed or stepped to here (state/panelPicks).

  An item the app shows as a slider has it in the place of - and +. It only
  picks the number too: a drag is taken where it ends, as a held - or + is.
-->
<script lang="ts">
  import { onDestroy, untrack, type Snippet } from 'svelte';

  import type { PanelItem, PanelRange } from '../../api/types';
  import { noRepeat, showsAsSlider } from '../../logic/panel';
  import { EMPTIED, panelItemFace, readingNow, spoken } from '../../logic/panelFace';
  import {
    clampNumber,
    formatNumber,
    numberInputMode,
    parseNumber,
    rangeText,
    stepped,
    typingAllowed,
  } from '../../logic/panelValue';
  import { commandPanel } from '../../state/commandPanel.svelte';
  import { panelPicks } from '../../state/panelPicks.svelte';
  import { panelValues } from '../../state/panelValues.svelte';
  import Icon from '../Icon.svelte';
  import PanelLabel from './PanelLabel.svelte';
  import PanelValueSlider from './PanelValueSlider.svelte';

  let {
    item,
    projector = null,
    touch = false,
    disabled = false,
    caption,
    onsend,
  }: {
    /** A `value` item: its `range` is set. */
    item: PanelItem;
    /** The projector whose number shows; null shows this tab's own. */
    projector?: string | null;
    touch?: boolean;
    /** No selected projector takes the item: the whole row is off. */
    disabled?: boolean;
    /** The item's name as the panel draws it (the find bar tints its matches). */
    caption: Snippet;
    onsend: (value: number) => void;
  } = $props();

  /** A held - or + waits this long, then steps this often: the app's timing. */
  const HOLD_MS = 400;
  const REPEAT_MS = 50;

  const range = $derived(item.range as PanelRange);
  const value = $derived(projector === null ? undefined : panelValues.value(item.id));
  /** How the number on show stands with the projector while nothing is typed. */
  const settled = $derived(
    projector === null ? null : panelItemFace(item, value, panelPicks.pick(projector, item.id)),
  );
  /** The number the field shows on its own. */
  const kept = $derived.by(() => {
    if (settled === null) return commandPanel.number(item);
    return typeof settled.shown === 'number' ? settled.shown : null;
  });
  const shown = $derived(kept === null ? '' : formatNumber(range, kept));
  /** What has been typed or stepped to and not taken yet, else null. */
  let draft = $state<string | null>(null);
  /** What the field read when Set was pressed, until that press ends. */
  let pressed = $state<string | null>(null);
  /**
   * What the field reads. A new number from the app never replaces text being
   * typed, which is what Set sends; with nothing typed the field follows it.
   */
  const text = $derived(draft ?? pressed ?? shown);
  const typed = $derived(parseNumber(range, text));
  /** The number on the field: what is typed, else the one kept. Not yet held to the range. */
  const current = $derived(typed ?? kept);
  /** An emptied field is a choice too, of no number yet. */
  const face = $derived(
    settled === null || draft === null ? settled : panelItemFace(item, value, typed ?? EMPTIED),
  );
  // While the first answer is awaited the button looks on, and sends nothing.
  const setOff = $derived(typed === null && !(text === '' && face?.state === 'awaited'));

  let field = $state<HTMLInputElement>();
  /** A typed number not taken yet: a row that goes away keeps it. */
  let pending: number | null = null;
  /** What Escape gives up: the changes since the field got the focus, Enter or Set. */
  let edit: { own: number | null } | null = null;
  /** A - or +, or a key that steps, is down. */
  let holding = false;
  /** The key that is down may have stepped for the projector before: its repeats do nothing. */
  let dropRepeats = false;
  /** The press that focused the field must not undo the selection. */
  let fresh = false;

  const focused = () => field !== undefined && document.activeElement === field;

  // Another number from the app loses the selection of a focused field, and the
  // next digit would add to it.
  const followed = $derived(projector === null ? (item.range?.value ?? null) : shown);
  $effect(() => {
    if (followed === null) return;
    untrack(() => {
      const follows =
        draft === null && (projector !== null || commandPanel.ownNumber(item) === null);
      if (follows && focused()) field?.select();
    });
  });

  // Another projector is shown, or none or several are. What was typed or held
  // for the one before ends here: as when the field is left the tab keeps it,
  // but for the one shown now it is no choice.
  let before = untrack(() => projector);
  $effect.pre(() => {
    if (projector === before) return;
    before = projector;
    untrack(() => {
      const left = draft === null || typed === null ? null : clampNumber(range, typed);
      dropRepeats = true;
      holding = false;
      stopTimers();
      draft = null;
      pressed = null;
      pending = null;
      edit = null;
      if (left !== null) commandPanel.keepNumber(item, left);
    });
  });

  /** The number in the field is changed here; it is not taken yet. */
  function change(next: string) {
    if (edit === null) {
      edit = { own: commandPanel.ownNumber(item) };
      if (projector !== null) panelPicks.beginEdit(projector, item.id);
    }
    draft = next;
    const n = parseNumber(range, next);
    pending = n === null ? null : clampNumber(range, n);
  }

  /** The number in the field is taken, or left: Escape does not go back behind it. */
  function endEdit() {
    edit = null;
    if (projector !== null) panelPicks.endEdit(item.id);
  }

  /** The number is as if the edit had never begun. */
  function giveUpEdit() {
    if (edit !== null) {
      commandPanel.restoreNumber(item, edit.own);
      if (projector !== null) panelPicks.giveUpEdit(projector, item.id);
      edit = null;
    }
    show(kept);
  }

  function keep(n: number) {
    if (projector !== null) panelPicks.set(projector, item.id, n);
    commandPanel.keepNumber(item, n);
  }

  function show(n: number | null) {
    draft = null;
    pending = null;
    if (field) field.value = n === null ? '' : formatNumber(range, n);
  }

  /**
   * Takes what is typed: a number held to the range, or for text that is no
   * number the last one. A number that only showed is the projector's or the
   * app's, not a choice made here.
   */
  function commit(): number | null {
    const n = typed === null ? kept : clampNumber(range, typed);
    if (n !== null && draft !== null && typed !== null) keep(n);
    show(n);
    return n;
  }

  function step(delta: 1 | -1) {
    const next = formatNumber(range, stepped(range, current, delta));
    if (next !== text) change(next);
    if (field) field.value = next;
    // While it is held nothing that the app sends may come between two steps.
    if (!holding || atLimit(delta)) commit();
    // Typing replaces the stepped number too.
    if (focused()) field?.select();
  }

  const atLimit = (delta: 1 | -1): boolean =>
    current !== null && (delta < 0 ? current <= range.min : current >= range.max);

  let delay: ReturnType<typeof setTimeout> | undefined;
  let repeat: ReturnType<typeof setInterval> | undefined;

  function stopTimers() {
    clearTimeout(delay);
    clearInterval(repeat);
  }

  /** The end of a hold, by pointer or key. */
  function stop() {
    stopTimers();
    if (!holding) return;
    holding = false;
    commit();
  }

  // Nor may one that the selection turns off under the finger.
  $effect(() => {
    if (disabled) untrack(stop);
  });

  function hold(e: PointerEvent, delta: 1 | -1) {
    if (e.button !== 0) return;
    (e.currentTarget as HTMLElement).setPointerCapture?.(e.pointerId);
    stop();
    holding = true;
    const tick = () => {
      step(delta);
      // A button that turns disabled under the finger may never see it lift.
      if (atLimit(delta)) stop();
    };
    delay = setTimeout(() => (repeat = setInterval(tick, REPEAT_MS)), HOLD_MS);
    tick();
  }

  /**
   * A press from the keyboard (no click count); a held Enter repeats it by
   * itself. At the limit the button turns off, and the field takes the focus
   * (state/focusHold).
   */
  function keyPress(e: MouseEvent, delta: 1 | -1) {
    if (e.detail === 0) step(delta);
  }

  /** Whether [e] only repeats a key that is down since another projector was shown. */
  function dropsRepeat(e: KeyboardEvent): boolean {
    if (!e.repeat) dropRepeats = false;
    if (dropRepeats) e.preventDefault();
    return dropRepeats;
  }

  /** Enter and Space on - or +: the click does the step, this marks the hold. */
  function onStepKey(e: KeyboardEvent) {
    if (e.key === 'Enter' || e.key === ' ') holding = !dropsRepeat(e);
  }

  function send() {
    // An empty field has nothing to send, also when a number came with the press.
    const n = text === '' ? null : commit();
    pressed = null;
    if (n === null) return;
    // A number that was sent is not undone by Escape.
    endEdit();
    onsend(n);
  }

  function onrelease() {
    // The click of this press comes after its release.
    if (pressed !== null) setTimeout(() => (pressed = null));
  }

  function oninput(e: Event & { currentTarget: HTMLInputElement }) {
    const next = e.currentTarget.value;
    if (!typingAllowed(range, next)) {
      e.currentTarget.value = text;
      return;
    }
    change(next);
  }

  function onkeydown(e: KeyboardEvent & { currentTarget: HTMLInputElement }) {
    if (e.key === 'ArrowUp' || e.key === 'ArrowDown') {
      e.preventDefault();
      if (dropsRepeat(e)) return;
      holding = true;
      step(e.key === 'ArrowUp' ? 1 : -1);
    } else if (e.key === 'Enter') {
      // Keeps the number and sends nothing. The repeats of a held key, which
      // may have come from a button, change nothing.
      e.preventDefault();
      if (e.repeat) return;
      commit();
      endEdit();
    } else if (e.key === ' ') {
      // No number holds one, and refusing it as text would drop the selection.
      e.preventDefault();
    } else if (e.key === 'Escape') {
      // The field's own: what is around it (a sheet, the find bar) stays.
      e.preventDefault();
      e.stopPropagation();
      // A - or + still held must not step on from the restored number.
      stop();
      giveUpEdit();
      e.currentTarget.blur();
    }
  }

  function onkeyup(e: KeyboardEvent) {
    if (e.key === 'ArrowUp' || e.key === 'ArrowDown') stop();
  }

  const asSlider = $derived(showsAsSlider(item));
  let slider = $state<ReturnType<typeof PanelValueSlider>>();
  /** The number follows a pointer on the slider. */
  let sliding = $state(false);
  /** There was an [edit] before the slide. */
  let slideInEdit = false;
  /** What the projector has while the row shows something else. */
  const now = $derived.by(() => {
    const reading = face === null ? null : readingNow(face, value);
    return typeof reading === 'number' ? reading : null;
  });

  // The pointer that is down was put down for the projector before. What it
  // picked ends with the text of the field.
  let slidFor = untrack(() => projector);
  $effect.pre(() => {
    if (projector === slidFor) return;
    slidFor = projector;
    untrack(() => {
      sliding = false;
      slider?.drop();
    });
  });

  // Nor may a drag go on that the selection turns off.
  $effect(() => {
    if (disabled) untrack(endSlide);
  });

  // The panel was edited: the slider goes from under the pointer. Before it
  // does, as losing the focus with it would take the number.
  $effect.pre(() => {
    if (!asSlider) untrack(cancelSlide);
  });

  /** A pointer takes the slider, which has the focus by now. */
  function startSlide() {
    if (disabled) return;
    stop();
    slideInEdit = edit !== null;
    sliding = true;
    // Until the first change too, what comes meanwhile does not move the thumb.
    pressed = text;
  }

  function slide(n: number) {
    if (!sliding || disabled) return;
    const next = formatNumber(range, n);
    if (next !== text) change(next);
    if (field) field.value = next;
  }

  /** The end of a slide: the number is taken, as after a hold. */
  function endSlide() {
    if (!sliding) return;
    sliding = false;
    pressed = null;
    commit();
  }

  /** The number is what it was before the slide. */
  function cancelSlide() {
    if (!sliding) return;
    sliding = false;
    pressed = null;
    if (!slideInEdit) endEdit();
    show(kept);
  }

  const SLIDER_STEPS: Record<string, 1 | -1> = {
    ArrowUp: 1,
    ArrowRight: 1,
    ArrowDown: -1,
    ArrowLeft: -1,
  };

  /**
   * The slider's keys: the arrows step, Escape gives up as in the field, and
   * Enter and Space do nothing. None of them reaches the page, whose arrows
   * drive the lens. Alt with an arrow stays the browser's.
   */
  function onSliderKey(e: KeyboardEvent) {
    const delta = SLIDER_STEPS[e.key];
    if (delta !== undefined) {
      if (e.altKey) return;
      e.preventDefault();
      // The pointer has the number while it slides.
      if (disabled || sliding || dropsRepeat(e)) return;
      holding = true;
      step(delta);
    } else if (e.key === 'Enter' || e.key === ' ') {
      e.preventDefault();
    } else if (e.key === 'Escape' && !disabled) {
      e.preventDefault();
      e.stopPropagation();
      // The Escape that gave a drag up gives up no more while it is held.
      if (e.repeat) return;
      if (sliding) {
        cancelSlide();
        return;
      }
      stop();
      giveUpEdit();
      (e.currentTarget as HTMLElement).blur();
    }
  }

  function onSliderKeyUp(e: KeyboardEvent) {
    if (e.key in SLIDER_STEPS) stop();
  }

  // Keeping the focus in the field: its buttons belong to it.
  const keepFocus = (e: MouseEvent) => e.preventDefault();

  onDestroy(() => {
    stopTimers();
    if (pending !== null) keep(pending);
    endEdit();
  });
</script>

<svelte:window onblur={stop} onpointerup={onrelease} onpointercancel={onrelease} />

{#snippet stepButton(delta: 1 | -1)}
  {@const word = delta < 0 ? 'Decrease' : 'Increase'}
  <button
    type="button"
    class="st"
    aria-label="{item.label}: {word}"
    title={word}
    disabled={disabled || atLimit(delta)}
    onpointerdown={(e) => hold(e, delta)}
    onpointerup={stop}
    onpointercancel={stop}
    onlostpointercapture={stop}
    onmousedown={keepFocus}
    oncontextmenu={keepFocus}
    onkeydown={onStepKey}
    onkeyup={stop}
    onblur={stop}
    onclick={(e) => keyPress(e, delta)}
  >
    <Icon name={delta < 0 ? 'minus' : 'plus'} size={18} />
  </button>
{/snippet}

<div class="vr" class:touch>
  <PanelLabel name={item.label} {caption} {face} off={disabled} />
  <div class="row" class:slid={asSlider} class:decimals={range.decimals > 0}>
    {#if asSlider}
      <PanelValueSlider
        bind:this={slider}
        {range}
        value={typed === null ? null : clampNumber(range, typed)}
        current={face?.state === 'current'}
        {now}
        label={spoken(item.label, face?.words ?? '')}
        {touch}
        {disabled}
        {sliding}
        onstart={startSlide}
        onslide={slide}
        onend={endSlide}
        oncancel={cancelSlide}
        onkeydown={onSliderKey}
        onkeyup={onSliderKeyUp}
        onfocus={endEdit}
        onblur={() => {
          endSlide();
          holding = false;
          commit();
          endEdit();
        }}
      />
    {:else}
      {@render stepButton(-1)}
    {/if}
    <input
      bind:this={field}
      type="text"
      inputmode={numberInputMode(range)}
      value={text}
      placeholder={rangeText(range)}
      aria-label={spoken(item.label, face?.words ?? '')}
      {disabled}
      autocomplete="off"
      spellcheck="false"
      data-own-escape
      {oninput}
      {onkeydown}
      {onkeyup}
      onfocus={(e) => {
        endEdit();
        fresh = true;
        e.currentTarget.select();
      }}
      onmouseup={(e) => {
        if (fresh) e.preventDefault();
        fresh = false;
      }}
      onblur={() => {
        fresh = false;
        holding = false;
        commit();
        endEdit();
      }}
    />
    {#if !asSlider}{@render stepButton(1)}{/if}
    <button
      type="button"
      class="set"
      disabled={disabled || setOff}
      onpointerdown={() => (pressed = text)}
      onmousedown={keepFocus}
      onkeydown={noRepeat}
      onclick={send}>{item.sendLabel ?? 'Set'}</button
    >
  </div>
</div>

<style>
  .vr {
    display: flex;
    flex-direction: column;
    gap: 6px;
  }

  /* - field + in 6 px steps, the send button 8 px further: its column holds the
     2 px more and the button, as wide as a choice's. */
  .row {
    display: grid;
    grid-template-columns: 36px minmax(0, 1fr) 36px 66px;
    gap: 6px;
  }

  .st,
  .set {
    height: 36px;
    padding: 0;
    border-radius: 999px;
    cursor: pointer;
  }

  .st {
    display: flex;
    align-items: center;
    justify-content: center;
    border: 1px solid var(--field-line);
    background: none;
    color: var(--text);
    user-select: none;
    touch-action: none;
  }

  .st:hover:not(:disabled) {
    background: var(--hover);
  }

  .set {
    margin-left: 2px;
    border: 0;
    background: var(--pc);
    color: var(--on-pc);
    font-size: 13px;
    font-weight: 600;
  }

  .set:hover:not(:disabled) {
    background: color-mix(in srgb, var(--on-pc) 10%, var(--pc));
  }

  .st:disabled,
  .set:disabled,
  input:disabled {
    opacity: 0.45;
    cursor: default;
  }

  input {
    width: 100%;
    min-width: 0;
    height: 36px;
    padding: 0 8px;
    border: 1px solid var(--field-line);
    border-radius: 999px;
    background: var(--field);
    color: var(--text);
    font-family: var(--mono);
    font-size: 13.5px;
    text-align: center;
  }

  input::placeholder {
    color: var(--faint);
  }

  input:focus-visible,
  input:focus {
    outline: none;
    border-color: var(--accent);
    box-shadow: inset 0 0 0 1px var(--accent);
  }

  .touch .row {
    grid-template-columns: 44px minmax(0, 1fr) 44px 66px;
  }

  .touch .st,
  .touch .set,
  .touch input {
    height: 44px;
  }

  .touch .set {
    font-size: 14px;
  }

  .touch input {
    font-size: 15px;
  }

  /* The slider takes what the field and the send button leave. The field is as
     wide as its range needs, which one with decimals has more of. */
  .row.slid {
    --field-width: 80px;
    grid-template-columns: minmax(0, 1fr) var(--field-width) 64px;
    gap: 8px;
  }

  .row.slid.decimals {
    --field-width: 112px;
  }

  .touch .row.slid {
    --field-width: 88px;
  }

  .touch .row.slid.decimals {
    --field-width: 120px;
  }

  .slid .set {
    margin-left: 0;
  }

  .slid input {
    padding: 0;
  }
</style>
