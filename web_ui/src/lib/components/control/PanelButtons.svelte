<!--
  A Choice item shown as buttons: equal-width outlined buttons in rows, the
  last row left aligned at the same width. How many stand in a row is decided
  from the labels measured in the page's font and the width this block has
  (logic/panel `buttonsPerRow`), as in the app.
-->
<script lang="ts">
  import type { PanelItem, PanelValue } from '../../api/types';
  import {
    BUTTON_FACE_EXTRA,
    BUTTON_GAP,
    buttonLabel,
    buttonOptions,
    buttonsPerRow,
    noRepeat,
  } from '../../logic/panel';
  import {
    MARK_WORDS,
    panelButtonMark,
    type PanelButtonMark,
    panelItemFace,
    type PanelWait,
    spoken,
  } from '../../logic/panelFace';
  import { textWidth } from '../../logic/textWidth';
  import PanelLabel from './PanelLabel.svelte';

  let {
    item,
    value,
    wait = null,
    touch = false,
    dead = new Set(),
    off = false,
    onpress,
  }: {
    item: PanelItem;
    /** What the one selected projector has, as far as it is known. */
    value?: PanelValue;
    /** What to say while there is no [value]. */
    wait?: PanelWait | null;
    touch?: boolean;
    /** The options no selected projector takes: their buttons are off. */
    dead?: ReadonlySet<string>;
    /** None of the buttons works: the name dims too. */
    off?: boolean;
    /** The id of the option pressed. */
    onpress: (option: string) => void;
  } = $props();

  const opts = $derived(buttonOptions(item).map((o) => ({ ...o, text: buttonLabel(o.label) })));
  const markOf = (id: string): PanelButtonMark =>
    dead.has(id) ? 'none' : panelButtonMark(value, id, wait);
  /** The marks say which one it is; words only while none can. */
  const face = $derived(value?.state === 'known' ? null : panelItemFace(item, value, null, wait));

  /** The width of the grid, and the font of its buttons: measured once drawn. */
  let width = $state(0);
  let grid = $state<HTMLElement>();
  let font = $state('');
  let spacing = $state(0);
  /** Bumped when the page's font has loaded: the same labels measure wider or narrower. */
  let fontsLoaded = $state(0);

  $effect(() => {
    void document.fonts?.ready.then(() => (fontsLoaded += 1));
  });

  $effect(() => {
    void touch;
    void fontsLoaded;
    const first = grid?.querySelector('button');
    if (!first) return;
    const style = getComputedStyle(first);
    font = style.font;
    // `normal` is none.
    spacing = parseFloat(style.letterSpacing) || 0;
  });

  // Until the grid has a width there is nothing to fit the labels into: the
  // most that the labels allow, which the first layout then corrects.
  const cols = $derived(
    buttonsPerRow(
      opts.map((o) => o.text),
      (label, perRow) =>
        width === 0 ||
        textWidth(label, font, spacing) + BUTTON_FACE_EXTRA <=
          (width - BUTTON_GAP * (perRow - 1)) / perRow,
    ),
  );
</script>

<div class="group" class:touch role="group" aria-label={item.label}>
  <PanelLabel name={item.label} {face} {off} />
  <div class="grid" style:--cols={cols} bind:this={grid} bind:clientWidth={width}>
    {#each opts as o (o.id)}
      {@const mark = markOf(o.id)}
      <!-- The words of the other marks are in the label row above. -->
      <button
        class="ob mark-{mark}"
        title={mark === 'current' ? spoken(o.label, MARK_WORDS[mark]) : o.label}
        aria-label={spoken(o.label, MARK_WORDS[mark])}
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
