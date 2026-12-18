<template>
  <div ref="frame" class="sv-frame" :class="{ 'is-fullscreen': isFullscreen, 'is-maximized': isMaximized }">
    <div class="sv-toolbar">
      <span class="sv-title">
        <span class="mono">{{ pdbId }}</span> · chain <span class="mono">{{ chainId }}</span>
      </span>
      <span class="sv-actions">
        <button
          type="button"
          class="sv-btn"
          :disabled="status === 'loading'"
          @click="toggleContext"
        >
          {{ showContext ? 'Show chain only' : 'Show ribosome context' }}
        </button>
        <button type="button" class="sv-btn" @click="toggleFullscreen">
          {{ isFullscreen || isMaximized ? 'Exit full screen' : 'Full screen' }}
        </button>
      </span>
    </div>
    <div class="sv-stage">
      <div ref="canvas" class="sv-canvas"></div>
      <div v-if="status === 'loading'" class="sv-overlay">
        {{ showContext ? 'Loading ribosome…' : 'Loading chain…' }}
      </div>
      <div v-else-if="status === 'error'" class="sv-overlay sv-error">
        <div>{{ errorMsg }}</div>
        <button type="button" class="sv-btn" @click="reload()">Try again</button>
      </div>
    </div>
  </div>
</template>

<script>
// pdbe-molstar is vendored under static/vendor/pdbe-molstar and loaded on
// first use only, so its 6 MB bundle never slows the initial page load.
let molstarLoad = null;

function loadMolstar() {
  if (window.PDBeMolstarPlugin) return Promise.resolve(window.PDBeMolstarPlugin);
  if (molstarLoad) return molstarLoad;
  molstarLoad = new Promise((resolve, reject) => {
    if (window.MOLSTAR_CSS && !document.querySelector('link[data-molstar]')) {
      const link = document.createElement('link');
      link.rel = 'stylesheet';
      link.href = window.MOLSTAR_CSS;
      link.setAttribute('data-molstar', '');
      document.head.appendChild(link);
    }
    const script = document.createElement('script');
    script.src = window.MOLSTAR_JS;
    script.async = true;
    script.onload = () => (window.PDBeMolstarPlugin
      ? resolve(window.PDBeMolstarPlugin)
      : reject(new Error('3D viewer library did not initialise')));
    script.onerror = () => reject(new Error('Could not load the 3D viewer library'));
    document.head.appendChild(script);
  }).catch((e) => {
    molstarLoad = null;
    throw e;
  });
  return molstarLoad;
}

const HIGHLIGHT_COLOR = '#6b4fb7';
// PDBe's ModelServer sometimes answers the first request for an entry with a
// 503 while it warms up, then succeeds; retry a couple of times before
// showing an error.
const MAX_LOAD_RETRIES = 2;
const RETRY_DELAY_MS = 1500;
const BACKGROUND_CHAIN_COLOR = '#e4e1ec';

// Chain-only view: PDBe's ModelServer returns just the requested author chain
// (~100-200 KB) instead of the full ribosome (~10 MB).
function chainOnlyUrl(pdbId, chainId) {
  return `https://www.ebi.ac.uk/pdbe/model-server/v1/${encodeURIComponent(pdbId)}/atoms`
    + `?auth_asym_id=${encodeURIComponent(chainId)}&encoding=bcif`;
}

export default {
  name: 'StructureViewer',
  props: {
    pdbId: { type: String, required: true },
    chainId: { type: String, required: true },
  },
  data() {
    return {
      status: 'loading',   // 'loading' | 'ready' | 'error'
      errorMsg: '',
      isFullscreen: false,
      // Fallback when the browser refuses the Fullscreen API (e.g. embedded
      // webviews): the frame is pinned over the whole window with CSS.
      isMaximized: false,
      // Default is the chain by itself; the full ribosome is opt-in.
      showContext: false,
    };
  },
  watch: {
    pdbId() {
      this.reload();
    },
    chainId() {
      // In context mode the whole entry is already loaded, so a new chain of
      // the same entry only needs re-highlighting.
      if (this.showContext && this.loadedPdbId === this.pdbId) {
        if (this.status === 'ready') this.highlightChain();
      } else {
        this.reload();
      }
    },
  },
  mounted() {
    document.addEventListener('fullscreenchange', this.onFullscreenChange);
    document.addEventListener('webkitfullscreenchange', this.onFullscreenChange);
    document.addEventListener('keydown', this.onKeydown);
    this.init();
  },
  beforeDestroy() {
    this.destroyed = true;
    document.removeEventListener('fullscreenchange', this.onFullscreenChange);
    document.removeEventListener('webkitfullscreenchange', this.onFullscreenChange);
    document.removeEventListener('keydown', this.onKeydown);
    if (this.isFullscreen) this.exitFullscreen();
    clearTimeout(this.retryTimer);
    if (this.loadSub) this.loadSub.unsubscribe();
    if (this.viewer && this.viewer.plugin) {
      try {
        this.viewer.plugin.dispose();
      } catch (e) {
        console.warn('StructureViewer: dispose failed', e);
      }
    }
    this.viewer = null;
  },
  methods: {
    async init() {
      let Plugin;
      try {
        Plugin = await loadMolstar();
      } catch (e) {
        this.fail(e.message);
        return;
      }
      if (this.destroyed) return;
      this.viewer = new Plugin();
      this.loadSub = this.viewer.events.loadComplete.subscribe((ok) => {
        if (this.destroyed) return;
        if (ok) {
          this.highlightChain();
        } else if (this.retries < MAX_LOAD_RETRIES) {
          this.retries += 1;
          console.warn(`StructureViewer: load failed, retry ${this.retries}/${MAX_LOAD_RETRIES}`);
          this.retryTimer = setTimeout(() => {
            if (!this.destroyed) this.reload({ isRetry: true });
          }, RETRY_DELAY_MS * this.retries);
        } else {
          this.fail(this.showContext
            ? `Could not load structure ${this.pdbId}`
            : `Could not load chain ${this.chainId} of ${this.pdbId}`);
        }
      });
      try {
        this.retries = 0;
        this.loadedPdbId = this.pdbId;
        await this.viewer.render(this.$refs.canvas, this.viewerOptions());
      } catch (e) {
        this.fail(`Could not start the 3D viewer: ${e.message || e}`);
      }
    },
    // visual.update() replaces every option (it does not merge with the
    // previous ones), so the full option set is rebuilt for each load.
    viewerOptions() {
      const pdb = this.pdbId.toLowerCase();
      const opts = {
        moleculeId: pdb,
        hideControls: true,
        sequencePanel: false,
        hideCanvasControls: ['expand', 'controlToggle', 'controlInfo', 'selection', 'animation', 'trajectory'],
        bgColor: { r: 255, g: 255, b: 255 },
        visualStyle: 'cartoon',
      };
      if (!this.showContext) {
        opts.customData = { url: chainOnlyUrl(pdb, this.chainId), format: 'cif', binary: true };
      }
      return opts;
    },
    reload({ isRetry = false } = {}) {
      if (!this.viewer) return;
      clearTimeout(this.retryTimer);
      if (!isRetry) this.retries = 0;
      this.status = 'loading';
      this.loadedPdbId = this.pdbId;
      this.viewer.visual.update(this.viewerOptions(), true);
    },
    toggleContext() {
      this.showContext = !this.showContext;
      this.reload();
    },
    async highlightChain() {
      try {
        await this.viewer.visual.select({
          data: [{ auth_asym_id: this.chainId, color: HIGHLIGHT_COLOR, focus: true }],
          nonSelectedColor: BACKGROUND_CHAIN_COLOR,
        });
        if (!this.destroyed) this.status = 'ready';
      } catch (e) {
        this.fail(`Could not highlight chain ${this.chainId}: ${e.message || e}`);
      }
    },
    fail(msg) {
      console.error('StructureViewer:', msg);
      this.status = 'error';
      this.errorMsg = msg;
    },
    toggleFullscreen() {
      if (this.isFullscreen) {
        this.exitFullscreen();
        return;
      }
      if (this.isMaximized) {
        this.setMaximized(false);
        return;
      }
      const el = this.$refs.frame;
      const req = el.requestFullscreen || el.webkitRequestFullscreen;
      if (!req) {
        this.setMaximized(true);
        return;
      }
      try {
        const result = req.call(el);
        if (result && typeof result.catch === 'function') {
          result.catch(() => this.setMaximized(true));
        }
      } catch (e) {
        this.setMaximized(true);
      }
    },
    setMaximized(on) {
      this.isMaximized = on;
      this.resizeCanvas();
    },
    onKeydown(e) {
      if (e.key === 'Escape' && this.isMaximized) this.setMaximized(false);
    },
    resizeCanvas() {
      this.$nextTick(() => {
        const canvas3d = this.viewer && this.viewer.plugin && this.viewer.plugin.canvas3d;
        if (canvas3d) canvas3d.handleResize();
      });
    },
    exitFullscreen() {
      const exit = document.exitFullscreen || document.webkitExitFullscreen;
      if (exit && (document.fullscreenElement || document.webkitFullscreenElement)) exit.call(document);
    },
    onFullscreenChange() {
      const fsEl = document.fullscreenElement || document.webkitFullscreenElement;
      this.isFullscreen = fsEl === this.$refs.frame;
      this.resizeCanvas();
    },
  },
};
</script>

<style scoped>
.sv-frame {
  display: flex;
  flex-direction: column;
  border: 1px solid var(--line-strong, #e2dcef);
  border-radius: 8px;
  background: #ffffff;
  overflow: hidden;
}
.sv-frame.is-fullscreen {
  border: none;
  border-radius: 0;
  width: 100vw;
  height: 100vh;
}
.sv-toolbar {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 12px;
  padding: 8px 12px;
  border-bottom: 1px solid var(--line, #efedf7);
  background: var(--purple-tint, #f5f1fc);
  font-size: 12.5px;
  color: var(--ink-subtle, #6b647f);
}
.sv-title .mono {
  font-family: var(--font-mono, ui-monospace, monospace);
  color: var(--ink, #1f1b2e);
}
.sv-btn {
  font: inherit;
  font-size: 12px;
  padding: 4px 12px;
  border: 1px solid var(--purple, #b8a7e8);
  border-radius: 999px;
  background: #ffffff;
  color: var(--purple-ink, #6b4fb7);
  cursor: pointer;
}
.sv-btn:hover { background: var(--purple-tint, #f5f1fc); }
.sv-btn:disabled { opacity: 0.5; cursor: default; }
.sv-actions {
  display: flex;
  flex-wrap: wrap;
  gap: 6px;
  justify-content: flex-end;
}
.sv-stage {
  position: relative;
  height: 460px;
}
.sv-frame.is-maximized {
  position: fixed;
  inset: 0;
  z-index: 1000;
  border: none;
  border-radius: 0;
}
.is-fullscreen .sv-stage,
.is-maximized .sv-stage {
  flex: 1;
  height: auto;
}
.sv-canvas {
  position: absolute;
  inset: 0;
}
.sv-overlay {
  position: absolute;
  inset: 0;
  display: flex;
  align-items: center;
  justify-content: center;
  background: rgba(255, 255, 255, 0.85);
  font-size: 13px;
  font-style: italic;
  color: var(--ink-subtle, #6b647f);
  z-index: 5;
}
.sv-error {
  flex-direction: column;
  gap: 10px;
  font-style: normal;
  color: #8a3a3a;
  padding: 0 24px;
  text-align: center;
}
</style>
