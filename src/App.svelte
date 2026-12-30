<script>
  import { appState } from './lib/stores.js';
  import ModelLoader from './lib/ModelLoader.svelte';
  import Transcriber from './lib/Transcriber.svelte';
  import ErrorBanner from './lib/ErrorBanner.svelte';
  import PasteTester from './lib/PasteTester.svelte';
  import ModelPicker from './lib/ModelPicker.svelte';
  import HotkeySettings from './lib/HotkeySettings.svelte';
  import Preferences from './lib/Preferences.svelte';
</script>

<main>
  <header>
    <h1>🎙️ Local Whisper</h1>
    <p class="subtitle">Local speech-to-text. Nothing leaves your machine.</p>
  </header>

  <ErrorBanner />

  {#if $appState === 'loading-model'}
    <ModelLoader />
  {:else}
    <div class="stack">
      <ModelPicker />
      <HotkeySettings />
      <Preferences />
      <Transcriber />
      <PasteTester />
    </div>
  {/if}
</main>

<style>
  main {
    max-width: 720px;
    margin: 0 auto;
    padding: 2rem 1.5rem 3rem;
  }
  .stack {
    display: flex;
    flex-direction: column;
    gap: 1rem;
  }
  header {
    margin-bottom: 1.5rem;
  }
  h1 {
    font-size: 1.5rem;
    font-weight: 600;
    margin: 0 0 0.25rem;
  }
  .subtitle {
    color: var(--text-dim);
    font-size: 0.875rem;
    margin: 0;
  }
</style>
