<!--
  Operator control panel, in the app's control-bar order: Power, Shutter, OSD,
  Input, Lens, Test pattern. Acts on the selection; disabled while nothing is
  selected. A side panel on desktop, the content of a bottom sheet on a phone.
-->
<script lang="ts">
  import type { Config, LensAxis } from '../../api/types';
  import { act, type ControlAction, projectorCount, type LensSpeed } from '../../logic/actions';
  import { testPatternLabel } from '../../logic/cells';
  import { noRepeat } from '../../logic/panel';
  import { MAIN_PATTERNS, patternSwatch } from '../../logic/patterns';
  import { alignment } from '../../state/alignment.svelte';
  import { commandPanel } from '../../state/commandPanel.svelte';
  import { control } from '../../state/control.svelte';
  import { details } from '../../state/details.svelte';
  import { device } from '../../state/device.svelte';
  import { holdFocus } from '../../state/focusHold';
  import { lensSpeed } from '../../state/lensSpeed.svelte';
  import { selection } from '../../state/selection.svelte';
  import { session } from '../../state/session.svelte';
  import { view } from '../../state/view.svelte';
  import Icon from '../Icon.svelte';
  import DetectedLens from './DetectedLens.svelte';
  import HoldButton from './HoldButton.svelte';
  import LensIcon, { type LensDirection } from './LensIcon.svelte';
  import OptionRow from './OptionRow.svelte';
  import PanelView from './PanelView.svelte';

  let {
    config,
    sheet = false,
    columns = false,
    embedded = false,
    onclose,
  }: {
    config: Config;
    sheet?: boolean;
    /** A tablet's bottom sheet: the lens in a second column. */
    columns?: boolean;
    /** Inside the phone's Alignment screen: no header of its own. */
    embedded?: boolean;
    onclose: () => void;
  } = $props();

  /** Alignment mode: the mode owns shutters and patterns, so only the lens is left, on the focused projector. */
  const lensOnly = $derived(alignment.active);

  /**
   * The app's command panel is the operator's second tab. Not in Alignment
   * mode (only the lens is left to drive) nor inside its screen, and never for
   * a viewer, who cannot press anything.
   */
  const hasPanel = $derived(session.role === 'operator' && !embedded && !lensOnly);
  const showPanel = $derived(hasPanel && commandPanel.tab === 'panel');
  /** The Panel tab's content, while it is open: the find bar is its own, the button for it here. */
  let panelView = $state<PanelView>();
  let searchButton = $state<HTMLButtonElement>();
  let panelTab = $state<HTMLButtonElement>();
  /** The details button's name and tooltip while it is off. */
  const NO_DETAILS = 'Details (select one projector)';

  /** Touch screens get the big lens block; the app's 40 px buttons need a mouse. */
  const touchLens = $derived(device.phone || device.touch);

  const count = $derived(selection.projectors.length);
  /** Lens steps go without a dialog, so the heading says when some targets are out of sight. */
  const hiddenCount = $derived(view.hiddenSelected.length);
  const patternLabels = $derived(new Map(config.testPatterns.map((t) => [t.code, t.label])));
  /** Any code from the config lists → its label, for confirm titles. */
  const codeLabels = $derived(
    new Map([...config.inputs, ...config.lensCalibrations].map((o) => [o.code, o.label])),
  );
  const codeLabel = (code: string) => codeLabels.get(code) ?? testPatternLabel(code, patternLabels);
  const morePatterns = $derived(
    config.testPatterns
      .map((t) => t.code)
      .filter((c) => c !== 'OTS:00' && !MAIN_PATTERNS.includes(c)),
  );
  // With one projector selected its pattern is highlighted.
  const current = $derived(count === 1 ? (selection.projectors[0]?.testPattern ?? null) : null);

  let showMore = $state(false);
  const phoneTiles = $derived(showMore ? [...MAIN_PATTERNS, ...morePatterns] : MAIN_PATTERNS);
  /** Desktop: Lens setup (calibration) folds away, closed by default. */
  let setupOpen = $state(false);
  /** The app's four quick patterns beside *Off*. */
  const FAVOURITES = ['OTS:08', 'OTS:07', 'OTS:01', 'OTS:02'];
  /** Power, Shutter and OSD rows: green icon for what turns the picture on, red for off. */
  const STATE_ROWS = [
    {
      label: 'Power',
      on: act.power(true),
      onLabel: 'On',
      onIcon: 'power',
      off: act.power(false),
      offLabel: 'Standby',
      offIcon: 'moon',
    },
    {
      label: 'Shutter',
      on: act.shutter(true),
      onLabel: 'Open',
      onIcon: 'eye',
      off: act.shutter(false),
      offLabel: 'Close',
      offIcon: 'eyeOff',
    },
    {
      label: 'OSD',
      on: act.osd(true),
      onLabel: 'On',
      onIcon: 'osd',
      off: act.osd(false),
      offLabel: 'Off',
      offIcon: 'osdOff',
    },
  ] as const;
  const one = $derived(count === 1 ? selection.projectors[0] : undefined);
  /** Touch lens block only: the mouse layout has a button per speed, like the app. */
  const speed = $derived(lensSpeed.value);
  const speeds: LensSpeed[] = ['slow', 'normal', 'fast'];
  const FAST_TO_SLOW: LensSpeed[] = ['fast', 'normal', 'slow'];
  const SLOW_TO_FAST: LensSpeed[] = ['slow', 'normal', 'fast'];
  const cap = (s: string) => s[0]?.toUpperCase() + s.slice(1);
  const axes = [
    { axis: 'focus', label: 'Focus', minus: 'Near', plus: 'Far' },
    { axis: 'zoom', label: 'Zoom', minus: 'Out', plus: 'In' },
  ] as const;
  const dirNames = { up: 'up', down: 'down', left: 'left', right: 'right' } as const;

  /** Lens lock of the selection, as on the app's Lens shift card. */
  const lockedCount = $derived(selection.projectors.filter((p) => p.lensLocked).length);
  const lockState = $derived(lockedCount === 0 ? 'none' : lockedCount === count ? 'all' : 'some');
  /** All of the selection locked: the motor buttons are disabled in place. */
  const lensLocked = $derived(lockState === 'all');
  /**
   * Alignment mode's focused projector is offline or cannot be selected: the
   * selection is empty, so nothing of the lens has anywhere to go.
   */
  const lensAway = $derived(lensOnly && count === 0);
  const motorsOff = $derived(lensLocked || lensAway);
  const lockTitle = $derived(
    lockState === 'all'
      ? `Unlock lens (${projectorCount(count)})`
      : lockState === 'some'
        ? `Lens locked on ${lockedCount} of ${projectorCount(count)}. Click to lock all`
        : 'Lock lens',
  );

  const send = (a: ControlAction) => control.request(a, codeLabel);
  const step = (axis: LensAxis, plus: boolean, s: LensSpeed) => () =>
    send(act.lensStep(axis, plus, s));
</script>

{#snippet lensButton(
  dir: LensDirection,
  axis: LensAxis,
  plus: boolean,
  s: LensSpeed,
  name: string = dirNames[dir],
)}
  <HoldButton
    label="{axis === 'shiftH' || axis === 'shiftV' ? 'Shift' : cap(axis)} {name}, {s}"
    disabled={motorsOff}
    onstep={step(axis, plus, s)}
  >
    <LensIcon {dir} speed={s} />
  </HoldButton>
{/snippet}

{#snippet lockButton(size: number)}
  <!-- Outlined with an open lock when none of the selection is locked, filled
       when all of it is, blue with a dot when part of it is. -->
  <button
    class="hbtn lockb"
    class:all={lockState === 'all'}
    class:some={lockState === 'some'}
    aria-label={lockTitle}
    aria-pressed={lockState === 'all'}
    title={touchLens ? undefined : lockTitle}
    disabled={lensAway}
    onkeydown={noRepeat}
    onclick={() => send(act.lensLock(lockState !== 'all'))}
    ><Icon name={lockState === 'none' ? 'unlock' : 'lock'} {size} /></button
  >
{/snippet}

{#snippet homeButton(size: number)}
  <button
    class="hbtn"
    aria-label="Home position"
    title={touchLens ? undefined : 'Home position'}
    disabled={motorsOff}
    onkeydown={noRepeat}
    onclick={() => send(act.lensHome())}><Icon name="home" {size} /></button
  >
{/snippet}

<aside
  class="panel"
  class:sheet
  class:embedded
  class:touch={touchLens}
  aria-label={lensOnly ? 'Lens' : 'Control'}
  data-control-panel={lensOnly ? undefined : ''}
>
  {#if !embedded}
    <header>
      <div class="ttl">
        {#if lensOnly}
          <h3 class="lens">Lens</h3>
          <small class="mono">{alignment.focused?.ip ?? ''}</small>
        {:else}
          <h3>Control</h3>
          {#if one}
            <!-- Too long for the line, the name gives way: the address tells which one it is. -->
            <small class="mono one" title="{one.name} ({one.ip})"
              ><span class="nm">{one.name}</span><span class="ip">{` (${one.ip})`}</span></small
            >
          {:else if count > 1}
            <small>{count} selected{hiddenCount > 0 ? `, ${hiddenCount} hidden` : ''}</small>
          {:else}
            <small>No projectors selected</small>
          {/if}
        {/if}
      </div>
      <!-- A button that is switched off while it has the focus leaves the focus here. -->
      <div class="acts" data-hold-focus="Control panel" {@attach holdFocus}>
        {#if showPanel}
          <!-- First, so the others keep their place when the tab changes. -->
          <button
            class="x"
            bind:this={searchButton}
            aria-label="Search panel"
            title={touchLens ? undefined : 'Search panel'}
            aria-pressed={panelView?.searchOpen() ?? false}
            disabled={!panelView?.searchable()}
            onkeydown={noRepeat}
            onclick={(e) => panelView?.toggleSearch(e)}
          >
            <Icon name="search" size={touchLens ? 22 : 18} />
          </button>
        {/if}
        {#if !sheet}
          <!-- Off unless one projector is selected; in Alignment mode hidden, in its place. -->
          <button
            class="x info"
            class:hid={lensOnly}
            aria-label={one ? `Details of ${one.ip}` : NO_DETAILS}
            title={touchLens ? undefined : one ? 'Details' : NO_DETAILS}
            tabindex={lensOnly ? -1 : undefined}
            disabled={!one}
            onclick={() => {
              if (one)
                details.toggle(
                  one.id,
                  view.shown.map((p) => p.id),
                );
            }}
          >
            <Icon name="info" size={touchLens ? 22 : 18} />
          </button>
        {/if}
        <button
          class="x"
          aria-label={sheet ? 'Close' : 'Hide control panel'}
          title={touchLens ? undefined : sheet ? 'Close' : 'Hide'}
          onclick={onclose}
        >
          <Icon name="close" size={touchLens ? 24 : 15} />
        </button>
      </div>
    </header>
  {/if}

  {#if hasPanel}
    <div class="seg tabs" role="group" aria-label="Control view">
      <button aria-pressed={!showPanel} onclick={() => commandPanel.setTab('control')}
        >Control</button
      >
      <button
        bind:this={panelTab}
        aria-pressed={showPanel}
        onclick={() => commandPanel.setTab('panel')}>Panel</button
      >
    </div>
  {/if}

  {#if showPanel}
    <PanelView bind:this={panelView} touch={touchLens} {searchButton} {panelTab} />
  {:else}
    <!-- In Alignment mode this is the lens block, which keeps the focus when a
         focused projector that goes offline switches its buttons off. -->
    <div
      class="body thin-scroll"
      class:columns={columns && !lensOnly}
      data-hold-focus={lensOnly ? 'Lens' : undefined}
      {@attach holdFocus}
    >
      {#if lensOnly}
        {#if touchLens}{@render lens()}{:else}{@render deskLens()}{/if}
      {:else if columns}
        <div class="col">
          {@render basics()}
          {@render patterns()}
        </div>
        <div class="col">{@render lens()}</div>
      {:else if touchLens}
        {@render basics()}
        {@render lens()}
        {@render patterns()}
      {:else}
        {@render desk()}
      {/if}
    </div>
  {/if}
</aside>

{#snippet desk()}
  <div class="card rows">
    {#each STATE_ROWS as r (r.label)}
      <div class="srow">
        <span class="l">{r.label}</span>
        <button class="ab g" onkeydown={noRepeat} onclick={() => send(r.on)}
          ><Icon name={r.onIcon} size={18} />{r.onLabel}</button
        >
        <button class="ab r" onkeydown={noRepeat} onclick={() => send(r.off)}
          ><Icon name={r.offIcon} size={18} />{r.offLabel}</button
        >
      </div>
    {/each}
  </div>
  <div class="card">
    <div class="ch"><Icon name="input" size={16} />Input</div>
    <OptionRow label="Input" options={config.inputs} onset={(code) => send(act.input(code))} />
  </div>
  {@render deskLens()}
  <div class="card">
    <div class="ch"><Icon name="grid" size={16} />Test pattern</div>
    <div class="pats">
      <button
        class="pt off"
        class:cur={current === 'OTS:00'}
        onkeydown={noRepeat}
        onclick={() => send(act.testPattern('OTS:00'))}><Icon name="gridOff" size={18} />Off</button
      >
      {#each FAVOURITES as code (code)}
        <button
          class="pt"
          class:cur={current === code}
          aria-label={codeLabel(code)}
          title={codeLabel(code)}
          onkeydown={noRepeat}
          onclick={() => send(act.testPattern(code))}
          ><i style:background={patternSwatch(code) ?? 'var(--soft)'}></i></button
        >
      {/each}
    </div>
    <OptionRow
      label="Test pattern"
      action="Show"
      options={config.testPatterns.filter((t) => t.code !== 'OTS:00')}
      swatch={patternSwatch}
      onset={(code) => send(act.testPattern(code))}
    />
  </div>
{/snippet}

{#snippet deskLens()}
  <div class="card">
    <div class="ch">
      <Icon name="lens" size={16} />Lens shift
      {#if hiddenCount > 0}<span class="lhid">{count} projectors, {hiddenCount} hidden</span>{/if}
      {@render lockButton(16)}
      {@render homeButton(16)}
    </div>
    <!-- The app's cross: per direction slow, normal, fast from the centre out. -->
    <div class="xpad">
      {#each FAST_TO_SLOW as sp, i (sp)}
        <div class="lb" style:grid-area="{i + 1} / 4">
          {@render lensButton('up', 'shiftV', true, sp)}
        </div>
        <div class="lb" style:grid-area="4 / {i + 1}">
          {@render lensButton('left', 'shiftH', false, sp)}
        </div>
        <div class="lb" style:grid-area="4 / {7 - i}">
          {@render lensButton('right', 'shiftH', true, sp)}
        </div>
        <div class="lb" style:grid-area="{7 - i} / 4">
          {@render lensButton('down', 'shiftV', false, sp)}
        </div>
      {/each}
    </div>
    {#each axes as a (a.axis)}
      <div class="lr2">
        <span class="l">{a.label}</span>
        {#each FAST_TO_SLOW as sp (sp)}
          <div class="lb">{@render lensButton('left', a.axis, false, sp, a.minus)}</div>
        {/each}
        <span class="gp"></span>
        {#each SLOW_TO_FAST as sp (sp)}
          <div class="lb">{@render lensButton('right', a.axis, true, sp, a.plus)}</div>
        {/each}
      </div>
    {/each}
    <button class="disc" aria-expanded={setupOpen} onclick={() => (setupOpen = !setupOpen)}>
      <Icon name="tune" size={18} />Lens setup<span class="cv" class:open={setupOpen}
        ><Icon name="right" size={18} /></span
      >
    </button>
    {#if setupOpen}
      <div class="setup">
        <DetectedLens />
        <OptionRow
          label="Calibration"
          showLabel
          disabled={motorsOff}
          options={config.lensCalibrations}
          onset={(code) => send(act.lensCalibration(code))}
        />
      </div>
    {/if}
  </div>
{/snippet}

{#snippet basics()}
  <!-- Touch: the desktop's cards at finger size (boards *Phone: Control sheet*,
       *Tablet portrait 820*): 60 px rows, 44 px buttons. -->
  <div class="card rows">
    {#each STATE_ROWS as r (r.label)}
      <div class="srow">
        <span class="l">{r.label}</span>
        <button class="ab g" onkeydown={noRepeat} onclick={() => send(r.on)}
          ><Icon name={r.onIcon} size={18} />{r.onLabel}</button
        >
        <button class="ab r" onkeydown={noRepeat} onclick={() => send(r.off)}
          ><Icon name={r.offIcon} size={18} />{r.offLabel}</button
        >
      </div>
    {/each}
  </div>
  <div class="card">
    <div class="ch"><Icon name="input" size={16} />Input</div>
    <OptionRow
      label="Input"
      options={config.inputs}
      touch
      onset={(code) => send(act.input(code))}
    />
  </div>
{/snippet}

{#snippet lens()}
  {#if embedded}
    <!-- The Alignment screen's card: the lens on the focused projector, with
         Home in its header as on the Control sheet. -->
    <div class="ch tall">
      <Icon name="lens" size={16} />Lens, <span class="mono">{alignment.focused?.ip ?? ''}</span>
      {@render lockButton(20)}
      {@render homeButton(20)}
    </div>
    {@render touchLensBody()}
    {@render touchSetup()}
  {:else}
    <div class="card">
      <div class="ch tall">
        <Icon name="lens" size={16} />Lens
        {#if hiddenCount > 0}<span class="lhid">{count} projectors, {hiddenCount} hidden</span>{/if}
        {@render lockButton(20)}
        {@render homeButton(20)}
      </div>
      {@render touchLensBody()}
      {@render touchSetup()}
    </div>
  {/if}
{/snippet}

{#snippet touchLensBody()}
  <!-- One speed switch and big single-step buttons, well apart, so a finger
       can't hit Focus for Zoom. -->
  <div class="seg" role="group" aria-label="Lens speed">
    {#each speeds as s (s)}
      <button aria-pressed={speed === s} onclick={() => lensSpeed.set(s)}>{cap(s)}</button>
    {/each}
  </div>
  <div class="dpad">
    <span></span>
    <HoldButton label="Shift up" disabled={motorsOff} onstep={step('shiftV', true, speed)}
      ><Icon name="up" size={26} /></HoldButton
    >
    <span></span>
    <HoldButton label="Shift left" disabled={motorsOff} onstep={step('shiftH', false, speed)}
      ><Icon name="left" size={26} /></HoldButton
    >
    <span class="hub">{lensLocked ? 'Locked' : 'Shift'}</span>
    <HoldButton label="Shift right" disabled={motorsOff} onstep={step('shiftH', true, speed)}
      ><Icon name="right" size={26} /></HoldButton
    >
    <span></span>
    <HoldButton label="Shift down" disabled={motorsOff} onstep={step('shiftV', false, speed)}
      ><Icon name="down" size={26} /></HoldButton
    >
    <span></span>
  </div>
  {#each axes as a (a.axis)}
    <div class="big">
      <span class="l">{a.label}</span>
      <HoldButton
        label="{a.label} {a.minus}"
        disabled={motorsOff}
        onstep={step(a.axis, false, speed)}
        ><span class="bl"><Icon name="left" size={20} />{a.minus}</span></HoldButton
      >
      <HoldButton label="{a.label} {a.plus}" disabled={motorsOff} onstep={step(a.axis, true, speed)}
        ><span class="bl">{a.plus}<Icon name="right" size={20} /></span></HoldButton
      >
    </div>
  {/each}
{/snippet}

{#snippet touchSetup()}
  <!-- Calibration is rare: folded, as on the desktop. -->
  <button class="disc" aria-expanded={setupOpen} onclick={() => (setupOpen = !setupOpen)}>
    <Icon name="tune" size={18} />Lens setup<span class="cv" class:open={setupOpen}
      ><Icon name="right" size={18} /></span
    >
  </button>
  {#if setupOpen}
    <div class="setup">
      <DetectedLens />
      <OptionRow
        label="Calibration"
        showLabel
        touch
        disabled={motorsOff}
        options={config.lensCalibrations}
        onset={(code) => send(act.lensCalibration(code))}
      />
    </div>
  {/if}
{/snippet}

{#snippet patterns()}
  <div class="card">
    <div class="ch">
      <Icon name="grid" size={16} />Test pattern
      {#if device.phone}<em class="cnt"
          >{phoneTiles.length} of {MAIN_PATTERNS.length + morePatterns.length}</em
        >{/if}
    </div>
    {#if device.phone}
      <!-- Phone: a full-width Off, then 74 px tiles with the name, four a row. -->
      <button
        class="tpoff"
        class:cur={current === 'OTS:00'}
        onkeydown={noRepeat}
        onclick={() => send(act.testPattern('OTS:00'))}><Icon name="gridOff" size={20} />Off</button
      >
      <div class="tpgrid">
        {#each phoneTiles as code (code)}
          <button
            class="tp"
            class:cur={current === code}
            aria-label={codeLabel(code)}
            onkeydown={noRepeat}
            onclick={() => send(act.testPattern(code))}
          >
            <span class="img" style:background={patternSwatch(code) ?? 'var(--hover)'}></span>
            <span class="nm">{codeLabel(code)}</span>
          </button>
        {/each}
      </div>
      <button class="link" onclick={() => (showMore = !showMore)}>
        <Icon name={showMore ? 'up' : 'down'} size={18} />{showMore
          ? 'Fewer patterns'
          : 'More patterns'}
      </button>
    {:else}
      <!-- Tablets: the desktop layout at 44 px; the tile grid made the upright
           sheet's left column far taller than the lens (owner, 2026-10-21). -->
      <div class="pats touchpats">
        <button
          class="pt off"
          class:cur={current === 'OTS:00'}
          onkeydown={noRepeat}
          onclick={() => send(act.testPattern('OTS:00'))}
          ><Icon name="gridOff" size={20} />Off</button
        >
        {#each FAVOURITES as code (code)}
          <button
            class="pt"
            class:cur={current === code}
            aria-label={codeLabel(code)}
            onkeydown={noRepeat}
            onclick={() => send(act.testPattern(code))}
            ><i style:background={patternSwatch(code) ?? 'var(--soft)'}></i></button
          >
        {/each}
      </div>
      <OptionRow
        label="Test pattern"
        action="Show"
        options={config.testPatterns.filter((t) => t.code !== 'OTS:00')}
        swatch={patternSwatch}
        touch
        onset={(code) => send(act.testPattern(code))}
      />
    {/if}
  </div>
{/snippet}

<style>
  .panel {
    position: relative;
    z-index: 5;
    width: 344px;
    min-height: 0;
    display: flex;
    flex-direction: column;
    background: var(--surface);
    border-left: 1px solid var(--line);
  }

  .panel.sheet {
    width: 100%;
    flex: 1;
    border-left: 0;
    background: none;
  }

  .sheet header {
    border-bottom: 0;
    padding-top: 0;
  }

  .panel.embedded {
    width: 100%;
    border-left: 0;
    background: none;
  }

  .embedded .body {
    display: block;
    overflow: visible;
    padding: 0;
  }

  h3.lens {
    color: var(--align);
  }

  header {
    display: flex;
    align-items: center;
    gap: 10px;
    padding: 10px 10px 10px 18px;
    border-bottom: 1px solid var(--line);
  }

  h3 {
    margin: 0;
    font-size: 15px;
    font-weight: 650;
  }

  /* The round buttons at the header's end: the title gives way to them, never they to it. */
  .acts {
    flex: none;
    display: flex;
    align-items: center;
    gap: 4px;
    border-radius: 999px;
  }

  .sheet .acts {
    gap: 10px;
  }

  .x.hid {
    visibility: hidden;
  }

  .x {
    width: 30px;
    height: 30px;
    display: flex;
    align-items: center;
    justify-content: center;
    border: 0;
    border-radius: 50%;
    background: none;
    color: var(--muted);
    cursor: pointer;
  }

  .x:hover:not(:disabled) {
    background: var(--hover);
    color: var(--text);
  }

  .x:disabled {
    opacity: 0.4;
    cursor: default;
  }

  /* Touch: the Alerts panel's header, a 44 px close a finger can hit. */
  .touch header {
    padding: 8px 12px 8px 18px;
  }

  .touch h3 {
    font-size: 19px;
    font-weight: 700;
    letter-spacing: -0.01em;
  }

  .touch .x {
    width: 44px;
    height: 44px;
    background: var(--hover);
    color: var(--text);
  }

  /* On, like the alert bell while its panel is open; the pointer over it changes nothing. */
  .panel .x[aria-pressed='true'],
  .panel .x[aria-pressed='true']:hover {
    background: var(--accent-soft);
    color: var(--accent);
  }

  .body {
    flex: 1;
    overflow: auto;
    display: flex;
    flex-direction: column;
    gap: 10px;
    padding: 12px;
  }

  /* A sheet's header has no rule under it: its own space is enough. */
  .sheet .body {
    padding-top: 0;
  }

  /* ── Touch: the same cards at finger size ─────────────────────────────── */
  .touch .srow {
    gap: 8px;
    height: 60px;
  }

  .touch .srow .l {
    font-size: 14px;
  }

  .touch .ab {
    height: 44px;
    font-size: 14px;
  }

  .touch .ch {
    font-size: 13px;
  }

  .ch.tall {
    height: 44px;
  }

  .touch .hbtn {
    width: 44px;
    height: 44px;
    color: var(--text);
  }

  .cnt {
    margin-left: auto;
    font-style: normal;
    font-size: 12px;
    font-weight: 500;
    color: var(--faint);
  }

  .ch .mono {
    font-family: var(--mono);
    letter-spacing: 0;
    font-weight: 500;
  }

  .touch .disc {
    height: 52px;
    margin-top: 4px;
    font-size: 14px;
  }

  .touch .setup {
    padding: 2px 0 4px;
  }

  /* ── Phone: test pattern tiles (board *Phone: test pattern…*) ─────────── */
  .tpoff {
    width: 100%;
    height: 52px;
    display: flex;
    align-items: center;
    justify-content: center;
    gap: 8px;
    margin-bottom: 10px;
    border: 1px solid var(--field-line);
    border-radius: 999px;
    background: none;
    font-size: 15px;
    font-weight: 500;
    cursor: pointer;
  }

  .tpoff :global(svg) {
    color: var(--err);
  }

  .tpoff.cur {
    border-color: var(--accent);
    box-shadow: inset 0 0 0 1px var(--accent);
    color: var(--accent);
  }

  .tpgrid {
    display: grid;
    grid-template-columns: repeat(4, minmax(0, 1fr));
    gap: 8px;
  }

  .tp {
    height: 74px;
    display: flex;
    flex-direction: column;
    gap: 5px;
    min-width: 0;
    padding: 6px 6px 0;
    border-radius: 12px;
    border: 1px solid var(--line-strong);
    background: none;
    font-size: 11.5px;
    font-weight: 500;
    color: var(--muted);
    cursor: pointer;
  }

  /* With one projector selected its pattern is framed in primary. */
  .tp.cur {
    border-color: var(--accent);
    box-shadow: inset 0 0 0 1px var(--accent);
    background: color-mix(in srgb, var(--accent) 8%, transparent);
    color: var(--accent);
    font-weight: 600;
  }

  .tp .img {
    height: 36px;
    flex: none;
    border-radius: 6px;
    box-shadow: inset 0 0 0 1px var(--line-strong);
  }

  .tp .nm {
    overflow: hidden;
    text-align: center;
    text-overflow: ellipsis;
    white-space: nowrap;
  }

  .link {
    height: 44px;
    margin-top: 6px;
    display: inline-flex;
    align-items: center;
    gap: 6px;
    padding: 0 4px;
    border: 0;
    background: none;
    color: var(--accent);
    font-size: 14px;
    font-weight: 600;
    cursor: pointer;
  }

  /* Tablets: the desktop's Off + four swatches, at 44 px. Off is as wide as
     its word with room around it, the swatches share the rest evenly
     (owner, 2026-10-23). */
  .pats.touchpats {
    display: grid;
    grid-template-columns: auto repeat(4, minmax(0, 1fr));
  }

  .touchpats .pt {
    width: auto;
    min-width: 0;
    height: 44px;
  }

  .touchpats .pt.off {
    padding: 0 16px;
    font-size: 15px;
  }

  /* The strip's look is controls.css; this is its grid and size. */
  .seg {
    display: grid;
    grid-auto-flow: column;
    grid-auto-columns: 1fr;
    margin-bottom: 14px;
  }

  .seg button {
    height: 38px;
    font-size: 14px;
    font-weight: 550;
  }

  /* Control | Panel: under the header, at the cards' side margin, wherever the tab. */
  .seg.tabs {
    flex: none;
    height: 40px;
    margin: 0 12px 12px;
    border: 1px solid var(--line);
    box-shadow: none;
  }

  /* The track is 40 px with its 1 px line, the tabs 32 px inside it. */
  .seg.tabs button {
    height: 32px;
    font-size: 14px;
    font-weight: 500;
  }

  .seg.tabs button[aria-pressed='true'] {
    font-weight: 600;
  }

  /* Touch lens block: 64 px arrows 10 px apart, an inert centre. */
  .dpad {
    display: grid;
    grid-template-columns: repeat(3, 64px);
    grid-template-rows: repeat(3, 64px);
    gap: 10px;
    justify-content: center;
    margin-bottom: 10px;
  }

  .dpad :global(button),
  .big :global(button) {
    background: none;
  }

  .hub {
    display: flex;
    align-items: center;
    justify-content: center;
    border: 1px dashed var(--line-strong);
    border-radius: 50%;
    color: var(--faint);
    font-size: 11.5px;
    font-weight: 600;
  }

  /* Focus / Zoom: the label, then 56 px Near / Far, Out / In. */
  .big {
    display: grid;
    grid-template-columns: 56px 1fr 1fr;
    align-items: center;
    gap: 8px;
    height: 64px;
    border-top: 1px solid var(--line);
  }

  .big .l {
    color: var(--muted);
    font-size: 14px;
  }

  .big :global(button) {
    height: 56px;
  }

  .bl {
    display: flex;
    align-items: center;
    gap: 6px;
    font-size: 14px;
    font-weight: 600;
  }

  /* Tablet bottom sheet: the lens beside the rest. */
  .body.columns {
    display: grid;
    grid-template-columns: 1fr 1fr;
    align-items: start;
    gap: 12px;
  }

  .col {
    min-width: 0;
    display: flex;
    flex-direction: column;
    gap: 10px;
  }

  .lhid {
    margin-left: 8px;
    color: var(--muted);
    font-weight: 600;
    text-transform: none;
    letter-spacing: 0;
  }

  /* ── Desktop: the app's control bar (cards, 36 px controls) ─────────── */
  .panel:not(.touch):not(.sheet) {
    width: 344px;
    background: var(--app);
  }

  .ttl {
    flex: 1;
    display: flex;
    flex-direction: column;
    gap: 1px;
    min-width: 0;
  }

  .ttl small {
    color: var(--muted);
    font-size: 12.5px;
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }

  .ttl small.mono {
    font-family: var(--mono);
    letter-spacing: 0;
    font-size: 12px;
    /* As tall as the 12.5 px line for several projectors: one or many, nothing moves. */
    line-height: calc(1.45 * 12.5 / 12);
  }

  .ttl .one {
    display: flex;
  }

  .ttl .one span {
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: pre;
  }

  .ttl .nm {
    min-width: 0;
  }

  /* Whole at every width that has room for an address at all. */
  .ttl .ip {
    flex: none;
    max-width: 100%;
  }

  .panel:not(.touch) header {
    height: 60px;
    padding: 0 8px 0 16px;
    border-bottom: 0;
  }

  .card {
    flex: none;
    padding: 10px 12px 12px;
    border: 1px solid var(--line-strong);
    border-radius: 14px;
    background: var(--card);
  }

  .card.rows {
    padding-top: 2px;
    padding-bottom: 2px;
  }

  .ch {
    display: flex;
    align-items: center;
    gap: 8px;
    height: 28px;
    margin-bottom: 8px;
    color: var(--muted);
    font-size: 12.5px;
    font-weight: 600;
  }

  .ch > :global(svg) {
    color: var(--accent);
  }

  .srow {
    display: flex;
    align-items: center;
    gap: 6px;
    height: 50px;
  }

  .srow + .srow {
    border-top: 1px solid var(--line);
  }

  .srow .l {
    width: 62px;
    flex: none;
    color: var(--muted);
    font-size: 13.5px;
  }

  .ab {
    flex: 1;
    height: 36px;
    display: inline-flex;
    align-items: center;
    gap: 8px;
    padding: 0 12px;
    border: 1px solid var(--field-line);
    border-radius: 999px;
    background: none;
    font-size: 13px;
    font-weight: 500;
    white-space: nowrap;
    cursor: pointer;
  }

  .ab:hover,
  .pt:hover,
  .hbtn:hover,
  .disc:hover {
    background: var(--hover);
  }

  .ab.g :global(svg) {
    color: var(--ok);
  }

  .ab.r :global(svg) {
    color: var(--err);
  }

  .pats {
    display: flex;
    gap: 6px;
    margin-bottom: 8px;
  }

  .pt {
    width: 46px;
    height: 40px;
    flex: none;
    display: flex;
    align-items: center;
    justify-content: center;
    padding: 0;
    border: 1px solid var(--field-line);
    border-radius: 999px;
    background: none;
    cursor: pointer;
  }

  .pt i {
    width: 24px;
    height: 15px;
    border-radius: 2px;
    box-shadow: inset 0 0 0 1px var(--line-strong);
  }

  .pt.off {
    flex: 1;
    width: auto;
    gap: 6px;
    font-size: 13px;
    font-weight: 500;
  }

  .pt.off :global(svg) {
    color: var(--err);
  }

  .pt.cur {
    border: 2px solid var(--accent);
  }

  .hbtn {
    margin-left: auto;
    width: 30px;
    height: 30px;
    display: inline-flex;
    align-items: center;
    justify-content: center;
    padding: 0;
    border: 1px solid var(--line-strong);
    border-radius: 50%;
    background: none;
    color: var(--muted);
    cursor: pointer;
  }

  .hbtn:disabled {
    opacity: 0.38;
    cursor: default;
  }

  .hbtn:disabled:hover {
    background: none;
  }

  /* The lock sits before Home and takes the push to the right. */
  .lockb + .hbtn {
    margin-left: 6px;
  }

  .lockb {
    position: relative;
  }

  .lockb.all {
    border-color: var(--accent-line);
    background: var(--accent-soft);
    color: var(--accent);
  }

  .lockb.some {
    border: 1.5px solid var(--accent);
    color: var(--accent);
  }

  .lockb.some::after {
    content: '';
    position: absolute;
    top: -2px;
    right: -2px;
    width: 9px;
    height: 9px;
    box-sizing: border-box;
    border: 2px solid var(--card);
    border-radius: 50%;
    background: var(--accent);
  }

  .xpad {
    display: grid;
    grid-template-columns: repeat(7, 34px);
    grid-template-rows: repeat(7, 34px);
    gap: 5px 3px;
    justify-content: center;
    margin: 6px 0 16px;
  }

  .xpad .lb {
    width: 34px;
    height: 34px;
  }

  .lr2 .lb {
    width: 36px;
    height: 36px;
  }

  .xpad .lb :global(button),
  .lr2 .lb :global(button) {
    border-radius: 50%;
    background: none;
  }

  .lr2 {
    display: flex;
    align-items: center;
    gap: 4px;
    height: 54px;
    border-top: 1px solid var(--line);
  }

  .lr2 .l {
    width: 46px;
    flex: none;
    color: var(--muted);
    font-size: 13.5px;
  }

  .lr2 .gp {
    flex: 1;
  }

  .disc {
    width: 100%;
    display: flex;
    align-items: center;
    gap: 8px;
    height: 40px;
    padding: 0 2px;
    border: 0;
    border-top: 1px solid var(--line);
    background: none;
    color: var(--muted);
    font-size: 13.5px;
    text-align: left;
    cursor: pointer;
  }

  /* The row has no radius of its own (a divider is its top border); only the
     keyboard ring is rounded. */
  .disc:focus-visible {
    border-radius: 8px;
  }

  .disc > :global(svg) {
    color: var(--accent);
  }

  .disc .cv {
    margin-left: auto;
    display: flex;
    color: var(--faint);
    transition: transform 0.15s;
  }

  .disc .cv.open {
    transform: rotate(90deg);
  }

  .setup {
    display: flex;
    flex-direction: column;
    gap: 10px;
    padding-top: 6px;
  }
</style>
