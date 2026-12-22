<!--
  A Choice item shown as buttons: equal-width outlined buttons in rows, the
  last row left aligned at the same width. How many stand in a row is decided
  from the labels measured in the page's font and the width this block has
  (logic/panel `buttonsPerRow`), as in the app.
-->
<script lang="ts">
  import type { PanelItem } from '../../api/types';
  import {
    BUTTON_FACE_EXTRA,
    BUTTON_GAP,
    buttonLabel,
    buttonOptions,
    buttonsPerRow,
    noRepeat,
  } from '../../logic/panel';
  import { textWidth } from '../../logic/textWidth';

  let {
    item,
    touch = false,
    dead = new Set(),
    off = false,
    onpress,
  }: {
    item: PanelItem;
    touch?: boolean;
    /** The options no selected projector takes: their buttons are off. */
    dead?: ReadonlySet<string>;
    /** None of the buttons works: the name dims too. */
    off?: boolean;
    /** The id of the option pressed. */
    onpress: (option: string) => void;
  } = $props();

  const opts = $derived(buttonOptions(item).map((o) => ({ ...o, text: buttonLabel(o.label) })));

  /** The width of the grid, and the font of its buttons: measured once drawn. */
  let width = $state(0);
  let grid = $state<HTMLElement>();
  let font = $state('');
  /** Bumped when the page's font has loaded: the same labels measure wider or narrower. */
  let fontsLoaded = $state(0);

  $effect(() => {
    void document.fonts?.ready.then(() => (fontsLoaded += 1));
  });

  $effect(() => {
    void touch;
    void fontsLoaded;
    const first = grid?.querySelector('button');
    if (first) font = getComputedStyle(first).font;
  });

  // Until the grid has a width there is nothing to fit the labels into: the
  // most that the labels allow, which the first layout then corrects.
  const cols = $derived(
    buttonsPerRow(
      opts.map((o) => o.text),
      (label, perRow) =>
        width === 0 ||
        textWidth(label, font) + BUTTON_FACE_EXTRA <= (width - BUTTON_GAP * (perRow - 1)) / perRow,
    ),
  );
</script>

<div class="group" class:touch role="group" aria-label={item.label}>
  <span class="cap" class:off>{item.label}</span>
  <div class="grid" style:--cols={cols} bind:this={grid} bind:clientWidth={width}>
    {#each opts as o (o.id)}
      <button
        class="ob"
        title={o.label}
        aria-label={o.label}
        disabled={dead.has(o.id)}
        onkeydown={noRepeat}
        onclick={() => onpress(o.id)}><span>{o.text}</span></button
      >
    {/each}
  </div>
</div>

<style>
  .group {
    display: flex;
    flex-direction: column;
    gap: 6px;
  }

  .cap {
    color: var(--muted);
    font-size: 12.5px;
    font-weight: 600;
  }

  .grid {
    display: grid;
    grid-template-columns: repeat(var(--cols), minmax(0, 1fr));
    gap: 8px;
  }

  .ob {
    height: 36px;
    min-width: 0;
    padding: 0 12px;
    border: 1px solid var(--field-line);
    border-radius: 999px;
    background: none;
    color: var(--text);
    font-size: 13px;
    font-weight: 500;
    cursor: pointer;
  }

  .ob:hover:not(:disabled) {
    background: var(--hover);
  }

  .ob:disabled {
    opacity: 0.45;
    cursor: default;
  }

  .cap.off {
    color: var(--disabled);
  }

  .ob span {
    display: block;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }

  .touch .ob {
    height: 44px;
    font-size: 14px;
  }
</style>
