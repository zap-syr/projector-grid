<script lang="ts">
  import { ACTIVATION_KEYS, PressGuard } from '../../logic/pressGuard';
  import { control } from '../../state/control.svelte';
  import Icon from '../Icon.svelte';

  const p = $derived(control.pending);
  let confirmButton = $state<HTMLButtonElement>();
  let cancelButton = $state<HTMLButtonElement>();
  const guard = new PressGuard();
  /**
   * The key that closed the dialog (Escape, or Enter / Space on a dialog button) while it is
   * still down: its repeats must not reach the page behind, wherever the focus went.
   */
  let consumedKey: string | null = null;
  /** What opened the dialog: a pointer press leaves no focus ring on the button that takes the focus. */
  let lastInput: 'pointer' | 'key' = 'key';

  $effect(() => () => guard.dispose());

  $effect(() => {
    if (!confirmButton) return;
    // Whoever had the focus gets it back when the dialog goes, however it closes.
    const opener = document.activeElement;
    guard.open(performance.now());
    if (lastInput === 'pointer') confirmButton.focus({ focusVisible: false } as FocusOptions);
    else confirmButton.focus();
    return () => {
      if (opener instanceof HTMLElement && opener.isConnected) opener.focus();
    };
  });

  // A scrolling address list shows by a soft fade at its edges that more is out of sight. The
  // fades are overlays, not a mask on the list, so a classic scrollbar keeps its full contrast.
  let ips = $state<HTMLElement>();
  let fadeTop = $state(false);
  let fadeBottom = $state(false);
  /** Width of the list's own scrollbar (0 for overlay ones): the fades stop short of it. */
  let scrollbar = $state(0);
  const measure = () => {
    if (!ips) return;
    scrollbar = ips.offsetWidth - ips.clientWidth;
    fadeTop = ips.scrollTop > 0;
    fadeBottom = ips.scrollTop + ips.clientHeight < ips.scrollHeight - 1;
  };
  $effect(() => {
    if (ips) measure();
  });

  // The dialog is modal: Tab cycles between its two buttons and never reaches the page behind.
  const trapTab = (e: KeyboardEvent) => {
    if (!cancelButton || !confirmButton) return;
    e.preventDefault();
    const [first, last] = [cancelButton, confirmButton];
    const active = document.activeElement;
    if (e.shiftKey) (active === last ? first : last).focus();
    else (active === first ? last : first).focus();
  };

  // A press that is not on a button must not pull the focus off the dialog.
  const keepFocus = (e: MouseEvent) => {
    if (!(e.target as Element).closest('button')) e.preventDefault();
  };

  const press = (e: MouseEvent, run: () => void) => {
    if (!guard.blocks(e.detail, performance.now())) run();
  };
</script>

<!-- Capture phase: this Esc is handled before anything behind the dialog sees it. -->
<svelte:window
  onkeydowncapture={(e) => {
    guard.keydown(e.code);
    lastInput = 'key';
    if (!p) {
      // Its repeats are marked handled, so they press nothing the focus returned to.
      if (consumedKey === e.code) e.preventDefault();
      return;
    }
    if (e.key === 'Tab') trapTab(e);
    if (e.key === 'Escape') {
      // Marked handled, so the sheet and the toolbar leave this Esc alone.
      consumedKey = e.code;
      e.preventDefault();
      control.cancel();
    } else if (
      ACTIVATION_KEYS.has(e.code) &&
      (document.activeElement === cancelButton || document.activeElement === confirmButton)
    ) {
      // The browser answers the dialog with this key: not stopped, but its repeats are.
      consumedKey = e.code;
    }
  }}
  onpointerdowncapture={() => (lastInput = 'pointer')}
  onresize={measure}
  onblur={() => (consumedKey = null)}
  onkeyupcapture={(e) => {
    guard.keyup(e.code);
    if (e.code === consumedKey) consumedKey = null;
  }}
/>

{#if p}
  <!-- svelte-ignore a11y_no_static_element_interactions -->
  <div class="overlay" onmousedown={keepFocus}>
    <div class="dialog" role="alertdialog" aria-modal="true" aria-labelledby="confirm-title">
      <!-- The app's ConfirmDialog: round mark, the question as the title, no title bar. -->
      <div class="top">
        <span class="ic" class:danger={p.confirmation.danger}>
          <Icon name={p.confirmation.danger ? 'error' : 'check'} size={20} />
        </span>
        <div class="txt">
          <h4 id="confirm-title">{p.confirmation.question}</h4>
          {#if p.projector}<p class="mono">{p.projector}</p>{/if}
          {#if p.confirmation.warning}<p>{p.confirmation.warning}</p>{/if}
        </div>
      </div>
      {#if p.confirmation.hidden.length > 0}
        {@const n = p.confirmation.hidden.length}
        <div class="hidden">
          {#if p.projector}
            <!-- The mono line above already names the one projector: its address is not repeated. -->
            <span>It is hidden by a search or filter.</span>
          {:else}
            <span>{n === 1 ? '1 of them is' : `${n} of them are`} hidden by the filter</span>
            <div class="ipsbox">
              <span class="ips" bind:this={ips} onscroll={measure}
                >{p.confirmation.hidden.join(', ')}</span
              >
              {#if fadeTop}<span class="fade fade-top" style:right="{scrollbar}px"></span>{/if}
              {#if fadeBottom}<span class="fade fade-bottom" style:right="{scrollbar}px"
                ></span>{/if}
            </div>
          {/if}
        </div>
      {/if}
      <div class="row">
        <button
          class="btn text"
          bind:this={cancelButton}
          onclick={(e) => press(e, () => control.cancel())}>Cancel</button
        >
        <button
          class="btn primary"
          class:danger={p.confirmation.danger}
          bind:this={confirmButton}
          onclick={(e) => press(e, () => control.confirm())}>{p.confirmation.confirmLabel}</button
        >
      </div>
    </div>
  </div>
{/if}

<style>
  .overlay {
    position: fixed;
    inset: 0;
    z-index: 45;
    display: flex;
    align-items: center;
    justify-content: center;
    padding: 16px;
    background: var(--scrim);
  }

  .dialog {
    width: 100%;
    max-width: 440px;
    /* Never taller than the screen: the title and the buttons stay, the address list scrolls. */
    max-height: calc(100dvh - 32px);
    display: flex;
    flex-direction: column;
    gap: 14px;
    padding: 22px 22px 16px;
    background: var(--bar);
    border: 1px solid var(--line-strong);
    border-radius: 20px;
    box-shadow: var(--sh-3);
  }

  .top {
    display: flex;
    align-items: flex-start;
    gap: 14px;
  }

  .ic {
    width: 40px;
    height: 40px;
    flex: none;
    display: flex;
    align-items: center;
    justify-content: center;
    border-radius: 50%;
    background: var(--pc);
    color: var(--on-pc);
  }

  .ic.danger {
    background: var(--err-soft);
    color: var(--err);
  }

  .txt {
    display: flex;
    flex-direction: column;
    gap: 3px;
    min-width: 0;
    padding-top: 2px;
  }

  h4 {
    margin: 0;
    font-size: 18px;
    font-weight: 600;
    line-height: 1.3;
  }

  p {
    margin: 0;
    color: var(--muted);
    font-size: 12.5px;
  }

  p.mono {
    font-family: var(--mono);
    font-size: 12px;
    letter-spacing: 0;
    /* A long model and address have no break points: wrap inside a narrow dialog. */
    overflow-wrap: anywhere;
  }

  .row {
    display: flex;
    justify-content: flex-end;
    gap: 8px;
    margin-top: 4px;
  }

  .btn {
    height: 40px;
    padding: 0 20px;
    border: 0;
    border-radius: 999px;
    font-size: 14px;
    font-weight: 600;
    cursor: pointer;
  }

  .btn.text {
    background: none;
    color: var(--accent);
  }

  .btn.text:hover {
    background: var(--accent-soft);
  }

  .btn.primary {
    background: var(--accent);
    color: var(--on-accent);
  }

  /* Destructive: filled in the error colour, as the app's confirm. */
  .btn.primary.danger {
    background: var(--err);
    color: var(--on-err);
  }

  .hidden {
    min-height: 0;
    display: flex;
    flex-direction: column;
    gap: 4px;
    padding: 10px 12px;
    border: 1px solid var(--line);
    border-radius: 12px;
    background: var(--surface-2);
    color: var(--muted);
    font-size: 12.5px;
  }

  .ips {
    color: var(--text);
    font-family: var(--mono);
    letter-spacing: 0;
    font-size: 12px;
    word-break: break-word;
    min-height: 0;
    overflow-y: auto;
    scrollbar-width: thin;
  }

  .ipsbox {
    position: relative;
    min-height: 0;
    display: flex;
    flex-direction: column;
  }

  .fade {
    position: absolute;
    left: 0;
    height: 24px;
    pointer-events: none;
  }

  .fade-top {
    top: 0;
    background: linear-gradient(to bottom, var(--surface-2), transparent);
  }

  .fade-bottom {
    bottom: 0;
    background: linear-gradient(to top, var(--surface-2), transparent);
  }
</style>
