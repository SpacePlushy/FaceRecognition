import Human, { type Config } from "@vladmandic/human";

// Prefer WebGPU when present (fast), fall back to WebGL (universally supported,
// incl. Safari/iOS). Human also falls back internally if init fails.
function pickBackend(): "webgpu" | "webgl" {
  return typeof navigator !== "undefined" && "gpu" in navigator ? "webgpu" : "webgl";
}

const config: Partial<Config> = {
  modelBasePath: "/models", // self-hosted under web/public/models
  backend: pickBackend(),
  cacheModels: true,
  debug: false,
  face: {
    enabled: true,
    detector: { rotation: true, maxDetected: 10, minConfidence: 0.2 },
    mesh: { enabled: true }, // improves descriptor stability
    description: { enabled: true }, // produces the 1024-d embedding
    iris: { enabled: false },
    emotion: { enabled: false },
    antispoof: { enabled: false },
    liveness: { enabled: false },
    attention: { enabled: false },
  },
  body: { enabled: false },
  hand: { enabled: false },
  object: { enabled: false },
  gesture: { enabled: false },
  filter: { enabled: true },
};

let instance: Human | null = null;
let loading: Promise<Human> | null = null;

/** Lazily construct + load + warm up a single shared Human instance. */
export function getHuman(): Promise<Human> {
  if (instance) return Promise.resolve(instance);
  if (loading) return loading;
  loading = (async () => {
    const human = new Human(config);
    await human.load();
    await human.warmup();
    instance = human;
    return human;
  })();
  return loading;
}

/** Active TFJS backend name once loaded (for the UI readout). */
export function currentBackend(): string {
  const tf = instance?.tf as { getBackend?: () => string } | undefined;
  return tf?.getBackend?.() ?? "loading";
}
