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
    buttonLabel,
    buttonOptions,
    itemCount,
    itemsText,
    TOGGLE_OFF,
    TOGGLE_ON,
  } from '../../logic/panel';
  import { commandPanel } from '../../state/commandPanel.svelte';
  import { control } from '../../state/control.svelte';
  import Icon from '../Icon.svelte';
  import OptionRow from './OptionRow.svelte';
  import PanelIcon from './PanelIcon.svelte';

  let { touch = false }: { touch?: boolean } = $props();

  const panel = $derived(commandPanel.data);
  const page = $derived(commandPanel.page);
  /** No card on any page: the panel itself is empty, not just this page. */
  const bare = $derived(!panel || panel.pages.every((p) => p.cards.length === 0));
  let menuOpen = $state(false);
  let pick = $state<HTMLElement>();

  // Fetched again whenever the tab opens: events reach only operators, so
  // this one may be showing a panel from before it was unlocked.
  $effect(() => {
    void commandPanel.refresh();
  });

  // Nothing is disabled with no selection: a press then sends nothing, as on
  // the Control tab.
  const press = (item: PanelItem, option?: string) => () => {
    control.requestPanel(item, option);
  };

  const pickPage = (id: string) => {
    commandPanel.selectPage(id);
    menuOpen = false;
  };

  // The open page list takes Esc before the sheet around it does (this runs
  // in the capture phase, ahead of the sheet's own key handler).
  const onKeydown = (e: KeyboardEvent) => {
    if (!menuOpen || e.key !== 'Escape') return;
    e.preventDefault();
    menuOpen = false;
  };

  // A press outside the list closes it, and only that: the click that
  // follows is not for the sheet's backdrop or whatever lies beneath.
  const onPointerdown = (e: PointerEvent) => {
    if (!menuOpen || (e.target instanceof Node && pick?.contains(e.target))) return;
    menuOpen = false;
    const swallow = (c: Event) => {
      c.stopPropagation();
      c.preventDefault();
    };
    window.addEventListener('click', swallow, { capture: true, once: true });
    setTimeout(() => window.removeEventListener('click', swallow, { capture: true }), 400);
  };

  // Soft fades at the list's edges say that more is out of sight. They are
  // overlays, not a mask, so a classic scrollbar keeps its full contrast.
  let scroller = $state<HTMLElement>();
  let fadeTop = $state(false);
  let fadeBottom = $state(false);
  /** Width of the list's own scrollbar (0 for overlay ones): the fades stop short of it. */
  let scrollbar = $state(0);
  const measure = () => {
    if (!scroller) return;
    scrollbar = scroller.offsetWidth - scroller.clientWidth;
    fadeTop = scroller.scrollTop > 0;
    fadeBottom = scroller.scrollTop + scroller.clientHeight < scroller.scrollHeight - 1;
  };
  $effect(() => {
    // What can change the list's height: the page, folding, a new panel.
    void panel;
    void page?.cards.map((c) => commandPanel.collapsed(c));
    if (scroller) measure();
  });
</script>

<svelte:window
  onkeydowncapture={onKeydown}
  onpointerdowncapture={onPointerdown}
  onresize={measure}
/>

{#snippet toggle(item: PanelItem)}
  <div class="row">
    <span class="l" title={item.label}>{item.label}</span>
    <!-- The pair's buttons say which item they are for to a screen reader. -->
    <button class="ab" aria-label="{item.label} On" onclick={press(item, TOGGLE_ON)}>On</button>
    <button class="ab" aria-label="{item.label} Off" onclick={press(item, TOGGLE_OFF)}>Off</button>
  </div>
{/snippet}

{#snippet choice(item: PanelItem)}
  {#if item.show === 'buttons'}
    {@const opts = buttonOptions(item).map((o) => ({ ...o, text: buttonLabel(o.label) }))}
    <div class="group" role="group" aria-label={item.label}>
      <span class="cap">{item.label}</span>
      <div class="grid" style:--cols={buttonColumns(opts.map((o) => o.text))}>
        {#each opts as o (o.id)}
          <button class="ob" title={o.label} aria-label={o.label} onclick={press(item, o.id)}
            ><span>{o.text}</span></button
          >
        {/each}
      </div>
    </div>
  {:else}
    <OptionRow
      panel
      label={item.label}
      showLabel
      options={item.options.map((o) => ({ code: o.id, label: o.label }))}
      action={item.sendLabel ?? 'Set'}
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
      <span class="l wide" title={item.label}>{item.label}</span>
      <button class="run" onclick={press(item)}>Run</button>
    </div>
  {:else if item.kind === 'unknown'}
    <div class="unknown">
      <span class="l wide" title={item.label}>{item.label}</span>
      <small>Not available in this version</small>
    </div>
  {:else}
    <button class="ab full" title={item.label} onclick={press(item)}>{item.label}</button>
  {/if}
{/snippet}

{#snippet emptyTile()}
  <span class="tile" aria-hidden="true">
    <svg width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor">
      <rect x="4" y="4" width="16" height="6" rx="2" />
      <rect x="4" y="14" width="16" height="6" rx="2" />
    </svg>
  </span>
{/snippet}

<div class="pv" class:touch>
  {#if panel && page && panel.pages.length >= 2}
    <div class="pick" bind:this={pick}>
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
              {@const here = p.id === page.id}
              <li role="option" aria-selected={here}>
                <button class="mi" class:sel={here} onclick={() => pickPage(p.id)}>
                  <span class="e"
                    >{#if here}<Icon name="checkmark" size={18} />{/if}</span
                  >
                  <span class="n">{p.name}</span>
                  <small>{itemsText(itemCount(p))}</small>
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
          <Icon name="chevron" size={18} />
        </label>
      {/if}
    </div>
  {/if}

  <div class="sc">
    <div class="scroll" bind:this={scroller} onscroll={measure}>
      {#if panel && bare}
        <div class="empty">
          {@render emptyTile()}
          <strong>Your panel is empty</strong>
          <span>Set it up in the Projector Grid app.</span>
        </div>
      {:else if panel && (!page || page.cards.length === 0)}
        <div class="empty">
          {@render emptyTile()}
          <strong>This page is empty</strong>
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
              <PanelIcon name={card.icon} size={16} />
              <span class="t" title={card.title}>{card.title}</span>
              {#if folded}<small>{itemsText(card.items.length)}</small>{/if}
              <span class="chev" class:up={!folded}><Icon name="chevron" size={18} /></span>
            </button>
            {#if !folded}
              <div class="items">
                {#each card.items as item (item.id)}
                  {@render entry(item)}
                {:else}
                  <p class="none">No commands</p>
                {/each}
              </div>
            {/if}
          </section>
        {/each}
      {/if}
    </div>
    {#if fadeTop}<span class="fade fade-top" style:right="{scrollbar}px"></span>{/if}
    {#if fadeBottom}<span class="fade fade-bottom" style:right="{scrollbar}px"></span>{/if}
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
    padding: 6px;
    list-style: none;
    border: 1px solid var(--line-strong);
    border-radius: 12px;
    background: var(--menu);
    box-shadow: 0 8px 24px color-mix(in srgb, #000 50%, transparent);
  }

  .mi {
    width: 100%;
    height: 44px;
    display: flex;
    align-items: center;
    gap: 10px;
    padding: 0 12px;
    border: 0;
    border-radius: 8px;
    background: none;
    color: var(--text);
    font: inherit;
    font-size: 15px;
    font-weight: 500;
    text-align: left;
    cursor: pointer;
  }

  .mi:hover {
    background: var(--hover);
  }

  .mi.sel {
    color: var(--accent);
    font-weight: 600;
  }

  /* The check's slot is always there, so the names line up whether or not one is chosen. */
  .mi .e {
    flex: none;
    width: 18px;
    height: 18px;
    display: flex;
  }

  .mi .n {
    flex: 1;
    min-width: 0;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }

  .mi small {
    flex: none;
    color: var(--faint);
    font-size: 11.5px;
    font-weight: 500;
  }

  .sc {
    position: relative;
    flex: 1;
    min-height: 0;
    display: flex;
    flex-direction: column;
  }

  .scroll {
    flex: 1;
    min-height: 0;
    overflow: auto;
    display: flex;
    flex-direction: column;
    gap: 10px;
    padding: 2px 12px 12px;
  }

  .fade {
    position: absolute;
    left: 0;
    height: 32px;
    pointer-events: none;
  }

  .fade-top {
    top: 0;
    background: linear-gradient(to bottom, var(--surface), transparent);
  }

  .fade-bottom {
    bottom: 0;
    background: linear-gradient(to top, var(--surface), transparent);
  }

  .empty {
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 4px;
    padding: 48px 16px;
    color: var(--muted);
    font-size: 13.5px;
    text-align: center;
  }

  .empty strong {
    color: var(--text);
    font-size: 15px;
    font-weight: 600;
  }

  /* The app's empty-state tile: 48 px, the card colour, the accent glyph. */
  .tile {
    width: 48px;
    height: 48px;
    margin-bottom: 8px;
    display: flex;
    align-items: center;
    justify-content: center;
    border-radius: 14px;
    background: var(--soft);
    color: var(--accent);
  }

  .tile svg {
    stroke-width: 1.8;
    stroke-linecap: round;
    stroke-linejoin: round;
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

  /* The whole header folds the card. Its hover fill and its focus ring are
     one shape: 4 px in from the card's edge, corners 8. */
  .ch {
    width: calc(100% + 16px);
    height: 40px;
    margin: 0 -8px;
    display: flex;
    align-items: center;
    gap: 8px;
    padding: 0 8px;
    border: 0;
    border-radius: 8px;
    background: none;
    color: var(--text);
    font: inherit;
    font-size: 12.5px;
    font-weight: 600;
    text-align: left;
    cursor: pointer;
  }

  .ch:hover,
  .ch:active {
    background: var(--hover);
  }

  .ch:focus-visible {
    outline-offset: -2px;
  }

  .ch > :global(svg) {
    flex: none;
    color: var(--muted);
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
    font-size: 11.5px;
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

  .none {
    margin: 0;
    color: var(--faint);
    font-size: 12px;
  }

  .row {
    display: flex;
    align-items: center;
    gap: 8px;
    min-height: 40px;
  }

  /* An item's name: one line, cut with an ellipsis (its full text is the tooltip). */
  .l {
    flex: none;
    width: 120px;
    min-width: 0;
    overflow: hidden;
    color: var(--muted);
    font-size: 13.5px;
    text-overflow: ellipsis;
    white-space: nowrap;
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

  .ab:hover,
  .ob:hover {
    background: var(--hover);
  }

  .run {
    flex: none;
    width: 64px;
    height: 36px;
    padding: 0;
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

  .unknown .l {
    flex: none;
  }

  .unknown small {
    color: var(--faint);
    font-size: 12px;
  }

  .touch .ch {
    height: 44px;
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
