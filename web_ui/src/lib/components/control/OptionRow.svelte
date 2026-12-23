<!--
  A dropdown + Set, like the control bar's _DropdownRow (input, lens
  calibration, test pattern); [showLabel] puts the label above, as the app
  does. The list itself is the system's; with [swatch] the closed field shows
  the chosen pattern's thumbnail beside its name.
-->
<script lang="ts">
  import { noRepeat } from '../../logic/panel';
  import { type PanelFace, spoken } from '../../logic/panelFace';
  import Icon from '../Icon.svelte';
  import PanelLabel from './PanelLabel.svelte';

  let {
    label,
    showLabel = false,
    options,
    disabled = false,
    action = 'Set',
    swatch,
    touch = false,
    panel = false,
    face = null,
    value = $bindable(options[0]?.code ?? ''),
    onset,
  }: {
    label: string;
    showLabel?: boolean;
    options: readonly { code: string; label: string }[];
    disabled?: boolean;
    /** The send button's word (*Set*, *Show*). */
    action?: string;
    /** A test pattern's thumbnail colour for the closed field. */
    swatch?: (code: string) => string | null;
    /** 44 px for a finger. */
    touch?: boolean;
    /**
     * A command panel item: the send button is one width whatever its word, so
     * the dropdowns of a card line up, and the label is the panel's caption.
     */
    panel?: boolean;
    /** With [panel]: how the shown option stands with the selected projector. */
    face?: PanelFace | null;
    /**
     * The chosen option; bind it to keep the choice outside, else the row
     * remembers it. An empty one shows `Select option`.
     */
    value?: string;
    onset: (code: string) => void;
  } = $props();
</script>

<label class="wrap" class:touch class:panel>
  {#if panel}
    <PanelLabel name={label} {face} />
  {:else if showLabel}
    <span class="cap">{label}</span>
  {/if}
  <span class="row">
    <span class="field" class:sw={swatch !== undefined}>
      {#if swatch}
        <i style:background={swatch(value) ?? 'var(--soft)'}></i>
      {/if}
      <select
        class:none={panel && value === ''}
        aria-label={spoken(label, face?.words ?? '')}
        bind:value
      >
        {#if panel && value === ''}
          <option value="" disabled hidden>Select option</option>
        {/if}
        {#each options as o (o.code)}
          <option value={o.code}>{o.label}</option>
        {/each}
      </select>
      <span class="chev"><Icon name="chevron" size={touch ? 18 : 16} /></span>
    </span>
    <button class="btn" {disabled} onkeydown={noRepeat} onclick={() => onset(value)}
      >{action}</button
    >
  </span>
</label>

<style>
  .wrap {
    display: flex;
    flex-direction: column;
    gap: 4px;
  }

  .cap {
    font-size: 12px;
    font-weight: 550;
    color: var(--muted);
  }

  .row {
    display: grid;
    grid-template-columns: 1fr auto;
    gap: 8px;
  }

  .field {
    position: relative;
    display: flex;
    min-width: 0;
  }

  /* The chosen pattern's thumbnail over the closed field, before its name. */
  .field i {
    position: absolute;
    top: 50%;
    left: 14px;
    width: 22px;
    height: 14px;
    border-radius: 2px;
    box-shadow: inset 0 0 0 1px var(--line-strong);
    transform: translateY(-50%);
    pointer-events: none;
  }

  /* The app's control bar: 36 px, the send button tonal so it stands out. */
  /* Our own chevron: iOS Safari ignores a native select's padding, which put
     the thumbnail over the pattern's name. */
  select {
    appearance: none;
    flex: 1;
    height: 36px;
    min-width: 0;
    padding: 0 34px 0 14px;
    border-radius: 999px;
    border: 1px solid var(--field-line);
    background: var(--field);
    color: var(--text);
    font: inherit;
    font-size: 13.5px;
  }

  /* A field shows keyboard focus as its own 2 px border, not the page's ring. */
  select:focus-visible {
    outline: none;
    border-color: var(--accent);
    box-shadow: inset 0 0 0 1px var(--accent);
  }

  .sw select {
    padding-left: 44px;
  }

  .chev {
    position: absolute;
    top: 50%;
    right: 10px;
    display: flex;
    color: var(--muted);
    transform: translateY(-50%);
    pointer-events: none;
  }

  .btn {
    height: 36px;
    padding: 0 16px;
    border-radius: 999px;
    border: 0;
    background: var(--pc);
    color: var(--on-pc);
    font-size: 13px;
    font-weight: 600;
    cursor: pointer;
  }

  .btn:hover {
    background: color-mix(in srgb, var(--on-pc) 10%, var(--pc));
  }

  .btn:disabled {
    opacity: 0.45;
    cursor: default;
  }

  .touch select,
  .touch .btn {
    height: 44px;
  }

  .touch select {
    font-size: 15px;
  }

  .touch .btn {
    padding: 0 18px;
    font-size: 14px;
  }

  .panel {
    gap: 6px;
  }

  /* The empty field's hint; its list keeps the text colour. */
  select.none {
    color: var(--faint);
  }

  .none option {
    color: var(--text);
  }

  .panel .btn,
  .panel.touch .btn {
    width: 64px;
    padding: 0;
  }
</style>
