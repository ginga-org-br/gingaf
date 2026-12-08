declare const __FLUTTER_ENGINE_REVISION__: string;

export const ENGINE_REVISION: string =
  typeof __FLUTTER_ENGINE_REVISION__ !== 'undefined'
    ? __FLUTTER_ENGINE_REVISION__
    : '';

export type GingaControlsMode = 'full' | 'playOnly' | 'none';

export interface GingaMountOptions {
  app?: string;
  src?: string;
  config?: string | Record<string, unknown>;
  playground?: boolean;
  controls?: GingaControlsMode;
  playerUrl?: string;
  runtimeBase?: string;
  canvasKitBaseUrl?: string;
  width?: string;
  height?: string;
}

export interface GingaMountResult {
  mode: 'direct' | 'iframe';
  container: HTMLElement;
  runtimeBase?: string;
  iframe?: HTMLIFrameElement;
}

export interface EmbedOptions extends GingaMountOptions {
  container: string | HTMLElement;
}

interface FlutterLoader {
  load(options?: {
    serviceWorkerSettings?: unknown;
    onEntrypointLoaded?: (initializer: unknown) => Promise<void> | void;
    nonce?: string;
    config?: {
      entrypointBaseUrl?: string;
      assetBase?: string;
      canvasKitBaseUrl?: string;
      hostElement?: HTMLElement;
    };
  }): Promise<void>;
}

interface FlutterWindow extends Window {
  GingaConfig?: string | Record<string, unknown>;
  _flutter?: {
    buildConfig?: {
      engineRevision: string;
      builds: Array<{
        compileTarget: string;
        renderer: string;
        mainJsPath: string;
      }>;
    };
    loader?: FlutterLoader;
  };
  __gingafUnmuteInstalled?: boolean;
  __gingafStyleInstalled?: boolean;
}

const CAPTURED_SCRIPT_ELEMENT: HTMLScriptElement | null =
  typeof document !== 'undefined'
    ? (document.currentScript as HTMLScriptElement | null)
    : null;

const CAPTURED_SCRIPT_URL: string | undefined = (() => {
  if (CAPTURED_SCRIPT_ELEMENT?.src) {
    return CAPTURED_SCRIPT_ELEMENT.src;
  }
  try {
    if (typeof import.meta !== 'undefined' && import.meta.url) {
      return import.meta.url;
    }
  } catch (_) {}
  return undefined;
})();

export function parseBooleanAttr(raw: string | null | undefined): boolean | undefined {
  if (raw === null || raw === undefined) return undefined;
  const normalized = raw.trim().toLowerCase();
  if (normalized === '' || normalized === 'true' || normalized === '1' || normalized === 'yes' || normalized === 'on') {
    return true;
  }
  if (normalized === 'false' || normalized === '0' || normalized === 'no' || normalized === 'off') {
    return false;
  }
  return undefined;
}

function ensureTrailingSlash(url: string): string {
  return url.endsWith('/') ? url : `${url}/`;
}

function findFallbackScriptUrl(): string | undefined {
  if (typeof document === 'undefined') return undefined;
  const scripts = document.querySelectorAll<HTMLScriptElement>('script[src]');
  for (let i = scripts.length - 1; i >= 0; i--) {
    const src = scripts[i].src;
    if (/\/gingaf(?:\.min)?\.m?js(?:[?#].*)?$/i.test(src)) {
      return src;
    }
  }
  return undefined;
}

export function resolveRuntimeBase(
  scriptUrl?: string,
  runtimeBase?: string
): string {
  const baseOrigin =
    typeof window !== 'undefined' && window.location?.href
      ? window.location.href
      : 'http://localhost/';

  if (runtimeBase && runtimeBase.trim().length > 0) {
    return ensureTrailingSlash(new URL(runtimeBase.trim(), baseOrigin).href);
  }

  const resolvedScript =
    (scriptUrl && scriptUrl.trim().length > 0 ? scriptUrl.trim() : undefined) ??
    CAPTURED_SCRIPT_URL ??
    findFallbackScriptUrl();

  if (resolvedScript) {
    return ensureTrailingSlash(new URL('./web/', new URL(resolvedScript, baseOrigin)).href);
  }

  return ensureTrailingSlash(new URL('./web/', baseOrigin).href);
}

export function buildHostGingaConfig(
  options: GingaMountOptions
): string | Record<string, unknown> | undefined {
  const app = (options.app ?? options.src)?.trim();
  const hasApp = Boolean(app && app.length > 0);
  const hasPlayground = options.playground !== undefined;
  const controls = options.controls?.trim();
  const hasControls = Boolean(controls && controls.length > 0);
  const rawConfig = options.config;

  if (rawConfig !== undefined) {
    if (typeof rawConfig === 'string') {
      const trimmed = rawConfig.trim();
      if (trimmed.length > 0) {
        if (!hasApp && !hasPlayground && !hasControls) {
          return trimmed;
        }
        if (trimmed.startsWith('{')) {
          try {
            const parsed = JSON.parse(trimmed);
            if (parsed && typeof parsed === 'object' && !Array.isArray(parsed)) {
              const merged: Record<string, unknown> = { ...parsed };
              if (hasApp && merged.app === undefined) {
                merged.app = app;
              }
              if (hasPlayground && merged.playground === undefined) {
                merged.playground = options.playground;
              }
              if (hasControls && merged.controls === undefined) {
                merged.controls = controls;
              }
              return merged;
            }
          } catch (_) {}
        }
        return trimmed;
      }
    } else if (rawConfig && typeof rawConfig === 'object' && !Array.isArray(rawConfig)) {
      const merged: Record<string, unknown> = { ...rawConfig };
      if (hasApp && merged.app === undefined) {
        merged.app = app;
      }
      if (hasPlayground && merged.playground === undefined) {
        merged.playground = options.playground;
      }
      if (hasControls && merged.controls === undefined) {
        merged.controls = controls;
      }
      return merged;
    }
  }

  if (hasApp && !hasPlayground && !hasControls) {
    return { app };
  }

  if (hasPlayground || hasControls) {
    const cfg: Record<string, unknown> = {};
    if (hasPlayground) {
      cfg.playground = Boolean(options.playground);
    }
    if (hasControls) {
      cfg.controls = controls;
    }
    if (hasApp) {
      cfg.app = app;
    }
    return cfg;
  }

  return undefined;
}

export function buildPlayerQuery(options: GingaMountOptions): URLSearchParams {
  const params = new URLSearchParams();
  const hostCfg = buildHostGingaConfig(options);
  if (hostCfg === undefined) {
    return params;
  }
  if (typeof hostCfg === 'string') {
    params.set('config', hostCfg);
    return params;
  }
  const keys = Object.keys(hostCfg);
  if (keys.length === 1 && keys[0] === 'app' && typeof hostCfg.app === 'string') {
    params.set('app', hostCfg.app);
    return params;
  }
  params.set('config', JSON.stringify(hostCfg));
  return params;
}

function resolveContainer(container: string | HTMLElement): HTMLElement {
  if (typeof container !== 'string') {
    return container;
  }
  if (typeof document === 'undefined') {
    throw new Error(`Target container element '${container}' not found.`);
  }
  const target = document.querySelector<HTMLElement>(container);
  if (!target) {
    throw new Error(`Target container element '${container}' not found.`);
  }
  return target;
}

function installVideoUnmuteListener(): void {
  if (typeof window === 'undefined' || typeof document === 'undefined') return;
  const win = window as FlutterWindow;
  if (win.__gingafUnmuteInstalled) return;
  win.__gingafUnmuteInstalled = true;
  window.addEventListener(
    'click',
    () => {
      document.querySelectorAll<HTMLVideoElement>('video').forEach((video) => {
        if (video.muted) {
          video.muted = false;
        }
      });
    },
    { once: false }
  );
}

function installPlayerStyles(): void {
  if (typeof window === 'undefined' || typeof document === 'undefined') return;
  const win = window as FlutterWindow;
  if (win.__gingafStyleInstalled) return;
  win.__gingafStyleInstalled = true;
  if (typeof document.createElement !== 'function' || !document.head) return;
  const style = document.createElement('style');
  style.textContent = 'video { object-fit: fill !important; }';
  document.head.appendChild(style);
}

let flutterJsLoadPromise: Promise<void> | null = null;

function loadFlutterScript(flutterJsUrl: string): Promise<void> {
  const win = window as FlutterWindow;
  if (win._flutter?.loader) {
    return Promise.resolve();
  }
  if (flutterJsLoadPromise) {
    return flutterJsLoadPromise;
  }
  flutterJsLoadPromise = new Promise<void>((resolve, reject) => {
    const script = document.createElement('script');
    script.src = flutterJsUrl;
    script.async = true;
    script.addEventListener('load', () => resolve(), { once: true });
    script.addEventListener(
      'error',
      () => {
        flutterJsLoadPromise = null;
        reject(new Error(`Failed to load Flutter loader script: ${flutterJsUrl}`));
      },
      { once: true }
    );
    document.head.appendChild(script);
  });
  return flutterJsLoadPromise;
}

export async function mount(
  container: string | HTMLElement,
  options: GingaMountOptions = {}
): Promise<GingaMountResult> {
  const targetEl = resolveContainer(container);
  const win = window as FlutterWindow;

  if (options.width) {
    targetEl.style.width = options.width;
  }
  if (options.height) {
    targetEl.style.height = options.height;
  }

  if (options.playerUrl && options.playerUrl.trim().length > 0) {
    const iframe = document.createElement('iframe');
    const url = new URL(options.playerUrl.trim(), window.location.href);
    const query = buildPlayerQuery(options);
    query.forEach((value, key) => {
      url.searchParams.set(key, value);
    });
    const hostCfg = buildHostGingaConfig(options);
    if (hostCfg !== undefined) {
      iframe.onload = () => {
        try {
          if (iframe.contentWindow) {
            (iframe.contentWindow as FlutterWindow).GingaConfig = hostCfg;
          }
        } catch (_) {}
      };
    }
    iframe.src = url.toString();
    iframe.style.width = options.width ?? '100%';
    iframe.style.height = options.height ?? '100%';
    iframe.style.border = 'none';
    iframe.allow = 'autoplay; fullscreen';
    targetEl.replaceChildren(iframe);
    return {
      mode: 'iframe',
      container: targetEl,
      iframe
    };
  }

  const hostCfg = buildHostGingaConfig(options);
  if (hostCfg !== undefined) {
    win.GingaConfig = hostCfg;
  }

  installVideoUnmuteListener();
  installPlayerStyles();

  const runtimeBase = resolveRuntimeBase(undefined, options.runtimeBase);
  const canvasKitBaseUrl =
    options.canvasKitBaseUrl ??
    (ENGINE_REVISION
      ? `https://www.gstatic.com/flutter-canvaskit/${ENGINE_REVISION}/`
      : undefined);

  win._flutter = win._flutter || {};
  win._flutter.buildConfig = {
    engineRevision: ENGINE_REVISION,
    builds: [
      {
        compileTarget: 'dart2js',
        renderer: 'canvaskit',
        mainJsPath: 'main.dart.js'
      }
    ]
  };

  await loadFlutterScript(`${runtimeBase}flutter.js`);

  if (!win._flutter.loader) {
    throw new Error('Flutter loader did not initialize.');
  }

  const loaderConfig: {
    entrypointBaseUrl: string;
    assetBase: string;
    canvasKitBaseUrl?: string;
    hostElement: HTMLElement;
  } = {
    entrypointBaseUrl: runtimeBase,
    assetBase: runtimeBase,
    hostElement: targetEl
  };

  if (canvasKitBaseUrl) {
    loaderConfig.canvasKitBaseUrl = canvasKitBaseUrl;
  }

  await win._flutter.loader.load({
    serviceWorkerSettings: null,
    config: loaderConfig
  });

  return {
    mode: 'direct',
    container: targetEl,
    runtimeBase
  };
}

export function embedGingaF(options: EmbedOptions): Promise<GingaMountResult> {
  const { container, ...rest } = options;
  return mount(container, rest);
}

const BaseHTMLElement =
  typeof HTMLElement !== 'undefined'
    ? HTMLElement
    : (class {} as unknown as typeof HTMLElement);

export class GingaFPlayerElement extends BaseHTMLElement {
  private _mounted = false;

  connectedCallback(): void {
    if (this._mounted) return;
    this._mounted = true;

    if (!this.style.display) {
      this.style.display = 'block';
    }

    const options: GingaMountOptions = {
      app: this.getAttribute('app') ?? this.getAttribute('src') ?? undefined,
      config: this.getAttribute('config') ?? undefined,
      playground: parseBooleanAttr(this.getAttribute('playground')),
      controls:
        (this.getAttribute('controls')?.trim() as
          | GingaControlsMode
          | undefined) || undefined,
      playerUrl: this.getAttribute('player-url') ?? undefined,
      runtimeBase: this.getAttribute('runtime-base') ?? undefined,
      canvasKitBaseUrl: this.getAttribute('canvaskit-base-url') ?? undefined,
      width: this.getAttribute('width') ?? undefined,
      height: this.getAttribute('height') ?? undefined
    };

    void mount(this, options);
  }
}

if (typeof customElements !== 'undefined' && !customElements.get('gingaf-player')) {
  customElements.define('gingaf-player', GingaFPlayerElement);
}

function autoMountFromScriptTag(): void {
  if (!CAPTURED_SCRIPT_ELEMENT || typeof document === 'undefined') return;
  const el = CAPTURED_SCRIPT_ELEMENT;
  const containerAttr = el.getAttribute('data-container');
  const appAttr = el.getAttribute('data-app');
  const configAttr = el.getAttribute('data-config');
  const playgroundAttr = el.getAttribute('data-playground');
  const controlsAttr = el.getAttribute('data-controls');
  const playerUrlAttr = el.getAttribute('data-player-url');

  const hasAutoMountTrigger =
    containerAttr !== null ||
    appAttr !== null ||
    configAttr !== null ||
    playgroundAttr !== null ||
    controlsAttr !== null ||
    playerUrlAttr !== null;

  if (!hasAutoMountTrigger) return;

  const options: GingaMountOptions = {
    app: appAttr ?? undefined,
    config: configAttr ?? undefined,
    playground: parseBooleanAttr(playgroundAttr),
    controls:
      (controlsAttr?.trim() as GingaControlsMode | undefined) || undefined,
    playerUrl: playerUrlAttr ?? undefined,
    runtimeBase: el.getAttribute('data-runtime-base') ?? undefined,
    canvasKitBaseUrl: el.getAttribute('data-canvaskit-base-url') ?? undefined
  };

  const runMount = () => {
    const target: string | HTMLElement =
      containerAttr && containerAttr.trim().length > 0
        ? containerAttr.trim()
        : document.querySelector<HTMLElement>('#ginga-container') ?? document.body;
    void mount(target, options);
  };

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', runMount, { once: true });
  } else {
    runMount();
  }
}

autoMountFromScriptTag();

export const GingaF = {
  ENGINE_REVISION,
  mount,
  embedGingaF,
  resolveRuntimeBase,
  buildHostGingaConfig,
  buildPlayerQuery,
  parseBooleanAttr,
  GingaFPlayerElement
};

export default GingaF;
