<!-- The - or + of a value item. What a press of it does is the row's. -->
<script lang="ts">
  import type { HTMLButtonAttributes } from 'svelte/elements';

  import Icon from '../Icon.svelte';

  let {
    name,
    delta,
    touch,
    scrolls = false,
    ...rest
  }: {
    /** The item's name. */
    name: string;
    delta: 1 | -1;
    touch: boolean;
    /** A finger that goes up or down from it scrolls the panel, which takes the press away. */
    scrolls?: boolean;
  } & Omit<HTMLButtonAttributes, 'name'> = $props();

  const word = $derived(delta < 0 ? 'Decrease' : 'Increase');
</script>

<button type="button" class:touch class:scrolls aria-label="{name}: {word}" title={word} {...rest}>
  <Icon name={delta < 0 ? 'minus' : 'plus'} size={18} />
</button>

<style>
  button {
    display: flex;
    align-items: center;
    justify-content: center;
    height: 36px;
    padding: 0;
    border: 1px solid var(--field-line);
    border-radius: 999px;
    background: none;
    color: var(--text);
    cursor: pointer;
    /* No magnifier and no callout under a finger that rests on it. */
    user-select: none;
    -webkit-user-select: none;
    -webkit-touch-callout: none;
    touch-action: none;
  }

  button.touch {
    height: 44px;
  }

  button.scrolls {
    touch-action: pan-y;
  }

  button:hover:not(:disabled) {
    background: var(--hover);
  }

  button:disabled {
    opacity: 0.45;
    cursor: default;
  }
</style>
