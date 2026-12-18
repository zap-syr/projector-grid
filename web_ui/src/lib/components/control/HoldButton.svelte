<!--
  Lens step button: fires once on press, then repeats while held. The server
  drops a step while the previous one is still running on that projector.
  [onstep] answers whether the step went out: when it didn't (a confirm dialog
  took over, or one is open) the repeat stops, so a hold that began before the
  answer doesn't burst afterwards; a new press repeats as usual.
-->
<script lang="ts">
  import type { Snippet } from 'svelte';

  let {
    label,
    disabled = false,
    onstep,
    children,
  }: { label: string; disabled?: boolean; onstep: () => boolean; children: Snippet } = $props();

  const REPEAT_MS = 250;
  let timer: ReturnType<typeof setInterval> | undefined;
  let held = $state(false);

  function start(e: PointerEvent) {
    if (disabled || e.button !== 0) return;
    (e.currentTarget as HTMLElement).setPointerCapture(e.pointerId);
    held = true;
    if (onstep()) timer = setInterval(repeat, REPEAT_MS);
    else stop();
  }

  function repeat() {
    if (!onstep()) stop();
  }

  function stop() {
    held = false;
    clearInterval(timer);
    timer = undefined;
  }

  $effect(() => stop);
</script>

<button
  type="button"
  class:hold={held}
  aria-label={label}
  title={label}
  {disabled}
  onpointerdown={start}
  onmousedown={(e) => e.preventDefault()}
  onpointerup={stop}
  onpointercancel={stop}
  onlostpointercapture={stop}
  onkeydown={(e) => {
    if ((e.key === 'Enter' || e.key === ' ') && !e.repeat) onstep();
  }}
>
  {@render children()}
</button>

<style>
  button {
    display: flex;
    align-items: center;
    justify-content: center;
    border: 1px solid var(--line-strong);
    border-radius: 999px;
    background: var(--surface);
    color: var(--text);
    cursor: pointer;
    user-select: none;
    touch-action: none;
    width: 100%;
    height: 100%;
    font-size: 17px;
  }

  button:hover {
    background: var(--hover);
  }

  button.hold {
    background: var(--accent-soft);
    border-color: var(--accent);
    color: var(--accent);
  }

  button:disabled {
    opacity: 0.45;
    cursor: default;
  }
</style>
