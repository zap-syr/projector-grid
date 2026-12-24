<!--
  The label row of a panel item: its name, and at the right end how what the
  control shows stands with the selected projector (logic/panelFace), as in the
  app. The row is as high as the name whatever it says. With too little room the
  words are cut first; what is cut says the whole of it in a tooltip. The words
  are only drawn: a screen reader hears them at the control.

  A slider without a field has its number here, beside the name, always whole.
-->
<script lang="ts">
  import type { Snippet } from 'svelte';

  import type { PanelFace } from '../../logic/panelFace';

  let {
    name,
    caption,
    face = null,
    number = null,
    off = false,
  }: {
    name: string;
    /** The name as the panel draws it (the find bar tints its matches); else [name]. */
    caption?: Snippet;
    /** Null, or one without words, leaves the name alone. */
    face?: PanelFace | null;
    /** The number beside the name; [range]: there is none, the text is the range. */
    number?: { text: string; range: boolean } | null;
    /** The control is off: the name dims with it. */
    off?: boolean;
  } = $props();

  /** `Not sent` and what is shorter never give way: there is nothing to gain. */
  const WHOLE = 9;
</script>

<span class="lab">
  <span class="cap" class:off class:numbered={number !== null} title={name}
    >{#if caption}{@render caption()}{:else}{name}{/if}</span
  >
  {#if number}
    <b class="num" class:off class:range={number.range} aria-hidden="true">{number.text}</b>
  {/if}
  {#if face && face.words !== ''}
    <span
      class="fw"
      class:open={face.dot === 'open'}
      class:whole={face.words.length <= WHOLE}
      title={face.words}
      aria-hidden="true"
    >
      {#if face.dot !== 'none'}<i></i>{/if}<span>{face.words}</span>
    </span>
  {/if}
</span>

<style>
  .lab {
    display: flex;
    align-items: center;
    gap: 8px;
    min-width: 0;
  }

  .cap {
    flex: 1 1 auto;
    min-width: 0;
    overflow: hidden;
    color: var(--muted);
    font-size: 12.5px;
    font-weight: 600;
    text-overflow: ellipsis;
    white-space: nowrap;
  }

  /* The number takes the room after the name; its line is no higher than the name's. */
  .cap.numbered {
    flex-grow: 0;
  }

  .num {
    flex: 1 0 auto;
    color: var(--text);
    font-family: var(--mono);
    font-size: 15px;
    font-weight: 600;
    line-height: 1;
    white-space: nowrap;
  }

  .num.range {
    color: var(--faint);
    font-size: 13px;
    font-weight: 400;
  }

  .cap.off,
  .num.off {
    color: var(--disabled);
  }

  /* It takes what is missing before the name gives anything, down to 72 px. */
  .fw {
    flex: 0 1000000 auto;
    min-width: 72px;
    display: flex;
    align-items: center;
    gap: 6px;
    color: var(--muted);
    font-size: 11.5px;
    font-weight: 500;
    white-space: nowrap;
  }

  .fw.whole {
    flex-shrink: 0;
    min-width: 0;
  }

  .fw > span {
    min-width: 0;
    overflow: hidden;
    text-overflow: ellipsis;
  }

  .fw.open {
    color: var(--accent);
    font-weight: 600;
  }

  .fw i {
    flex: none;
    width: 7px;
    height: 7px;
    border-radius: 50%;
    background: var(--accent);
  }

  /* The same hole as the filled dot, with the ring around it. */
  .fw.open i {
    width: 10px;
    height: 10px;
    border: 1.5px solid var(--accent);
    background: none;
  }
</style>
