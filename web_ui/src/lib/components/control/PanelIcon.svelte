<!--
  A card's icon: the app's Material outlined glyph for the stored key, drawn
  filled (see panelIconPaths.ts). A key this version does not know reads as
  `tune`, as in the app.
-->
<script lang="ts">
  import { panelIconPath } from '../../logic/panelIconPaths';

  let { name, size = 18 }: { name: string; size?: number } = $props();
</script>

<svg
  width={size}
  height={size}
  viewBox="0 0 24 24"
  fill="currentColor"
  aria-hidden="true"
  data-icon={name}
>
  <path d={panelIconPath(name)} />
</svg>
