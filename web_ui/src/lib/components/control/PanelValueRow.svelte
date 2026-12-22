<!--
  A value item: its name, then -, the number field, + and Set, by the app's
  rules. Only Set sends. -, +, the Up and Down keys and typing change the
  number, which belongs to this browser tab (state/commandPanel) and starts
  from the app's. An item without a number shows an empty field with the range
  as its placeholder, and Set waits for one.
-->
<script lang="ts">
  import { onDestroy, untrack, type Snippet } from 'svelte';

  import type { PanelItem, PanelRange } from '../../api/types';
  import { noRepeat } from '../../logic/panel';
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
  import Icon from '../Icon.svelte';

  let {
    item,
    touch = false,
    disabled = false,
    caption,
    onsend,
  }: {
    /** A `value` item: its `range` is set. */
    item: PanelItem;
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
  const kept = $derived(commandPanel.number(item));
  const shown = $derived(kept === null ? '' : formatNumber(range, kept));
  /** What has been typed and not taken yet, else null. */
  let draft = $state<string | null>(null);
  /**
   * What the field reads. A new app number never replaces text being typed,
   * which is what Set sends; with nothing typed the field follows it.
   */
  const text = $derived(draft ?? shown);
  const typed = $derived(parseNumber(range, text));
  /** The number on the field: what is typed, else the one kept. Not yet held to the range. */
  const current = $derived(typed ?? kept);

  let field = $state<HTMLInputElement>();
  /** A typed number not taken yet: a row that goes away keeps it. */
  let pending: number | null = null;
  /** What the tab had when this edit started, which Escape brings back. */
  let editStart: number | null = null;
  /** The press that focused the field must not undo the selection. */
  let fresh = false;

  // Another number from the app loses the selection of a focused field, and the
  // next digit would add to it.
  const appNumber = $derived(item.range?.value ?? null);
  $effect(() => {
    if (appNumber === null) return;
    untrack(() => {
      const followed = draft === null && commandPanel.ownNumber(item) === null;
      if (followed && document.activeElement === field) field?.select();
    });
  });

  function show(n: number | null) {
    draft = null;
    pending = null;
    if (field) field.value = n === null ? '' : formatNumber(range, n);
  }

  /**
   * Takes what is typed: a number held to the range, or for text that is no
   * number the last one.
   */
  function commit(): number | null {
    const n = typed === null ? kept : clampNumber(range, typed);
    if (n !== null) commandPanel.keepNumber(item, n);
    show(n);
    return n;
  }

  function step(delta: 1 | -1) {
    const n = stepped(range, current, delta);
    commandPanel.keepNumber(item, n);
    show(n);
    // Typing replaces the stepped number too.
    if (field && document.activeElement === field) field.select();
  }

  const atLimit = (delta: 1 | -1): boolean =>
    current !== null && (delta < 0 ? current <= range.min : current >= range.max);

  let delay: ReturnType<typeof setTimeout> | undefined;
  let repeat: ReturnType<typeof setInterval> | undefined;

  function stop() {
    clearTimeout(delay);
    clearInterval(repeat);
  }

  // Nor may one that the selection turns off under the finger.
  $effect(() => {
    if (disabled) stop();
  });

  function hold(e: PointerEvent, delta: 1 | -1) {
    if (e.button !== 0) return;
    (e.currentTarget as HTMLElement).setPointerCapture?.(e.pointerId);
    stop();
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
   * itself. A focused button that reaches its limit turns disabled and would
   * drop the focus to the page, so the field takes it. Never for a pointer: the
   * focus would open a phone's keyboard.
   */
  function keyPress(e: MouseEvent & { currentTarget: HTMLButtonElement }, delta: 1 | -1) {
    if (e.detail !== 0) return;
    const focused = document.activeElement === e.currentTarget;
    step(delta);
    if (focused && atLimit(delta)) field?.focus();
  }

  function send() {
    const n = commit();
    if (n === null) return;
    // A number that was sent is not undone by Escape.
    editStart = commandPanel.ownNumber(item);
    onsend(n);
  }

  function oninput(e: Event & { currentTarget: HTMLInputElement }) {
    const next = e.currentTarget.value;
    if (!typingAllowed(range, next)) {
      e.currentTarget.value = text;
      return;
    }
    draft = next;
    const n = parseNumber(range, next);
    pending = n === null ? null : clampNumber(range, n);
  }

  function onkeydown(e: KeyboardEvent & { currentTarget: HTMLInputElement }) {
    if (e.key === 'ArrowUp' || e.key === 'ArrowDown') {
      e.preventDefault();
      step(e.key === 'ArrowUp' ? 1 : -1);
    } else if (e.key === 'Enter') {
      // Keeps the number and sends nothing. The repeats of a held key, which
      // may have come from a button, change nothing.
      e.preventDefault();
      if (e.repeat) return;
      commit();
      editStart = commandPanel.ownNumber(item);
    } else if (e.key === ' ') {
      // No number holds one, and refusing it as text would drop the selection.
      e.preventDefault();
    } else if (e.key === 'Escape') {
      // The field's own: what is around it (a sheet, the find bar) stays.
      e.preventDefault();
      e.stopPropagation();
      // A - or + still held must not step on from the restored number.
      stop();
      commandPanel.restoreNumber(item, editStart);
      show(commandPanel.number(item));
      e.currentTarget.blur();
    }
  }

  // Keeping the focus in the field: its buttons belong to it.
  const keepFocus = (e: MouseEvent) => e.preventDefault();

  onDestroy(() => {
    stop();
    if (pending !== null) commandPanel.keepNumber(item, pending);
  });
</script>

<svelte:window onblur={stop} />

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
    onclick={(e) => keyPress(e, delta)}
  >
    <Icon name={delta < 0 ? 'minus' : 'plus'} size={18} />
  </button>
{/snippet}

<div class="vr" class:touch>
  <span class="cap" class:off={disabled} title={item.label}>{@render caption()}</span>
  <div class="row">
    {@render stepButton(-1)}
    <input
      bind:this={field}
      type="text"
      inputmode={numberInputMode(range)}
      value={text}
      placeholder={rangeText(range)}
      aria-label={item.label}
      {disabled}
      autocomplete="off"
      spellcheck="false"
      data-own-escape
      {oninput}
      {onkeydown}
      onfocus={(e) => {
        editStart = commandPanel.ownNumber(item);
        fresh = true;
        e.currentTarget.select();
      }}
      onmouseup={(e) => {
        if (fresh) e.preventDefault();
        fresh = false;
      }}
      onblur={() => {
        fresh = false;
        commit();
      }}
    />
    {@render stepButton(1)}
    <button
      type="button"
      class="set"
      disabled={disabled || typed === null}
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

  .cap {
    overflow: hidden;
    color: var(--muted);
    font-size: 12.5px;
    font-weight: 600;
    text-overflow: ellipsis;
    white-space: nowrap;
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

  .cap.off {
    color: var(--disabled);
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
</style>
