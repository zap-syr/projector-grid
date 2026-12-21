<!--
  The Panel tab of the operator's control panel: the app's command panel, read
  only. A page dropdown with two or more pages, then the page's cards (icon,
  title, fold chevron) and their items. Folding, the page and the dropdown
  choices belong to this browser tab (state/commandPanel); editing is the
  app's. An item sends to the selection, like the Control tab, and the
  server looks the command up: the page only ever names the item and option.
-->
<script lang="ts">
  import type { PanelItem } from '../../api/types';
  import {
    buttonColumns,
    buttonOptions,
    itemCount,
    itemsText,
    TOGGLE_OFF,
    TOGGLE_ON,
  } from '../../logic/panel';
  import { commandPanel } from '../../state/commandPanel.svelte';
  import { control } from '../../state/control.svelte';
  import { selection } from '../../state/selection.svelte';
  import Icon from '../Icon.svelte';
  import OptionRow from './OptionRow.svelte';
  import PanelIcon from './PanelIcon.svelte';

  let { touch = false }: { touch?: boolean } = $props();

  const panel = $derived(commandPanel.data);
  const page = $derived(commandPanel.page);
  /** Nothing is selected: every item waits, as the Control tab's buttons do. */
  const idle = $derived(selection.projectors.length === 0);
  let menuOpen = $state(false);

  // Fetched again whenever the tab opens: events reach only operators, so
  // this one may be showing a panel from before it was unlocked.
  $effect(() => {
    void commandPanel.refresh();
  });

  const press = (item: PanelItem, option?: string) => () => {
    control.requestPanel(item, option);
  };

  const pickPage = (id: string) => {
    commandPanel.selectPage(id);
    menuOpen = false;
  };
</script>

{#snippet toggle(item: PanelItem)}
  <div class="row">
    <span class="l">{item.label}</span>
    <!-- The pair's buttons say which item they are for to a screen reader. -->
    <button class="ab" aria-label="{item.label} On" disabled={idle} onclick={press(item, TOGGLE_ON)}
      >On</button
    >
    <button
      class="ab"
      aria-label="{item.label} Off"
      disabled={idle}
      onclick={press(item, TOGGLE_OFF)}>Off</button
    >
  </div>
{/snippet}

{#snippet choice(item: PanelItem)}
  {#if item.show === 'buttons'}
    {@const opts = buttonOptions(item)}
    <div class="group" role="group" aria-label={item.label}>
      <span class="cap">{item.label}</span>
      <div class="grid" style:--cols={buttonColumns(opts.map((o) => o.label))}>
        {#each opts as o (o.id)}
          <button class="ob" disabled={idle} title={o.label} onclick={press(item, o.id)}
            ><span>{o.label}</span></button
          >
        {/each}
      </div>
    </div>
  {:else}
    <OptionRow
      label={item.label}
      showLabel
      options={item.options.map((o) => ({ code: o.id, label: o.label }))}
      action={item.sendLabel ?? 'Set'}
      disabled={idle}
      {touch}
      bind:value={() => commandPanel.picked(item), (v) => commandPanel.setPick(item, v)}
      onset={(id) => control.requestPanel(item, id)}
    />
  {/if}
{/snippet}

{#snippet entry(item: PanelItem)}
  {#if item.kind === 'toggle'}
    {@render toggle(item)}
  {:else if item.kind === 'choice'}
    {@render choice(item)}
  {:else if item.kind === 'raw'}
    <div class="row">
      <span class="l wide">{item.label}</span>
      <button class="run" disabled={idle} onclick={press(item)}>Run</button>
    </div>
  {:else if item.kind === 'unknown'}
    <div class="unknown">
      <span class="l">{item.label}</span>
      <small>Not available in this version</small>
    </div>
  {:else}
    <button class="ab full" disabled={idle} onclick={press(item)}>{item.label}</button>
  {/if}
{/snippet}

<div class="pv" class:touch>
  {#if panel && page && panel.pages.length >= 2}
    <div class="pick">
      {#if touch}
        <button
          class="pill"
          aria-haspopup="listbox"
          aria-expanded={menuOpen}
          onclick={() => (menuOpen = !menuOpen)}
        >
          <span class="cur">Page: <b>{page.name}</b></span>
          <Icon name="chevron" size={18} />
        </button>
        {#if menuOpen}
          <ul class="menu" role="listbox" aria-label="Page">
            {#each panel.pages as p (p.id)}
              <li role="option" aria-selected={p.id === page.id}>
                <button onclick={() => pickPage(p.id)}>
                  <span class="n">{p.name}</span>
                  <small>{itemsText(itemCount(p))}</small>
                  {#if p.id === page.id}<Icon name="checkmark" size={18} />{/if}
                </button>
              </li>
            {/each}
          </ul>
        {/if}
      {:else}
        <label class="pill">
          <span class="cur">Page: <b>{page.name}</b></span>
          <select
            aria-label="Page"
            value={page.id}
            onchange={(e) => pickPage(e.currentTarget.value)}
          >
            {#each panel.pages as p (p.id)}
              <option value={p.id}>{p.name}</option>
            {/each}
          </select>
          <Icon name="chevron" size={16} />
        </label>
      {/if}
    </div>
  {/if}

  <div class="scroll">
    {#if panel && (!page || page.cards.length === 0)}
      <div class="empty">
        <strong>Your panel is empty</strong>
        <span>Set it up in the Projector Grid app.</span>
      </div>
    {:else if page}
      {#each page.cards as card (card.id)}
        {@const folded = commandPanel.collapsed(card)}
        <section class="card" class:folded>
          <button
            class="ch"
            aria-expanded={!folded}
            aria-label="{card.title}, {itemsText(card.items.length)}"
            onclick={() => commandPanel.toggleCard(card)}
          >
            <PanelIcon name={card.icon} />
            <span class="t">{card.title}</span>
            {#if folded}<small>{itemsText(card.items.length)}</small>{/if}
            <span class="chev" class:up={!folded}><Icon name="chevron" size={18} /></span>
          </button>
          {#if !folded}
            <div class="items">
              {#each card.items as item (item.id)}
                {@render entry(item)}
              {/each}
            </div>
          {/if}
        </section>
      {/each}
    {/if}
  </div>
</div>

<style>
  .pv {
    flex: 1;
    min-height: 0;
    display: flex;
    flex-direction: column;
  }

  .pick {
    position: relative;
    flex: none;
    padding: 0 12px 10px;
  }

  /* The closed page field: the app's 36 px pill; the real select sits invisibly over it. */
  .pill {
    position: relative;
    width: 100%;
    height: 36px;
    display: flex;
    align-items: center;
    gap: 8px;
    padding: 0 10px 0 14px;
    border: 1px solid var(--field-line);
    border-radius: 999px;
    background: var(--field);
    color: var(--text);
    font: inherit;
    font-size: 13.5px;
    text-align: left;
    cursor: pointer;
  }

  .pill:focus-within,
  .pill:focus-visible {
    outline: none;
    border-color: var(--accent);
    box-shadow: inset 0 0 0 1px var(--accent);
  }

  .cur {
    flex: 1;
    min-width: 0;
    overflow: hidden;
    color: var(--muted);
    text-overflow: ellipsis;
    white-space: nowrap;
  }

  .cur b {
    color: var(--text);
    font-weight: 600;
  }

  .pill :global(svg) {
    flex: none;
    color: var(--muted);
  }

  .pill select {
    position: absolute;
    inset: 0;
    width: 100%;
    opacity: 0;
    cursor: pointer;
  }

  /* The page list opens under the pill; a row is a finger's height. */
  .menu {
    position: absolute;
    z-index: 6;
    left: 12px;
    right: 12px;
    top: calc(100% - 6px);
    margin: 0;
    padding: 4px;
    list-style: none;
    border: 1px solid var(--line-strong);
    border-radius: 14px;
    background: var(--card);
    box-shadow: 0 8px 24px color-mix(in srgb, #000 28%, transparent);
  }

  .menu button {
    width: 100%;
    height: 44px;
    display: flex;
    align-items: center;
    gap: 10px;
    padding: 0 12px;
    border: 0;
    border-radius: 10px;
    background: none;
    color: var(--text);
    font-size: 15px;
    text-align: left;
    cursor: pointer;
  }

  .menu button:hover {
    background: var(--hover);
  }

  .menu .n {
    flex: 1;
    min-width: 0;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }

  .menu small {
    color: var(--muted);
    font-size: 12.5px;
  }

  .menu :global(svg) {
    color: var(--accent);
  }

  .scroll {
    flex: 1;
    overflow: auto;
    display: flex;
    flex-direction: column;
    gap: 10px;
    padding: 2px 12px 12px;
  }

  .empty {
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 4px;
    padding: 36px 16px;
    color: var(--muted);
    font-size: 13.5px;
    text-align: center;
  }

  .empty strong {
    color: var(--text);
    font-size: 15px;
    font-weight: 600;
  }

  .card {
    flex: none;
    padding: 4px 12px 12px;
    border: 1px solid var(--line-strong);
    border-radius: 14px;
    background: var(--card);
  }

  .card.folded {
    padding-bottom: 4px;
  }

  /* The whole header folds the card. */
  .ch {
    width: 100%;
    height: 40px;
    display: flex;
    align-items: center;
    gap: 8px;
    padding: 0;
    border: 0;
    background: none;
    color: var(--muted);
    font: inherit;
    font-size: 12.5px;
    font-weight: 600;
    text-align: left;
    cursor: pointer;
  }

  .ch > :global(svg) {
    flex: none;
    color: var(--accent);
  }

  .ch .t {
    flex: 1;
    min-width: 0;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }

  .ch small {
    flex: none;
    color: var(--faint);
    font-size: 12px;
    font-weight: 500;
  }

  .chev {
    flex: none;
    display: flex;
    color: var(--muted);
  }

  .chev.up {
    transform: rotate(180deg);
  }

  .items {
    display: flex;
    flex-direction: column;
    gap: 10px;
    padding-top: 2px;
  }

  .row {
    display: flex;
    align-items: center;
    gap: 6px;
    min-height: 40px;
  }

  .l {
    flex: none;
    width: 88px;
    min-width: 0;
    color: var(--muted);
    font-size: 13.5px;
  }

  .l.wide {
    flex: 1;
    width: auto;
  }

  .ab {
    flex: 1;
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

  .ab.full {
    width: 100%;
    flex: none;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }

  .ab:hover:not(:disabled),
  .ob:hover:not(:disabled) {
    background: var(--hover);
  }

  .ab:disabled,
  .ob:disabled,
  .run:disabled {
    opacity: 0.45;
    cursor: default;
  }

  .run {
    flex: none;
    height: 36px;
    padding: 0 16px;
    border: 0;
    border-radius: 999px;
    background: var(--pc);
    color: var(--on-pc);
    font-size: 13px;
    font-weight: 600;
    cursor: pointer;
  }

  .group {
    display: flex;
    flex-direction: column;
    gap: 4px;
  }

  .cap {
    color: var(--muted);
    font-size: 12px;
    font-weight: 550;
  }

  .grid {
    display: grid;
    grid-template-columns: repeat(var(--cols), minmax(0, 1fr));
    gap: 6px;
  }

  .ob {
    height: 36px;
    min-width: 0;
    padding: 0 6px;
    border: 1px solid var(--field-line);
    border-radius: 999px;
    background: none;
    color: var(--text);
    font-size: 13px;
    font-weight: 500;
    cursor: pointer;
  }

  .ob span {
    display: block;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }

  .unknown {
    display: flex;
    flex-direction: column;
    gap: 2px;
    min-height: 40px;
    justify-content: center;
    opacity: 0.7;
  }

  .unknown small {
    color: var(--faint);
    font-size: 12px;
  }

  .touch .ab,
  .touch .ob,
  .touch .run,
  .touch .pill {
    height: 44px;
    font-size: 14px;
  }

  .touch .l {
    font-size: 14px;
  }
</style>
