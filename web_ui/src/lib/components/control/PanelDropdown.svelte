<!--
  A choice item as a dropdown and its send button. For one selected projector it
  shows the option that projector has, or the one picked here for it; else this
  tab's own pick (state/commandPanel). Picking sends nothing, the button sends
  the option that is shown.
-->
<script lang="ts">
  import type { PanelItem } from '../../api/types';
  import { watchList } from '../../logic/listOpen';
  import type { PanelItemSupport } from '../../logic/panel';
  import { panelItemFace } from '../../logic/panelFace';
  import { commandPanel } from '../../state/commandPanel.svelte';
  import { control } from '../../state/control.svelte';
  import { panelPicks } from '../../state/panelPicks.svelte';
  import { panelValues } from '../../state/panelValues.svelte';
  import OptionRow from './OptionRow.svelte';

  let {
    item,
    support,
    projector,
    touch = false,
  }: {
    item: PanelItem;
    support: PanelItemSupport;
    /** The projector whose value shows; null shows this tab's own pick. */
    projector: string | null;
    touch?: boolean;
  } = $props();

  const now = $derived(
    projector === null
      ? null
      : {
          projector,
          value: panelValues.value(item.id),
          wait: panelValues.wait(item.id),
          pick: panelPicks.pick(projector, item.id),
        },
  );
  /**
   * [now] from when the list opened or the row was pressed, until that ends:
   * the list, and what a press on the send button sends, stay as they were seen.
   */
  let seen = $state.raw<typeof now>(null);
  let listed = false;
  let pressed = false;

  const shows = $derived(seen !== null && seen.projector === projector ? seen : now);
  const face = $derived(shows && panelItemFace(item, shows.value, shows.pick, shows.wait));
  const dead = $derived(support.deadOptions);
  const shown = $derived(
    face === null ? commandPanel.picked(item, dead) : ((face.shown ?? '') as string),
  );
  /** What the projector has while the item does not offer it: shown, and never sent. */
  const notOffered = $derived(item.hiddenOptions?.find((o) => o.id === shown));
  const listedOptions = $derived([
    ...(notOffered ? [notOffered] : []),
    // An option no selected projector takes is left out, the shown one aside.
    ...item.options.filter((o) => o.id === shown || !dead.has(o.id)),
  ]);

  function keep() {
    if (seen === null || seen.projector !== projector) seen = now;
  }

  function letGo() {
    if (!listed && !pressed) seen = null;
  }

  function onList(open: boolean) {
    listed = open;
    if (open) keep();
    else letGo();
  }

  function onpointerdown(e: PointerEvent) {
    // The release of a press that opens the list may never come.
    if (e.target instanceof HTMLSelectElement) return;
    pressed = true;
    keep();
  }

  function onrelease() {
    if (!pressed) return;
    pressed = false;
    // The click of this press comes after its release.
    setTimeout(letGo);
  }

  function pick(option: string) {
    seen = null;
    if (projector !== null) panelPicks.set(projector, item.id, option);
    commandPanel.setPick(item, option);
  }

  function send(option: string) {
    // Nothing shows while the first answer is awaited, nor once the app is away.
    if (option === '') {
      if (control.away) control.notifyUnreached();
      return;
    }
    control.requestPanel(item, option, () => panelPicks.hold(projector, item.id, option));
  }
</script>

<svelte:window onpointerup={onrelease} onpointercancel={onrelease} />

<!-- A disabled fieldset turns off the list and the send button together. -->
<fieldset disabled={support.disabled} {onpointerdown} {@attach (node) => watchList(node, onList)}>
  <OptionRow
    panel
    label={item.label}
    showLabel
    {face}
    options={listedOptions.map((o) => ({ code: o.id, label: o.label }))}
    disabled={notOffered !== undefined || dead.has(shown) || (face !== null && !face.sendLooksOn)}
    action={item.sendLabel ?? 'Set'}
    {touch}
    bind:value={() => shown, pick}
    onset={send}
  />
</fieldset>

<style>
  /* Only a way to turn a dropdown off; it draws nothing of its own. */
  fieldset {
    min-width: 0;
    margin: 0;
    padding: 0;
    border: 0;
  }

  /* The dropdown's caption and field dim with its send button. */
  fieldset:disabled :global(.cap) {
    color: var(--disabled);
  }

  fieldset:disabled :global(.field) {
    opacity: 0.45;
  }

  /* Once: a browser dims a switched-off list by itself too. */
  fieldset:disabled :global(select) {
    opacity: 1;
  }
</style>
