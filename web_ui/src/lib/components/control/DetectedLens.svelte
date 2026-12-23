<!--
  The lens the one selected projector has detected, in Lens setup; a minus sign
  while it is not known, and with none or several selected. An app that does not
  read it (an older one) has no such row.
-->
<script lang="ts">
  import { panelValues } from '../../state/panelValues.svelte';

  const lens = $derived(panelValues.lens ?? '-');

  $effect(() => panelValues.show({ items: [], lens: true }));
</script>

{#if panelValues.offered}
  <p class="det">
    <span>Detected lens</span>
    <b title={lens}>{lens}</b>
  </p>
{/if}

<style>
  .det {
    height: 24px;
    margin: 0;
    display: flex;
    align-items: center;
    gap: 12px;
    white-space: nowrap;
  }

  /* As the caption of the calibration below it. */
  span {
    color: var(--muted);
    font-size: 12px;
    font-weight: 550;
  }

  b {
    flex: 1;
    min-width: 0;
    overflow: hidden;
    font-size: 13.5px;
    font-weight: 500;
    text-align: right;
    text-overflow: ellipsis;
  }
</style>
