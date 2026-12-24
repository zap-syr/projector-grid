<!--
  The Panel tab of the operator's control panel: the app's command panel, read
  only. A page dropdown with two or more pages, then the page's cards (icon,
  title, fold chevron) and their items. The search button of the find bar
  stands in the panel's header. Folding, the page and the dropdown
  choices belong to this browser tab (state/commandPanel); editing is the
  app's. An item sends to the selection, like the Control tab, and the
  server looks the command up: the page only ever names the item and option.
  With one projector selected the items show what that one has now
  (state/panelValues).
  While a selected projector does not take an item, a line under it says so,
  and a control none of them takes is off.
-->
<script lang="ts">
  import { tick } from 'svelte';

  import type { PanelItem } from '../../api/types';
  import {
    deadOptions,
    itemCount,
    itemsText,
    noRepeat,
    panelItemSupport,
    type PanelItemSupport,
    type PanelPress,
    type PanelSupportNote,
    sendsAtOnce,
    showsAsButtons,
    stepWord,
    TOGGLE_OFF,
    TOGGLE_ON,
  } from '../../logic/panel';
  import { MARK_WORDS, panelButtonMark, spoken } from '../../logic/panelFace';
  import {
    markPieces,
    panelSearchCount,
    panelSearchCountLabel,
    panelSearchWords,
    searchPanel,
  } from '../../logic/panelSearch';
  import { commandPanel } from '../../state/commandPanel.svelte';
  import { control } from '../../state/control.svelte';
  import { holdFocus } from '../../state/focusHold';
  import { panelPicks } from '../../state/panelPicks.svelte';
  import { panelValues } from '../../state/panelValues.svelte';
  import { selection } from '../../state/selection.svelte';
  import { passPressed } from '../../state/shortcuts.svelte';
  import Icon from '../Icon.svelte';
  import PanelAtOnceRow from './PanelAtOnceRow.svelte';
  import PanelButtons from './PanelButtons.svelte';
  import PanelDropdown from './PanelDropdown.svelte';
  import PanelIcon from './PanelIcon.svelte';
  import PanelValueRow from './PanelValueRow.svelte';

  let {
    touch = false,
    searchButton,
    panelTab,
  }: {
    touch?: boolean;
    /** The header's search button: the find bar gives the focus back to it. */
    searchButton: HTMLButtonElement | undefined;
    /** The tab's own button: takes the focus when the search button is off. */
    panelTab: HTMLButtonElement | undefined;
  } = $props();

  const panel = $derived(commandPanel.data);
  const page = $derived(commandPanel.page);
  const severalPages = $derived(!!panel && !!page && panel.pages.length >= 2);
  /** No card on any page: the panel itself is empty, not just this page. */
  const bare = $derived(!panel || panel.pages.every((p) => p.cards.length === 0));
  let menuOpen = $state(false);
  let pick = $state<HTMLElement>();
  let root = $state<HTMLElement>();

  // The find bar. Searching changes nothing the tab keeps (page, folds, picks):
  // the results are drawn instead of the page, and closing draws the page again.
  /** Between a result card's page and card name (a constant: the markup would trim a literal's space). */
  const SEP = ' / ';
  let searching = $state(false);
  let query = $state('');
  let field = $state<HTMLInputElement>();
  /** The page list's scroll offset when the bar opened. */
  let heldScroll = 0;
  const words = $derived(searching ? panelSearchWords(query) : []);
  const showResults = $derived(!!panel && words.length > 0);
  const found = $derived(panel && showResults ? searchPanel(panel, query) : []);
  const countText = $derived(showResults ? panelSearchCountLabel(panelSearchCount(found)) : '');

  const openSearch = async () => {
    heldScroll = scroller?.scrollTop ?? 0;
    menuOpen = false;
    searching = true;
    await tick();
    field?.focus();
  };

  const closeSearch = async () => {
    if (!searching) return;
    searching = false;
    query = '';
    await tick();
    if (scroller) scroller.scrollTop = heldScroll;
    measure();
    searchButton?.focus();
  };

  // The button is the header's, the search is this tab's: closed with it.
  /** Whether the find bar is open. */
  export const searchOpen = (): boolean => searching;
  /** Whether there is anything to search. */
  export const searchable = (): boolean => !bare;
  /** What a press of the search button does. */
  export const toggleSearch = (e: MouseEvent): void => {
    if (e.detail > 1) {
      // The second click of a double click would undo the first.
      if (searching) field?.focus();
    } else void (searching ? closeSearch() : openSearch());
  };

  // A panel that is emptied or taken away closes the bar: its button is off
  // then, so the focus goes to the tab. Before the update, while what had the
  // focus is still there.
  $effect.pre(() => {
    if (!searching || !bare) return;
    const had = document.activeElement;
    searching = false;
    query = '';
    if (!had || !panelTab || !root?.contains(had)) return;
    // Else a tab that was clicked earlier would let the next arrow drive the lens.
    passPressed(had, panelTab);
    void tick().then(() => panelTab?.focus());
  });

  // Fetched again whenever the tab opens: events reach only operators, so
  // this one may be showing a panel from before it was unlocked.
  $effect(() => {
    void commandPanel.refresh();
  });

  // Nothing is disabled with no selection: a press then sends nothing, as on
  // the Control tab.
  const press = (item: PanelItem, what?: PanelPress) => () => {
    control.requestPanel(item, what);
  };

  const targets = $derived(
    selection.projectors.map((p) => ({ id: p.id, model: p.name, ip: p.ip })),
  );

  /** The projector to show the value of [item] of; null for none, several, or nothing to ask. */
  const projectorOf = (item: PanelItem): string | null =>
    item.hasValue ? panelValues.projector : null;

  /** How [item] stands with the selection. */
  const supportOf = (item: PanelItem): PanelItemSupport => {
    const series = panel?.series ?? {};
    const projector = projectorOf(item);
    // For one projector the line is about the option picked for it, not about
    // the one this tab remembers.
    const picked =
      projector === null
        ? commandPanel.picked(item, deadOptions(item, targets, series))
        : String(panelPicks.pick(projector, item.id) ?? '');
    return panelItemSupport(item, targets, series, picked);
  };

  /** The items in sight, in the order of the page: the results of a search, or the open cards. */
  const inSight = $derived.by((): PanelItem[] => {
    if (showResults) return found.flatMap((r) => r.items);
    return page?.cards.filter((c) => !commandPanel.collapsed(c)).flatMap((c) => c.items) ?? [];
  });
  $effect(() =>
    panelValues.show({ items: inSight.filter((i) => i.hasValue).map((i) => i.id), lens: false }),
  );

  const pickPage = (id: string) => {
    commandPanel.selectPage(id);
    menuOpen = false;
  };

  // The open page list takes Esc before the sheet around it does (this runs
  // in the capture phase, ahead of the sheet's own key handler).
  const onKeydown = (e: KeyboardEvent) => {
    if (e.key !== 'Escape' || e.defaultPrevented) return;
    if (menuOpen) {
      e.preventDefault();
      menuOpen = false;
    } else if (
      searching &&
      e.target instanceof Element &&
      (root?.contains(e.target) || e.target === searchButton)
    ) {
      // A value field takes its own first: it restores its number.
      if (e.target.hasAttribute('data-own-escape')) return;
      // From the field, either button or a control in the results.
      e.preventDefault();
      e.stopPropagation();
      void closeSearch();
    }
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
    // What can change the list's height: the page, folding, a new panel, the find bar.
    void panel;
    void searching;
    void found;
    void page?.cards.map((c) => commandPanel.collapsed(c));
    if (scroller) measure();
  });
</script>

<svelte:window
  onkeydowncapture={onKeydown}
  onpointerdowncapture={onPointerdown}
  onresize={measure}
/>

{#snippet marked(text: string)}
  {#if words.length === 0}{text}{:else}{#each markPieces(text, words) as p, i (i)}{#if p.marked}<mark
          >{p.text}</mark
        >{:else}{p.text}{/if}{/each}{/if}
{/snippet}

{#snippet toggle(item: PanelItem, off: boolean, projector: string | null)}
  {@const value = projector === null ? undefined : panelValues.value(item.id)}
  {@const wait = projector === null ? null : panelValues.wait(item.id)}
  <div class="row">
    <span class="l" class:off title={item.label}>{@render marked(item.label)}</span>
    <!-- The pair's buttons say which item they are for to a screen reader. -->
    {#each [[TOGGLE_ON, 'On'], [TOGGLE_OFF, 'Off']] as const as [option, word] (option)}
      {@const mark = panelButtonMark(value, option, wait)}
      <button
        class="ab mark-{mark}"
        title={MARK_WORDS[mark] || undefined}
        aria-label={spoken(`${item.label} ${word}`, MARK_WORDS[mark])}
        disabled={off}
        onkeydown={noRepeat}
        onclick={press(item, option)}>{word}</button
      >
    {/each}
  </div>
{/snippet}

{#snippet step(item: PanelItem, off: boolean)}
  <div class="row">
    <span class="l" class:off title={item.label}>{@render marked(item.label)}</span>
    <!-- Icons only: the tooltip and the screen reader name the direction. -->
    {#each ['-', '+'] as const as dir (dir)}
      <button
        class="ab icon"
        title={stepWord(item, dir)}
        aria-label="{item.label}: {stepWord(item, dir)}"
        disabled={off}
        onkeydown={noRepeat}
        onclick={press(item, { step: dir })}
        ><Icon name={dir === '-' ? 'minus' : 'plus'} size={18} /></button
      >
    {/each}
  </div>
{/snippet}

{#snippet choice(item: PanelItem, support: PanelItemSupport, projector: string | null)}
  {#if showsAsButtons(item)}
    <PanelButtons
      {item}
      value={projector === null ? undefined : panelValues.value(item.id)}
      wait={projector === null ? null : panelValues.wait(item.id)}
      {touch}
      dead={support.deadOptions}
      off={support.disabled}
      onpress={(option) => control.requestPanel(item, option)}
    />
  {:else}
    <PanelDropdown {item} {support} {projector} {touch} />
  {/if}
{/snippet}

<!-- No Tab stop: a pointer reads the list in the tooltip, a screen reader reads it all. -->
{#snippet supportLine(note: PanelSupportNote)}
  <p class="nsl" title={[note.heading, ...note.names].join('\n')}>
    <Icon name="warn" size={14} />
    <span class="nt" aria-hidden="true">{note.line}</span>
    <span class="sr">{note.line}. {note.heading} {note.names.join(', ')}</span>
  </p>
{/snippet}

{#snippet face(item: PanelItem, support: PanelItemSupport)}
  <!-- An item that is off shows no value: the projector does not have it. -->
  {@const projector = support.disabled ? null : projectorOf(item)}
  {#if item.kind === 'toggle'}
    {@render toggle(item, support.disabled, projector)}
  {:else if item.kind === 'choice'}
    {@render choice(item, support, projector)}
  {:else if item.kind === 'value' && sendsAtOnce(item)}
    <PanelAtOnceRow {item} {projector} {touch} disabled={support.disabled}>
      {#snippet caption()}{@render marked(item.label)}{/snippet}
    </PanelAtOnceRow>
  {:else if item.kind === 'value'}
    <PanelValueRow
      {item}
      {projector}
      {touch}
      disabled={support.disabled}
      onsend={(value) =>
        control.requestPanel(item, { value }, () => panelPicks.hold(projector, item.id, value))}
    >
      {#snippet caption()}{@render marked(item.label)}{/snippet}
    </PanelValueRow>
  {:else if item.kind === 'step'}
    {@render step(item, support.disabled)}
  {:else if item.kind === 'raw'}
    <div class="row">
      <span class="l wide" title={item.label}>{@render marked(item.label)}</span>
      <button class="run" onkeydown={noRepeat} onclick={press(item)}>Run</button>
    </div>
  {:else if item.kind === 'unknown'}
    <div class="unknown">
      <span class="l wide" title={item.label}>{@render marked(item.label)}</span>
      <small>Not available in this version</small>
    </div>
  {:else}
    <button
      class="ab full"
      title={item.label}
      disabled={support.disabled}
      onkeydown={noRepeat}
      onclick={press(item)}>{@render marked(item.label)}</button
    >
  {/if}
{/snippet}

{#snippet entry(item: PanelItem)}
  {@const support = supportOf(item)}
  <!-- Always the same block, so a typed number and the focus stay when the line comes or goes. -->
  <div class="item" data-hold-focus={item.label}>
    {@render face(item, support)}
    {#if support.note}{@render supportLine(support.note)}{/if}
  </div>
{/snippet}

{#snippet emptyTile()}
  <span class="tile" aria-hidden="true">
    <svg width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor">
      <rect x="4" y="4" width="16" height="6" rx="2" />
      <rect x="4" y="14" width="16" height="6" rx="2" />
    </svg>
  </span>
{/snippet}

<div class="pv" class:touch bind:this={root}>
  <!-- One row for the page field and the find bar that takes its place. With one
       page there is no field: the row grows from 0 to the bar's height and back. -->
  <div class="find" class:several={severalPages} class:open={searching} ontransitionend={measure}>
    <div class="find-in">
      <div class="fbar">
        {#if severalPages && panel && page}
          <div class="pick" class:gone={searching} bind:this={pick}>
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
        <div class="field" class:gone={severalPages && !searching} inert={!searching}>
          <span class="si"><Icon name="search" size={18} /></span>
          <input
            bind:this={field}
            bind:value={query}
            type="text"
            placeholder="Search all pages"
            aria-label="Search all pages"
            autocomplete="off"
            spellcheck="false"
            oninput={() => {
              if (scroller) scroller.scrollTop = 0;
            }}
          />
          <!-- Sized by an invisible widest label, so the count never moves the field. -->
          <span class="cnt" role="status">
            <i aria-hidden="true">8888 results</i><b>{countText}</b>
          </span>
          <button class="fx" aria-label="Close search" title="Close search" onclick={closeSearch}
            ><Icon name="close" size={18} /></button
          >
        </div>
      </div>
    </div>
  </div>

  <div class="sc">
    <div class="scroll thin-scroll" bind:this={scroller} onscroll={measure} {@attach holdFocus}>
      {#if showResults}
        {#each found as r (r.card.id)}
          <section class="card">
            <div class="rh" title="{r.page.name} / {r.card.title}">
              <PanelIcon name={r.card.icon} size={16} />
              <span class="rn"
                ><span class="pg">{@render marked(r.page.name)}{SEP}</span><b
                  >{@render marked(r.card.title)}</b
                ></span
              >
            </div>
            <div class="items">
              {#each r.items as item (item.id)}
                {@render entry(item)}
              {/each}
            </div>
          </section>
        {:else}
          <div class="empty">
            <span class="tile" aria-hidden="true"><Icon name="search" size={24} /></span>
            <strong class="nomatch" title="No commands match &quot;{query.trim()}&quot;"
              >No commands match "{query.trim()}"</strong
            >
            <span>The search looks at command, card and page names on every page of the panel.</span
            >
          </div>
        {/each}
      {:else if panel && bare}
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
  }

  /* Whichever of the page field and the find bar is not in use. */
  .gone {
    visibility: hidden;
  }

  .fx {
    flex: none;
    display: flex;
    align-items: center;
    justify-content: center;
    padding: 0;
    border: 0;
    border-radius: 999px;
    background: none;
    color: var(--muted);
    cursor: pointer;
  }

  .fx:hover {
    background: var(--hover);
    color: var(--text);
  }

  /* A grid row that grows from 0 to the field's height. */
  .find {
    flex: none;
    display: grid;
    grid-template-rows: 0fr;
    transition: grid-template-rows 180ms ease-out;
  }

  .find.open {
    grid-template-rows: 1fr;
  }

  .find-in {
    min-height: 0;
    overflow: hidden;
  }

  /* With a page field the row is always there, and the page list hangs out of it. */
  .find.several {
    grid-template-rows: 1fr;
    transition: none;
  }

  .several .find-in {
    overflow: visible;
  }

  @media (prefers-reduced-motion: reduce) {
    .find {
      transition: none;
    }
  }

  /* The page field and the find bar lie on each other. */
  .fbar {
    display: grid;
    grid-template-columns: minmax(0, 1fr);
    padding: 0 12px 10px;
  }

  .fbar > * {
    grid-area: 1 / 1;
  }

  .field {
    height: 36px;
    display: flex;
    align-items: center;
    padding: 0 2px 0 0;
    border: 1px solid var(--field-line);
    border-radius: 999px;
    background: var(--field);
    color: var(--muted);
  }

  /* The search glyph (18 px) is centred in a 39 px slot. */
  .si {
    flex: none;
    width: 39px;
    display: flex;
    justify-content: center;
  }

  .field:focus-within {
    border-color: var(--accent);
    box-shadow: inset 0 0 0 1px var(--accent);
  }

  .field :global(svg) {
    flex: none;
  }

  .field input {
    flex: 1;
    min-width: 0;
    height: 100%;
    padding: 0 0 0 2px;
    border: 0;
    outline: none;
    background: none;
    color: var(--text);
    font: inherit;
    font-size: 13.5px;
  }

  .field input::placeholder {
    color: var(--faint);
  }

  /* The count's slot is as wide as its widest label, so it never moves the field. */
  .cnt {
    flex: none;
    display: grid;
    justify-items: end;
    margin: 0 2px 0 8px;
    color: var(--faint);
    font-size: 11.5px;
    font-weight: 500;
    white-space: nowrap;
  }

  .cnt > * {
    grid-area: 1 / 1;
    font-style: normal;
    font-weight: 500;
  }

  .cnt i {
    visibility: hidden;
  }

  .fx {
    width: 32px;
    height: 32px;
  }

  .touch .field {
    height: 44px;
  }

  .touch .field input {
    font-size: 14px;
  }

  .touch .fx {
    width: 36px;
    height: 36px;
  }

  /* A result card's header: the card's icon, then the page and the card. */
  .rh {
    height: 40px;
    display: flex;
    align-items: center;
    gap: 8px;
    color: var(--muted);
    font-size: 12.5px;
  }

  .rn {
    flex: 1;
    min-width: 0;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }

  .rn .pg {
    color: var(--muted);
    font-weight: 500;
  }

  .rn b {
    color: var(--text);
    font-weight: 600;
  }

  .nomatch {
    max-width: 100%;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }

  /* The matched words wear a soft tint of the accent. */
  :global(.pv mark) {
    padding: 0 1px;
    border-radius: 3px;
    background: color-mix(in srgb, var(--accent) 22%, transparent);
    color: var(--text);
  }

  /* A switched-off name stays dimmed as a whole. A switched-off button dims by
     its opacity, which the found letters share already. */
  :global(.pv :is(.l, .cap).off mark) {
    color: inherit;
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
    left: 0;
    right: 0;
    top: calc(100% + 4px);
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

  /* A column, so a full-width button is not set on a line of text with room under it. */
  /* The radius is for the ring while the item keeps the focus of a control in it. */
  .item {
    display: flex;
    flex-direction: column;
    border-radius: 8px;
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

  .ab:hover:not(:disabled) {
    background: var(--hover);
  }

  .ab:disabled {
    opacity: 0.45;
    cursor: default;
  }

  .l.off {
    color: var(--disabled);
  }

  /* The line about the projectors an item skips, under its control. */
  .nsl {
    /* Holds the hidden text inside the list: without it that text stretches the page. */
    position: relative;
    display: flex;
    align-items: center;
    gap: 6px;
    margin: 6px 0 0;
    color: var(--warn);
    font-size: 11.5px;
    font-weight: 600;
    letter-spacing: 0.115px;
    line-height: 16px;
  }

  /* A desktop row is 4 px taller than its buttons: 6 px from them, as elsewhere. */
  .pv:not(.touch) .row + .nsl {
    margin-top: 4px;
  }

  .nt {
    min-width: 0;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }

  /* Read out, not shown. */
  .sr {
    position: absolute;
    width: 1px;
    height: 1px;
    overflow: hidden;
    clip-path: inset(50%);
    white-space: nowrap;
  }

  .ab.icon {
    display: flex;
    align-items: center;
    justify-content: center;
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
  .touch .run,
  .touch .pill {
    height: 44px;
    font-size: 14px;
  }

  .touch .l {
    font-size: 14px;
  }
</style>
