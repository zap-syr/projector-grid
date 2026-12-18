<!--
  Keyboard shortcuts: the page's keys, grouped as the app's list is, in the
  frame of the Unlock dialog. Esc and the cross close it.
-->
<script lang="ts">
  import { shortcutSections } from '../../logic/keys';
  import { browserIsMac } from '../../state/shortcuts.svelte';
  import Icon from '../Icon.svelte';

  let { onclose }: { onclose: () => void } = $props();

  const sections = shortcutSections(browserIsMac());
</script>

<svelte:window
  onkeydowncapture={(e) => {
    // Handled here first, so nothing behind the dialog also reacts to this Esc.
    if (e.key === 'Escape') {
      e.preventDefault();
      onclose();
    }
  }}
/>

<div class="overlay">
  <div class="dialog" role="dialog" aria-modal="true" aria-labelledby="shortcuts-title">
    <div class="tbar">
      <span class="tile"><Icon name="keyboard" size={18} /></span>
      <div class="tt"><b id="shortcuts-title">Keyboard shortcuts</b></div>
      <button class="x" aria-label="Close" onclick={onclose}>
        <Icon name="close" size={20} />
      </button>
    </div>
    <div class="body">
      {#each sections as s (s.title)}
        <section>
          <h5>
            {s.title}{#if s.note}<small>{s.note}</small>{/if}
          </h5>
          {#each s.rows as r (r.text + r.keys.join())}
            <div class="row">
              <span class="keys">
                {#each r.keys as k, i (i)}<kbd>{k}</kbd>{/each}
              </span>
              <span class="text">{r.text}</span>
            </div>
          {/each}
        </section>
      {/each}
    </div>
  </div>
</div>

<style>
  .overlay {
    position: fixed;
    inset: 0;
    z-index: 40;
    display: flex;
    align-items: center;
    justify-content: center;
    padding: 16px;
    background: var(--scrim);
  }

  .dialog {
    width: 100%;
    max-width: 520px;
    max-height: calc(100dvh - 32px);
    display: flex;
    flex-direction: column;
    overflow: hidden;
    border: 1px solid var(--line-strong);
    border-radius: 20px;
    background: var(--surface);
    box-shadow: var(--sh-3);
  }

  .tbar {
    display: flex;
    flex: none;
    align-items: center;
    gap: 12px;
    padding: 10px 8px 10px 20px;
    border-bottom: 1px solid var(--line);
    background: var(--card);
  }

  .tile {
    width: 30px;
    height: 30px;
    display: flex;
    flex: none;
    align-items: center;
    justify-content: center;
    border-radius: 9px;
    background: var(--pc);
    color: var(--on-pc);
  }

  .tt {
    flex: 1;
    min-width: 0;
  }

  .tt b {
    display: block;
    font-size: 16px;
    font-weight: 600;
  }

  .x {
    width: 40px;
    height: 40px;
    display: flex;
    flex: none;
    align-items: center;
    justify-content: center;
    padding: 0;
    border: 0;
    border-radius: 50%;
    background: none;
    color: var(--muted);
    cursor: pointer;
  }

  @media (hover: hover) {
    .x:hover {
      background: var(--hover);
      color: var(--text);
    }
  }

  .body {
    min-height: 0;
    overflow-y: auto;
    padding: 8px 24px 16px;
  }

  section + section {
    margin-top: 8px;
  }

  h5 {
    display: flex;
    align-items: baseline;
    justify-content: space-between;
    gap: 12px;
    margin: 12px 0 4px;
    color: var(--muted);
    font-size: 12px;
    font-weight: 600;
    letter-spacing: 0.04em;
    text-transform: uppercase;
  }

  h5 small {
    font-size: 11.5px;
    font-weight: 500;
    letter-spacing: 0;
    text-transform: none;
  }

  .row {
    display: flex;
    align-items: center;
    gap: 16px;
    min-height: 32px;
  }

  /* Every key column is as wide as the widest one, so the texts line up. */
  .keys {
    display: flex;
    flex: none;
    align-items: center;
    gap: 4px;
    width: 150px;
  }

  kbd {
    min-width: 24px;
    padding: 2px 6px;
    border: 1px solid var(--line-strong);
    border-radius: 6px;
    background: var(--card);
    color: var(--text);
    font-family: inherit;
    font-size: 12px;
    font-weight: 600;
    line-height: 1.4;
    text-align: center;
  }

  .text {
    min-width: 0;
    font-size: 13.5px;
  }
</style>
