<!--
  The field of a value item: its number, or the range as a placeholder. Typing
  replaces the number, as the focus selects it. What is typed is the row's.
-->
<script lang="ts">
  import type { HTMLInputAttributes } from 'svelte/elements';

  import type { PanelRange } from '../../api/types';
  import { numberInputMode, rangeText } from '../../logic/panelValue';

  let {
    range,
    text,
    label,
    touch,
    tight,
    el = $bindable(),
    onfocus,
    onblur,
    ...rest
  }: {
    range: PanelRange;
    text: string;
    label: string;
    touch: boolean;
    /** Beside a slider the field is as wide as its range needs, without padding. */
    tight: boolean;
    el?: HTMLInputElement;
  } & HTMLInputAttributes = $props();

  /** The press that focused the field must not undo the selection. */
  let fresh = false;
</script>

<input
  bind:this={el}
  type="text"
  class:touch
  class:tight
  inputmode={numberInputMode(range)}
  value={text}
  placeholder={rangeText(range)}
  aria-label={label}
  autocomplete="off"
  spellcheck="false"
  data-own-escape
  onfocus={(e) => {
    onfocus?.(e);
    fresh = true;
    e.currentTarget.select();
  }}
  onmouseup={(e) => {
    if (fresh) e.preventDefault();
    fresh = false;
  }}
  onblur={(e) => {
    fresh = false;
    onblur?.(e);
  }}
  {...rest}
/>

<style>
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

  input.touch {
    height: 44px;
    font-size: 15px;
  }

  input.tight {
    padding: 0;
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

  input:disabled {
    opacity: 0.45;
    cursor: default;
  }
</style>
