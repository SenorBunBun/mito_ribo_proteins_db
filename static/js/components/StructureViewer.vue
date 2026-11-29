<template>
  <div ref="frame" class="sv-frame" :class="{ 'is-fullscreen': isFullscreen, 'is-maximized': isMaximized }">
    <div class="sv-toolbar">
      <span class="sv-title">
        <span class="mono">{{ pdbId }}</span> · chain <span class="mono">{{ chainId }}</span>
      </span>
      <button type="button" class="sv-btn" @click="toggleFullscreen">
        {{ isFullscreen || isMaximized ? 'Exit full screen' : 'Full screen' }}
      </button>
    </div>
    <div class="sv-stage">
      <div ref="canvas" class="sv-canvas"></div>
      <div v-if="status === 'loading'" class="sv-overlay">Loading structure…</div>
      <div v-else-if="status === 'error'" class="sv-overlay sv-error">{{ errorMsg }}</div>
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
const BACKGROUND_CHAIN_COLOR = '#e4e1ec';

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
    };
  },
  watch: {
    pdbId() {
      if (!this.viewer) return;
      this.status = 'loading';
      this.viewer.visual.update({ moleculeId: this.pdbId.toLowerCase() }, true);
    },
    chainId() {
      if (this.status === 'ready') this.highlightChain();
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
        if (ok) this.highlightChain();
        else this.fail(`Could not load structure ${this.pdbId}`);
      });
      try {
        await this.viewer.render(this.$refs.canvas, {
          moleculeId: this.pdbId.toLowerCase(),
          hideControls: true,
          sequencePanel: false,
          hideCanvasControls: ['expand', 'controlToggle', 'controlInfo', 'selection', 'animation', 'trajectory'],
          bgColor: { r: 255, g: 255, b: 255 },
          visualStyle: 'cartoon',
        });
      } catch (e) {
        this.fail(`Could not start the 3D viewer: ${e.message || e}`);
      }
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
  font-style: normal;
  color: #8a3a3a;
  padding: 0 24px;
  text-align: center;
}
</style>
