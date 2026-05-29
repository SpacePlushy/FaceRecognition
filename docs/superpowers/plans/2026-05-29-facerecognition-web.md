# FaceRecognition Web (Track 3 / JS) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Port the native macOS face-recognition app to a Vercel-hosted Next.js web app that runs the ML in-browser (`@vladmandic/human`), persists enrolled embeddings in Neon Postgres, and mirrors the Swift pipeline (detect → embed → euclidean match → threshold) with full feature parity.

**Architecture:** A `web/` Next.js (App Router) app. A client-only `CameraView` runs `getUserMedia` + a `requestVideoFrameCallback` loop calling `human.detect(video)`; faces are matched locally against an in-memory cache hydrated from `GET /api/people`. Enrollment POSTs embeddings to Route Handlers backed by Neon (`@neondatabase/serverless`, JSONB embeddings). The pure matcher/FPS logic is a verbatim TypeScript port of `FaceStore`/`VisionPipeline`, unit-tested with Vitest.

**Tech Stack:** Next.js + TypeScript + Tailwind, `@vladmandic/human`, `@neondatabase/serverless` (Neon Postgres via Vercel Marketplace), Vitest, Vercel CLI.

---

## File structure

```
web/
├── app/
│   ├── layout.tsx              # root layout, Tailwind, metadata
│   ├── page.tsx                # composes the app (dynamic-imports CameraView ssr:false)
│   ├── globals.css             # Tailwind directives + base styles
│   └── api/people/
│       ├── route.ts            # GET (list), POST (enroll)
│       ├── [id]/route.ts       # DELETE one
│       └── clear/route.ts      # DELETE all
├── components/
│   ├── CameraView.tsx          # camera lifecycle + inference loop + canvas overlay
│   ├── EnrollSheet.tsx         # 5-sample capture + consent + name → POST
│   ├── EnrolledList.tsx        # list / remove / clear
│   └── Controls.tsx            # threshold slider, recognition toggle, camera picker, FPS/count
├── lib/
│   ├── types.ts                # Person, Match, DetectedFace
│   ├── matcher.ts              # euclideanDistance + match (port of FaceStore)
│   ├── fps.ts                  # rolling-window FPS (port of VisionPipeline)
│   ├── human.ts                # lazy Human singleton loader
│   ├── api.ts                  # typed client for /api/people
│   └── db.ts                   # neon() sql tag
├── scripts/
│   ├── init-db.mjs             # idempotent CREATE TABLE
│   └── fetch-models.mjs        # download Human model files into public/models
├── public/models/              # self-hosted Human models (gitignored or committed)
├── __tests__/
│   ├── matcher.test.ts
│   └── fps.test.ts
├── package.json  tsconfig.json  next.config.ts  postcss.config.mjs
├── tailwind.config.ts  vitest.config.ts  .env.local (gitignored)
└── .gitignore
```

The Next.js app lives under `web/`; the Swift Track 1 stays untouched at repo root. Vercel project root = `web/`.

---

## Task 1: Scaffold the Next.js app

**Files:**
- Create: `web/package.json`, `web/tsconfig.json`, `web/next.config.ts`, `web/postcss.config.mjs`, `web/tailwind.config.ts`, `web/app/layout.tsx`, `web/app/page.tsx`, `web/app/globals.css`, `web/.gitignore`

- [ ] **Step 1: Create the app with the Next.js scaffolder**

Run (non-interactive):
```bash
cd web && npx --yes create-next-app@latest . --ts --tailwind --app --eslint --no-src-dir --import-alias "@/*" --use-npm --turbopack --yes
```
Expected: a Next.js project in `web/` with Tailwind + TS configured.

- [ ] **Step 2: Add dependencies**

Run:
```bash
cd web && npm install @vladmandic/human @neondatabase/serverless && npm install -D vitest
```
Expected: packages added to `package.json`.

- [ ] **Step 3: Add scripts to `web/package.json`**

Ensure `"scripts"` contains:
```json
{
  "dev": "next dev",
  "build": "next build",
  "start": "next start",
  "lint": "next lint",
  "test": "vitest run",
  "test:watch": "vitest",
  "db:init": "node scripts/init-db.mjs",
  "models": "node scripts/fetch-models.mjs"
}
```

- [ ] **Step 4: Configure `web/next.config.ts`** so the large ML libs aren't bundled server-side and headers allow the model worker

```ts
import type { NextConfig } from "next";

const nextConfig: NextConfig = {
  serverExternalPackages: ["@vladmandic/human", "@tensorflow/tfjs"],
  outputFileTracingExcludes: { "*": ["./public/models/**"] },
};

export default nextConfig;
```

- [ ] **Step 5: Verify the dev build boots**

Run:
```bash
cd web && npm run build
```
Expected: build completes with no type errors (default scaffold page).

- [ ] **Step 6: Commit**

```bash
git add web && git commit -m "feat(web): scaffold Next.js app for Track 3"
```

---

## Task 2: Shared types

**Files:**
- Create: `web/lib/types.ts`

- [ ] **Step 1: Write the types**

```ts
// Mirrors Swift FaceStore.Person / FaceStore.Match / DetectedFace
export interface Person {
  id: string;
  name: string;
  embeddings: number[][];
}

export interface Match {
  name: string;
  distance: number;
}

export interface DetectedFace {
  /** [x, y, w, h] in source-video pixel space (unmirrored). */
  box: [number, number, number, number];
  name: string | null;
  distance: number | null;
  score: number;
}
```

- [ ] **Step 2: Commit**

```bash
git add web/lib/types.ts && git commit -m "feat(web): shared types"
```

---

## Task 3: Matcher (TDD — verbatim port of FaceStore)

**Files:**
- Create: `web/lib/matcher.ts`
- Test: `web/__tests__/matcher.test.ts`
- Create: `web/vitest.config.ts`

- [ ] **Step 1: Create `web/vitest.config.ts`**

```ts
import { defineConfig } from "vitest/config";

export default defineConfig({
  test: { environment: "node", include: ["__tests__/**/*.test.ts"] },
});
```

- [ ] **Step 2: Write the failing test** (ports `FaceStoreTests.swift` cases)

`web/__tests__/matcher.test.ts`:
```ts
import { describe, it, expect } from "vitest";
import { euclideanDistance, match } from "@/lib/matcher";
import type { Person } from "@/lib/types";

describe("euclideanDistance", () => {
  it("computes L2 distance", () => {
    expect(euclideanDistance([0, 0], [3, 4])).toBeCloseTo(5);
  });
  it("is zero for identical vectors", () => {
    expect(euclideanDistance([1, 2, 3], [1, 2, 3])).toBe(0);
  });
  it("returns MAX_VALUE on length mismatch", () => {
    expect(euclideanDistance([1, 2], [1, 2, 3])).toBe(Number.MAX_VALUE);
  });
  it("returns MAX_VALUE on empty", () => {
    expect(euclideanDistance([], [])).toBe(Number.MAX_VALUE);
  });
});

describe("match", () => {
  const people: Person[] = [
    { id: "1", name: "Frank", embeddings: [[0, 0], [10, 10]] },
    { id: "2", name: "Dana", embeddings: [[5, 5]] },
  ];
  it("returns nearest within threshold", () => {
    const m = match([0.1, 0.1], people, 1.0);
    expect(m?.name).toBe("Frank");
    expect(m?.distance).toBeLessThan(1.0);
  });
  it("takes min distance across a person's samples", () => {
    const m = match([9.9, 9.9], people, 1.0);
    expect(m?.name).toBe("Frank"); // 2nd sample [10,10] is closest
  });
  it("returns null when nearest exceeds threshold", () => {
    expect(match([100, 100], people, 1.0)).toBeNull();
  });
  it("accepts distance exactly equal to threshold", () => {
    // nearest is Dana at distance 0 vs [5,5]; threshold 0 should still accept
    expect(match([5, 5], people, 0)?.name).toBe("Dana");
  });
  it("returns null for empty store", () => {
    expect(match([1, 2], [], 1.0)).toBeNull();
  });
});
```

- [ ] **Step 3: Run test to verify it fails**

Run: `cd web && npx vitest run __tests__/matcher.test.ts`
Expected: FAIL ("Failed to resolve import @/lib/matcher").

- [ ] **Step 4: Implement `web/lib/matcher.ts`**

```ts
import type { Person, Match } from "./types";

/** Port of FaceStore.euclideanDistance (Swift). */
export function euclideanDistance(a: number[], b: number[]): number {
  if (a.length === 0 || a.length !== b.length) return Number.MAX_VALUE;
  let sum = 0;
  for (let i = 0; i < a.length; i++) {
    const d = a[i] - b[i];
    sum += d * d;
  }
  return Math.sqrt(sum);
}

/** Port of FaceStore.match: nearest across all samples, accept if distance <= threshold. */
export function match(embedding: number[], people: Person[], threshold: number): Match | null {
  let best: Match | null = null;
  for (const person of people) {
    for (const stored of person.embeddings) {
      const d = euclideanDistance(embedding, stored);
      if (d < (best?.distance ?? Number.MAX_VALUE)) {
        best = { name: person.name, distance: d };
      }
    }
  }
  if (!best || best.distance > threshold) return null;
  return best;
}
```

- [ ] **Step 5: Run test to verify it passes**

Run: `cd web && npx vitest run __tests__/matcher.test.ts`
Expected: PASS (10 assertions).

- [ ] **Step 6: Commit**

```bash
git add web/lib/matcher.ts web/__tests__/matcher.test.ts web/vitest.config.ts
git commit -m "feat(web): euclidean matcher (port of FaceStore) + tests"
```

---

## Task 4: FPS counter (TDD — port of VisionPipeline)

**Files:**
- Create: `web/lib/fps.ts`
- Test: `web/__tests__/fps.test.ts`

- [ ] **Step 1: Write the failing test**

`web/__tests__/fps.test.ts`:
```ts
import { describe, it, expect } from "vitest";
import { FpsCounter } from "@/lib/fps";

describe("FpsCounter", () => {
  it("is 0 before two samples", () => {
    const f = new FpsCounter(30);
    expect(f.record(0)).toBe(0);
  });
  it("computes fps from a rolling window (ms input)", () => {
    const f = new FpsCounter(30);
    f.record(0);
    // 30 frames spaced ~33.33ms apart over 1000ms → ~30 fps
    let fps = 0;
    for (let i = 1; i <= 30; i++) fps = f.record(i * (1000 / 30));
    expect(fps).toBeGreaterThan(28);
    expect(fps).toBeLessThan(32);
  });
  it("never exceeds the window length", () => {
    const f = new FpsCounter(5);
    for (let i = 0; i < 100; i++) f.record(i * 10);
    // window of 5 timestamps → at most 4 intervals counted
    expect((f as unknown as { timestamps: number[] }).timestamps.length).toBeLessThanOrEqual(5);
  });
});
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd web && npx vitest run __tests__/fps.test.ts`
Expected: FAIL (cannot resolve `@/lib/fps`).

- [ ] **Step 3: Implement `web/lib/fps.ts`**

```ts
/** Rolling-window FPS, mirrors VisionPipeline.recordFrameAndComputeFPS.
 *  record() takes a timestamp in milliseconds (e.g. performance.now()). */
export class FpsCounter {
  private timestamps: number[] = [];
  constructor(private readonly window = 30) {}

  record(tMs: number): number {
    this.timestamps.push(tMs);
    if (this.timestamps.length > this.window) {
      this.timestamps.splice(0, this.timestamps.length - this.window);
    }
    if (this.timestamps.length < 2) return 0;
    const spanSec = (tMs - this.timestamps[0]) / 1000;
    return spanSec > 0 ? (this.timestamps.length - 1) / spanSec : 0;
  }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `cd web && npx vitest run __tests__/fps.test.ts`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add web/lib/fps.ts web/__tests__/fps.test.ts
git commit -m "feat(web): rolling-window FPS counter + tests"
```

---

## Task 5: Database access + migration

**Files:**
- Create: `web/lib/db.ts`, `web/scripts/init-db.mjs`

- [ ] **Step 1: Create `web/lib/db.ts`**

```ts
import { neon } from "@neondatabase/serverless";

// HTTP tagged-template driver — stateless per query, ideal for serverless.
export const sql = neon(process.env.DATABASE_URL!);
```

- [ ] **Step 2: Create `web/scripts/init-db.mjs` (idempotent migration)**

```js
import { neon } from "@neondatabase/serverless";
import { readFileSync } from "node:fs";

// Load DATABASE_URL from .env.local if not already set.
if (!process.env.DATABASE_URL) {
  try {
    const env = readFileSync(new URL("../.env.local", import.meta.url), "utf8");
    const m = env.match(/^DATABASE_URL=(.*)$/m);
    if (m) process.env.DATABASE_URL = m[1].replace(/^["']|["']$/g, "");
  } catch {}
}
if (!process.env.DATABASE_URL) {
  console.error("DATABASE_URL not set. Run `vercel env pull .env.local` first.");
  process.exit(1);
}

const sql = neon(process.env.DATABASE_URL);
await sql`
  CREATE TABLE IF NOT EXISTS people (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    name        text NOT NULL,
    embeddings  jsonb NOT NULL,
    created_at  timestamptz NOT NULL DEFAULT now()
  )
`;
const [{ count }] = await sql`SELECT count(*)::int AS count FROM people`;
console.log(`people table ready (${count} rows).`);
```

- [ ] **Step 3: Commit** (cannot run until DB exists; runs in deployment task)

```bash
git add web/lib/db.ts web/scripts/init-db.mjs
git commit -m "feat(web): neon db client + idempotent migration script"
```

---

## Task 6: API route handlers

**Files:**
- Create: `web/app/api/people/route.ts`, `web/app/api/people/[id]/route.ts`, `web/app/api/people/clear/route.ts`

- [ ] **Step 1: Create `web/app/api/people/route.ts` (GET + POST)**

```ts
import { NextRequest, NextResponse } from "next/server";
import { sql } from "@/lib/db";
import type { Person } from "@/lib/types";

export const runtime = "nodejs";
export const dynamic = "force-dynamic";

function secretOk(req: NextRequest): boolean {
  const required = process.env.ENROLL_SECRET;
  if (!required) return true;
  return req.headers.get("x-enroll-secret") === required;
}

function isEmbeddings(v: unknown): v is number[][] {
  return (
    Array.isArray(v) &&
    v.length > 0 &&
    v.every(
      (e) =>
        Array.isArray(e) &&
        e.length > 0 &&
        e.every((n) => typeof n === "number" && Number.isFinite(n))
    )
  );
}

export async function GET() {
  const rows = await sql`SELECT id, name, embeddings FROM people ORDER BY created_at`;
  return NextResponse.json(rows as Person[]);
}

export async function POST(req: NextRequest) {
  if (!secretOk(req)) return NextResponse.json({ error: "unauthorized" }, { status: 401 });

  let body: unknown;
  try {
    body = await req.json();
  } catch {
    return NextResponse.json({ error: "invalid json" }, { status: 400 });
  }
  const b = body as { name?: unknown; embeddings?: unknown };
  const name = typeof b.name === "string" ? b.name.trim() : "";
  if (!name) return NextResponse.json({ error: "name required" }, { status: 400 });
  if (!isEmbeddings(b.embeddings))
    return NextResponse.json({ error: "invalid embeddings" }, { status: 400 });
  const embeddings = b.embeddings;

  const existing =
    await sql`SELECT id, embeddings FROM people WHERE lower(name) = lower(${name}) LIMIT 1`;
  if (existing.length > 0) {
    const merged = [...(existing[0].embeddings as number[][]), ...embeddings];
    await sql`UPDATE people SET embeddings = ${JSON.stringify(merged)}::jsonb WHERE id = ${existing[0].id}`;
    return NextResponse.json({ id: existing[0].id, merged: true });
  }
  const inserted =
    await sql`INSERT INTO people (name, embeddings) VALUES (${name}, ${JSON.stringify(embeddings)}::jsonb) RETURNING id`;
  return NextResponse.json({ id: inserted[0].id, merged: false }, { status: 201 });
}
```

- [ ] **Step 2: Create `web/app/api/people/[id]/route.ts` (DELETE one)**

```ts
import { NextRequest, NextResponse } from "next/server";
import { sql } from "@/lib/db";

export const runtime = "nodejs";

function secretOk(req: NextRequest): boolean {
  const required = process.env.ENROLL_SECRET;
  if (!required) return true;
  return req.headers.get("x-enroll-secret") === required;
}

export async function DELETE(req: NextRequest, ctx: { params: Promise<{ id: string }> }) {
  if (!secretOk(req)) return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  const { id } = await ctx.params;
  await sql`DELETE FROM people WHERE id = ${id}`;
  return NextResponse.json({ ok: true });
}
```

- [ ] **Step 3: Create `web/app/api/people/clear/route.ts` (DELETE all)**

```ts
import { NextRequest, NextResponse } from "next/server";
import { sql } from "@/lib/db";

export const runtime = "nodejs";

export async function DELETE(req: NextRequest) {
  const required = process.env.ENROLL_SECRET;
  if (required && req.headers.get("x-enroll-secret") !== required) {
    return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  }
  await sql`DELETE FROM people`;
  return NextResponse.json({ ok: true });
}
```

- [ ] **Step 4: Type-check**

Run: `cd web && npx tsc --noEmit`
Expected: no errors.

- [ ] **Step 5: Commit**

```bash
git add web/app/api && git commit -m "feat(web): /api/people CRUD route handlers"
```

---

## Task 7: API client

**Files:**
- Create: `web/lib/api.ts`

- [ ] **Step 1: Create `web/lib/api.ts`**

```ts
import type { Person } from "./types";

function secretHeader(): Record<string, string> {
  const s = typeof window !== "undefined" ? window.localStorage.getItem("enrollSecret") : null;
  return s ? { "x-enroll-secret": s } : {};
}

export async function listPeople(): Promise<Person[]> {
  const r = await fetch("/api/people", { cache: "no-store" });
  if (!r.ok) throw new Error(`list failed: ${r.status}`);
  return r.json();
}

export async function enrollPerson(name: string, embeddings: number[][]): Promise<void> {
  const r = await fetch("/api/people", {
    method: "POST",
    headers: { "content-type": "application/json", ...secretHeader() },
    body: JSON.stringify({ name, embeddings }),
  });
  if (!r.ok) throw new Error(`enroll failed: ${r.status}`);
}

export async function removePerson(id: string): Promise<void> {
  const r = await fetch(`/api/people/${id}`, { method: "DELETE", headers: secretHeader() });
  if (!r.ok) throw new Error(`remove failed: ${r.status}`);
}

export async function clearPeople(): Promise<void> {
  const r = await fetch("/api/people/clear", { method: "DELETE", headers: secretHeader() });
  if (!r.ok) throw new Error(`clear failed: ${r.status}`);
}
```

- [ ] **Step 2: Commit**

```bash
git add web/lib/api.ts && git commit -m "feat(web): typed /api/people client"
```

---

## Task 8: Human loader + model fetch

**Files:**
- Create: `web/lib/human.ts`, `web/scripts/fetch-models.mjs`
- Modify: `web/.gitignore` (commit models OR ignore; default: commit so deploy is self-contained)

- [ ] **Step 1: Create `web/scripts/fetch-models.mjs`**

```js
import { mkdirSync, createWriteStream, existsSync } from "node:fs";
import { pipeline } from "node:stream/promises";

const BASE = "https://vladmandic.github.io/human-models/models/";
const OUT = new URL("../public/models/", import.meta.url);
// Files needed for: face detector (blazeface) + mesh (facemesh) + description (faceres).
const FILES = [
  "blazeface.json", "blazeface.bin",
  "facemesh.json", "facemesh.bin",
  "faceres.json", "faceres.bin",
];

mkdirSync(OUT, { recursive: true });
for (const f of FILES) {
  const dest = new URL(f, OUT);
  if (existsSync(dest)) { console.log("exists", f); continue; }
  const res = await fetch(BASE + f);
  if (!res.ok) { console.error("FAILED", f, res.status); process.exitCode = 1; continue; }
  await pipeline(res.body, createWriteStream(dest));
  console.log("downloaded", f);
}
console.log("models in public/models/");
```

- [ ] **Step 2: Run the model fetch**

Run: `cd web && npm run models`
Expected: 6 files downloaded into `web/public/models/`. If any FAILED, inspect the human-models repo for the correct filename and update `FILES`.

- [ ] **Step 3: Create `web/lib/human.ts` (lazy singleton)**

```ts
import Human, { type Config } from "@vladmandic/human";

const config: Partial<Config> = {
  modelBasePath: "/models",
  backend: "webgpu", // falls back to webgl/wasm automatically if unavailable
  cacheModels: true,
  face: {
    enabled: true,
    detector: { rotation: true, maxDetected: 10, minConfidence: 0.2, return: false },
    mesh: { enabled: true },
    description: { enabled: true },
    iris: { enabled: false },
    emotion: { enabled: false },
    antispoof: { enabled: false },
    liveness: { enabled: false },
  },
  body: { enabled: false },
  hand: { enabled: false },
  gesture: { enabled: false },
  filter: { enabled: true },
};

let instance: Human | null = null;
let loading: Promise<Human> | null = null;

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

export function currentBackend(): string {
  return instance?.tf?.getBackend?.() ?? "loading";
}
```

- [ ] **Step 4: Type-check**

Run: `cd web && npx tsc --noEmit`
Expected: no errors. (If `Config` subtype mismatches, relax to `new Human(config as Partial<Config>)`.)

- [ ] **Step 5: Commit** (models committed so the Vercel deploy is self-contained)

```bash
git add web/lib/human.ts web/scripts/fetch-models.mjs web/public/models
git commit -m "feat(web): Human loader + self-hosted face models"
```

---

## Task 9: CameraView (camera lifecycle + inference loop + overlay)

**Files:**
- Create: `web/components/CameraView.tsx`

This is the core client component. Key decisions baked in:
- `"use client"`; all browser API access inside `useEffect`.
- Container has `aspectRatio` set to the video's intrinsic ratio so video (`object-fit: cover`) and canvas align with a single uniform scale (no letterbox math).
- Video CSS-mirrored (`scaleX(-1)`); **coordinates kept in unmirrored source space**; box x flipped at draw time so labels read correctly (canvas itself is NOT flipped).
- Inference loop uses `requestVideoFrameCallback` (fallback `requestAnimationFrame`) with a `busy` ref to drop frames while a detect is in flight.
- Enrolled set cached in a ref, hydrated via `listPeople()`, re-hydrated on demand and on `visibilitychange`.

- [ ] **Step 1: Create `web/components/CameraView.tsx`**

```tsx
"use client";

import { useCallback, useEffect, useImperativeHandle, useRef, useState, forwardRef } from "react";
import { getHuman, currentBackend } from "@/lib/human";
import { match } from "@/lib/matcher";
import { FpsCounter } from "@/lib/fps";
import { listPeople } from "@/lib/api";
import type { DetectedFace, Person } from "@/lib/types";

export interface CameraHandle {
  /** Capture one embedding of the largest current face, or null if none usable. */
  captureEmbedding: () => number[] | null;
  refreshPeople: () => Promise<void>;
}

interface Props {
  recognitionEnabled: boolean;
  threshold: number;
  deviceId?: string;
  onStats: (fps: number, faceCount: number) => void;
  onReady: (backend: string) => void;
  onError: (msg: string) => void;
}

const CameraView = forwardRef<CameraHandle, Props>(function CameraView(
  { recognitionEnabled, threshold, deviceId, onStats, onReady, onError },
  ref
) {
  const videoRef = useRef<HTMLVideoElement>(null);
  const canvasRef = useRef<HTMLCanvasElement>(null);
  const containerRef = useRef<HTMLDivElement>(null);

  const peopleRef = useRef<Person[]>([]);
  const lastFacesRef = useRef<DetectedFace[]>([]);
  const busyRef = useRef(false);
  const runningRef = useRef(true);
  const fpsRef = useRef(new FpsCounter(30));

  // Keep latest props in refs so the long-lived loop reads current values.
  const recogRef = useRef(recognitionEnabled);
  const threshRef = useRef(threshold);
  useEffect(() => { recogRef.current = recognitionEnabled; }, [recognitionEnabled]);
  useEffect(() => { threshRef.current = threshold; }, [threshold]);

  const [loadingMsg, setLoadingMsg] = useState("Requesting camera…");

  const refreshPeople = useCallback(async () => {
    try { peopleRef.current = await listPeople(); }
    catch (e) { onError(`Could not load enrolled faces: ${(e as Error).message}`); }
  }, [onError]);

  useImperativeHandle(ref, () => ({
    refreshPeople,
    captureEmbedding: () => {
      const faces = lastFacesRef.current;
      if (faces.length === 0) return null;
      // largest face wins
      const largest = [...faces].sort((a, b) => b.box[2] * b.box[3] - a.box[2] * a.box[3])[0];
      return (largest as DetectedFace & { embedding?: number[] }).embedding ?? null;
    },
  }), [refreshPeople]);

  useEffect(() => {
    let stream: MediaStream | null = null;
    let rvfcHandle = 0;
    runningRef.current = true;

    async function start() {
      const video = videoRef.current!;
      try {
        stream = await navigator.mediaDevices.getUserMedia({
          video: deviceId
            ? { deviceId: { exact: deviceId }, width: { ideal: 1280 }, height: { ideal: 720 } }
            : { facingMode: "user", width: { ideal: 1280 }, height: { ideal: 720 } },
          audio: false,
        });
      } catch (e) {
        onError(`Camera unavailable: ${(e as Error).message}`);
        return;
      }
      video.srcObject = stream;
      await video.play().catch(() => {});

      setLoadingMsg("Loading face models…");
      const human = await getHuman();
      onReady(currentBackend());
      setLoadingMsg("");

      await refreshPeople();

      const tick = async () => {
        if (!runningRef.current) return;
        const v = videoRef.current;
        if (v && v.readyState >= 2 && !busyRef.current) {
          busyRef.current = true;
          try {
            const result = await human.detect(v);
            const faces: DetectedFace[] = (result.face ?? []).map((f) => {
              const box = (f.box as [number, number, number, number]) ?? [0, 0, 0, 0];
              const embedding = (f.embedding as number[] | undefined) ?? undefined;
              let name: string | null = null;
              let distance: number | null = null;
              if (recogRef.current && embedding) {
                const m = match(embedding, peopleRef.current, threshRef.current);
                if (m) { name = m.name; distance = m.distance; }
                else { name = "Unknown"; }
              }
              return Object.assign(
                { box, name, distance, score: f.faceScore ?? f.score ?? 0 } as DetectedFace,
                { embedding }
              );
            });
            lastFacesRef.current = faces;
            draw(faces);
            const fps = fpsRef.current.record(performance.now());
            onStats(fps, faces.length);
          } catch {
            /* drop frame */
          } finally {
            busyRef.current = false;
          }
        }
        scheduleNext();
      };

      const scheduleNext = () => {
        const v = videoRef.current;
        if (!v || !runningRef.current) return;
        if ("requestVideoFrameCallback" in v) {
          rvfcHandle = (v as HTMLVideoElement).requestVideoFrameCallback(() => void tick());
        } else {
          rvfcHandle = requestAnimationFrame(() => void tick());
        }
      };
      scheduleNext();
    }

    function draw(faces: DetectedFace[]) {
      const v = videoRef.current, c = canvasRef.current, cont = containerRef.current;
      if (!v || !c || !cont) return;
      const vw = v.videoWidth, vh = v.videoHeight;
      if (!vw || !vh) return;
      cont.style.aspectRatio = `${vw} / ${vh}`;
      const dpr = window.devicePixelRatio || 1;
      const dispW = c.clientWidth, dispH = c.clientHeight;
      if (c.width !== dispW * dpr || c.height !== dispH * dpr) {
        c.width = dispW * dpr; c.height = dispH * dpr;
      }
      const ctx = c.getContext("2d")!;
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
      ctx.clearRect(0, 0, dispW, dispH);
      const sx = dispW / vw, sy = dispH / vh; // uniform because aspect matches
      ctx.lineWidth = 2;
      ctx.font = "16px ui-sans-serif, system-ui, sans-serif";
      ctx.textBaseline = "bottom";
      for (const f of faces) {
        const [x, y, w, h] = f.box;
        const dx = dispW - (x + w) * sx; // mirror horizontally
        const dy = y * sy, dw = w * sx, dh = h * sy;
        const known = f.name && f.name !== "Unknown";
        ctx.strokeStyle = known ? "#34d399" : f.name === "Unknown" ? "#fb923c" : "#60a5fa";
        ctx.strokeRect(dx, dy, dw, dh);
        if (f.name) {
          const label = f.distance != null ? `${f.name}  d=${f.distance.toFixed(2)}` : f.name;
          ctx.fillStyle = ctx.strokeStyle;
          const tw = ctx.measureText(label).width + 8;
          ctx.fillRect(dx, dy - 20, tw, 20);
          ctx.fillStyle = "#0b0f17";
          ctx.fillText(label, dx + 4, dy - 3);
        }
      }
    }

    void start();

    const onVis = () => { if (document.visibilityState === "visible") void refreshPeople(); };
    document.addEventListener("visibilitychange", onVis);

    return () => {
      runningRef.current = false;
      document.removeEventListener("visibilitychange", onVis);
      const v = videoRef.current;
      if (v && "cancelVideoFrameCallback" in v && rvfcHandle) {
        (v as HTMLVideoElement).cancelVideoFrameCallback(rvfcHandle);
      } else if (rvfcHandle) {
        cancelAnimationFrame(rvfcHandle);
      }
      stream?.getTracks().forEach((t) => t.stop());
      if (v) v.srcObject = null;
    };
  }, [deviceId, onError, onReady, onStats, refreshPeople]);

  return (
    <div ref={containerRef} className="relative w-full max-w-3xl mx-auto overflow-hidden rounded-xl bg-black"
         style={{ aspectRatio: "16 / 9" }}>
      <video ref={videoRef} playsInline muted autoPlay
             className="absolute inset-0 h-full w-full object-cover [transform:scaleX(-1)]" />
      <canvas ref={canvasRef} className="absolute inset-0 h-full w-full" />
      {loadingMsg && (
        <div className="absolute inset-0 flex items-center justify-center bg-black/60 text-sm text-white">
          {loadingMsg}
        </div>
      )}
    </div>
  );
});

export default CameraView;
```

- [ ] **Step 2: Type-check**

Run: `cd web && npx tsc --noEmit`
Expected: no errors. (If Human's `f.box`/`f.embedding`/`f.faceScore` typings differ, adjust the casts to match the installed version's `FaceResult`.)

- [ ] **Step 3: Commit**

```bash
git add web/components/CameraView.tsx
git commit -m "feat(web): CameraView with detect loop, matching, mirrored overlay"
```

---

## Task 10: Controls, EnrollSheet, EnrolledList

**Files:**
- Create: `web/components/Controls.tsx`, `web/components/EnrollSheet.tsx`, `web/components/EnrolledList.tsx`

- [ ] **Step 1: Create `web/components/Controls.tsx`**

```tsx
"use client";

interface Props {
  recognitionEnabled: boolean;
  onToggleRecognition: (v: boolean) => void;
  threshold: number;
  onThreshold: (v: number) => void;
  fps: number;
  faceCount: number;
  backend: string;
  devices: MediaDeviceInfo[];
  deviceId?: string;
  onDevice: (id: string) => void;
  onEnroll: () => void;
  onManage: () => void;
}

export default function Controls(p: Props) {
  return (
    <div className="mx-auto mt-4 flex max-w-3xl flex-wrap items-center gap-3 text-sm">
      <span className="rounded bg-slate-800 px-2 py-1 tabular-nums">FPS {p.fps.toFixed(0)}</span>
      <span className="rounded bg-slate-800 px-2 py-1 tabular-nums">Faces {p.faceCount}</span>
      <span className="rounded bg-slate-800 px-2 py-1">{p.backend}</span>
      <label className="flex items-center gap-2">
        <input type="checkbox" checked={p.recognitionEnabled}
               onChange={(e) => p.onToggleRecognition(e.target.checked)} />
        Recognition
      </label>
      {p.devices.length > 1 && (
        <select className="rounded bg-slate-800 px-2 py-1" value={p.deviceId}
                onChange={(e) => p.onDevice(e.target.value)}>
          {p.devices.map((d) => (
            <option key={d.deviceId} value={d.deviceId}>{d.label || "Camera"}</option>
          ))}
        </select>
      )}
      <label className="flex flex-1 items-center gap-2 min-w-[200px]">
        Threshold {p.threshold.toFixed(2)}
        <input className="flex-1" type="range" min={0.2} max={1.5} step={0.01}
               value={p.threshold} onChange={(e) => p.onThreshold(parseFloat(e.target.value))} />
      </label>
      <button className="rounded bg-emerald-600 px-3 py-1 font-medium" onClick={p.onEnroll}>Enroll</button>
      <button className="rounded bg-slate-700 px-3 py-1" onClick={p.onManage}>Enrolled</button>
    </div>
  );
}
```

- [ ] **Step 2: Create `web/components/EnrollSheet.tsx`** (5-sample capture + consent)

```tsx
"use client";

import { useEffect, useRef, useState } from "react";
import { enrollPerson } from "@/lib/api";

interface Props {
  capture: () => number[] | null;
  onClose: () => void;
  onEnrolled: () => Promise<void>;
}

const SAMPLES = 5;

export default function EnrollSheet({ capture, onClose, onEnrolled }: Props) {
  const [samples, setSamples] = useState<number[][]>([]);
  const [name, setName] = useState("");
  const [consent, setConsent] = useState(false);
  const [saving, setSaving] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const timer = useRef<number | null>(null);

  // Capture a sample every ~600ms until we have SAMPLES.
  useEffect(() => {
    timer.current = window.setInterval(() => {
      setSamples((prev) => {
        if (prev.length >= SAMPLES) return prev;
        const e = capture();
        return e ? [...prev, e] : prev;
      });
    }, 600);
    return () => { if (timer.current) clearInterval(timer.current); };
  }, [capture]);

  const ready = samples.length >= SAMPLES;

  async function save() {
    setErr(null);
    if (!name.trim()) return setErr("Enter a name.");
    if (!consent) return setErr("Please consent to storing a face descriptor.");
    if (!ready) return setErr("Still capturing samples…");
    setSaving(true);
    try {
      await enrollPerson(name.trim(), samples);
      await onEnrolled();
      onClose();
    } catch (e) {
      setErr((e as Error).message);
    } finally {
      setSaving(false);
    }
  }

  return (
    <div className="fixed inset-0 z-10 flex items-center justify-center bg-black/70 p-4">
      <div className="w-full max-w-md rounded-xl bg-slate-900 p-6">
        <h2 className="text-lg font-semibold">Enroll a face</h2>
        <p className="mt-1 text-sm text-slate-400">
          Look at the camera, vary your angle slightly. Capturing {samples.length}/{SAMPLES}.
        </p>
        <div className="mt-3 h-2 w-full rounded bg-slate-700">
          <div className="h-2 rounded bg-emerald-500 transition-all"
               style={{ width: `${(samples.length / SAMPLES) * 100}%` }} />
        </div>
        <input className="mt-4 w-full rounded bg-slate-800 px-3 py-2" placeholder="Name"
               value={name} onChange={(e) => setName(e.target.value)} />
        <label className="mt-3 flex items-start gap-2 text-xs text-slate-400">
          <input type="checkbox" checked={consent} onChange={(e) => setConsent(e.target.checked)} />
          I consent to storing a face descriptor for this demo. Anyone visiting can view or delete it.
        </label>
        {err && <p className="mt-2 text-sm text-orange-400">{err}</p>}
        <div className="mt-4 flex justify-end gap-2">
          <button className="rounded bg-slate-700 px-3 py-1" onClick={onClose}>Cancel</button>
          <button className="rounded bg-emerald-600 px-3 py-1 disabled:opacity-50"
                  disabled={!ready || saving} onClick={save}>
            {saving ? "Saving…" : "Save"}
          </button>
        </div>
      </div>
    </div>
  );
}
```

- [ ] **Step 3: Create `web/components/EnrolledList.tsx`**

```tsx
"use client";

import { useEffect, useState } from "react";
import { listPeople, removePerson, clearPeople } from "@/lib/api";
import type { Person } from "@/lib/types";

interface Props {
  onClose: () => void;
  onChanged: () => Promise<void>;
}

export default function EnrolledList({ onClose, onChanged }: Props) {
  const [people, setPeople] = useState<Person[]>([]);
  const reload = async () => setPeople(await listPeople());
  useEffect(() => { void reload(); }, []);

  return (
    <div className="fixed inset-0 z-10 flex items-center justify-center bg-black/70 p-4">
      <div className="w-full max-w-md rounded-xl bg-slate-900 p-6">
        <div className="flex items-center justify-between">
          <h2 className="text-lg font-semibold">Enrolled people</h2>
          <button className="text-slate-400" onClick={onClose}>✕</button>
        </div>
        <ul className="mt-3 max-h-64 divide-y divide-slate-800 overflow-auto">
          {people.length === 0 && <li className="py-3 text-sm text-slate-500">No one enrolled yet.</li>}
          {people.map((p) => (
            <li key={p.id} className="flex items-center justify-between py-2">
              <span>{p.name}<span className="ml-2 text-xs text-slate-500">{p.embeddings.length} samples</span></span>
              <button className="text-sm text-orange-400"
                      onClick={async () => { await removePerson(p.id); await reload(); await onChanged(); }}>
                Remove
              </button>
            </li>
          ))}
        </ul>
        {people.length > 0 && (
          <button className="mt-4 w-full rounded bg-red-700/80 px-3 py-1 text-sm"
                  onClick={async () => { await clearPeople(); await reload(); await onChanged(); }}>
            Clear all
          </button>
        )}
      </div>
    </div>
  );
}
```

- [ ] **Step 4: Type-check**

Run: `cd web && npx tsc --noEmit`
Expected: no errors.

- [ ] **Step 5: Commit**

```bash
git add web/components/Controls.tsx web/components/EnrollSheet.tsx web/components/EnrolledList.tsx
git commit -m "feat(web): Controls, EnrollSheet, EnrolledList components"
```

---

## Task 11: Page wiring + layout

**Files:**
- Modify: `web/app/page.tsx`, `web/app/layout.tsx`, `web/app/globals.css`

- [ ] **Step 1: Replace `web/app/page.tsx`**

```tsx
"use client";

import dynamic from "next/dynamic";
import { useCallback, useEffect, useRef, useState } from "react";
import Controls from "@/components/Controls";
import EnrollSheet from "@/components/EnrollSheet";
import EnrolledList from "@/components/EnrolledList";
import type { CameraHandle } from "@/components/CameraView";

const CameraView = dynamic(() => import("@/components/CameraView"), { ssr: false });

export default function Home() {
  const camRef = useRef<CameraHandle>(null);
  const [recognition, setRecognition] = useState(true);
  const [threshold, setThreshold] = useState(0.6);
  const [fps, setFps] = useState(0);
  const [faceCount, setFaceCount] = useState(0);
  const [backend, setBackend] = useState("loading");
  const [devices, setDevices] = useState<MediaDeviceInfo[]>([]);
  const [deviceId, setDeviceId] = useState<string | undefined>(undefined);
  const [showEnroll, setShowEnroll] = useState(false);
  const [showList, setShowList] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const onStats = useCallback((f: number, c: number) => { setFps(f); setFaceCount(c); }, []);
  const onReady = useCallback((b: string) => setBackend(b), []);
  const onError = useCallback((m: string) => setError(m), []);

  useEffect(() => {
    navigator.mediaDevices?.enumerateDevices().then((d) =>
      setDevices(d.filter((x) => x.kind === "videoinput"))
    ).catch(() => {});
  }, [backend]);

  return (
    <main className="min-h-screen bg-slate-950 p-4 text-slate-100">
      <header className="mx-auto mb-4 max-w-3xl">
        <h1 className="text-xl font-bold">FaceRecognition — Web (Track 3 / JS)</h1>
        <p className="text-sm text-slate-400">
          In-browser face detection &amp; recognition. JS track of a Swift/Python/JS benchmark.
        </p>
      </header>

      <CameraView
        ref={camRef}
        recognitionEnabled={recognition}
        threshold={threshold}
        deviceId={deviceId}
        onStats={onStats}
        onReady={onReady}
        onError={onError}
      />

      {error && <p className="mx-auto mt-3 max-w-3xl text-sm text-orange-400">{error}</p>}

      <Controls
        recognitionEnabled={recognition}
        onToggleRecognition={setRecognition}
        threshold={threshold}
        onThreshold={setThreshold}
        fps={fps}
        faceCount={faceCount}
        backend={backend}
        devices={devices}
        deviceId={deviceId}
        onDevice={setDeviceId}
        onEnroll={() => setShowEnroll(true)}
        onManage={() => setShowList(true)}
      />

      {showEnroll && camRef.current && (
        <EnrollSheet
          capture={() => camRef.current!.captureEmbedding()}
          onClose={() => setShowEnroll(false)}
          onEnrolled={() => camRef.current!.refreshPeople()}
        />
      )}
      {showList && (
        <EnrolledList
          onClose={() => setShowList(false)}
          onChanged={() => camRef.current?.refreshPeople() ?? Promise.resolve()}
        />
      )}
    </main>
  );
}
```

- [ ] **Step 2: Set metadata in `web/app/layout.tsx`** — change the exported `metadata` title/description to `FaceRecognition — Web` / the description above. Keep the scaffold's font + `globals.css` import.

- [ ] **Step 3: Build**

Run: `cd web && npm run build`
Expected: compiles; `/` is client-rendered, `/api/people` routes present.

- [ ] **Step 4: Commit**

```bash
git add web/app && git commit -m "feat(web): wire page, controls, enroll/list modals"
```

---

## Task 12: Full local test pass

- [ ] **Step 1: Run unit tests**

Run: `cd web && npm test`
Expected: matcher + fps suites PASS.

- [ ] **Step 2: Type-check + build**

Run: `cd web && npx tsc --noEmit && npm run build`
Expected: no errors.

- [ ] **Step 3: Commit any fixes**

```bash
git add -A && git commit -m "test(web): green unit + build" || echo "nothing to commit"
```

---

## Task 13: README / benchmark notes

**Files:**
- Create: `web/README.md`

- [ ] **Step 1: Write `web/README.md`** documenting: local dev (`npm run dev`), env (`vercel env pull`), `npm run db:init`, `npm run models`, the deploy steps, and a **Benchmark notes** section recording what is held constant vs what differs from the Swift track (embedding model, threshold). Cross-reference `../PLAN.md` and `../docs/superpowers/specs/2026-05-29-facerecognition-web-design.md`.

- [ ] **Step 2: Commit**

```bash
git add web/README.md && git commit -m "docs(web): readme + benchmark notes"
```

---

## Task 14: Provision Vercel + Neon, migrate, deploy

(Executed with the Vercel CLI; Chrome/Playwright fallback for the Marketplace click-through.)

- [ ] **Step 1: Link the project** (root = `web/`)

Run: `cd web && vercel link --yes` (creates/links a Vercel project).

- [ ] **Step 2: Provision Neon Postgres**

Try CLI: `vercel install neon` (or `vercel integration add neon`). If interactive-only, open the project's **Storage → Create Database → Neon** in Chrome (Playwright), authorize, and connect it to the project. Confirm `DATABASE_URL` is injected (Project → Settings → Environment Variables).

- [ ] **Step 3: Pull env + migrate**

Run:
```bash
cd web && vercel env pull .env.local && npm run db:init
```
Expected: "people table ready (0 rows)."

- [ ] **Step 4: Preview deploy + smoke test**

Run: `cd web && vercel deploy`
Then verify the preview URL: page loads, `curl <preview>/api/people` returns `[]`, models load (network tab / Playwright).

- [ ] **Step 5: Production deploy**

Run: `cd web && vercel deploy --prod`
Expected: production URL returned.

- [ ] **Step 6: Verify production** — open the URL, confirm camera prompt, model load, detection boxes; `POST` a dummy enroll via the UI and confirm it persists across reload (DB-backed). Hand the user the URL + the adapted Stage 1/2 checklist.

- [ ] **Step 7: Final commit / push branch**

```bash
git add -A && git commit -m "chore(web): deployment config" || echo "clean"
git push -u origin track-3-web
```

---

## Self-review notes

- **Spec coverage:** scaffold (T1) ✓; types (T2) ✓; matcher port + tests (T3) ✓; FPS port + tests (T4) ✓; DB + migration (T5) ✓; CRUD API + validation + secret gate (T6) ✓; API client (T7) ✓; Human loader + self-hosted models (T8) ✓; CameraView loop/overlay/mirroring/FPS (T9) ✓; Controls/Enroll(consent)/Enrolled list (T10) ✓; page wiring (T11) ✓; local test pass (T12) ✓; readme + benchmark notes (T13) ✓; provision/migrate/deploy (T14) ✓. Privacy guardrails: consent (T10), embeddings-only (T2/T6 store only vectors+name), wipe controls (T10), ENROLL_SECRET (T6/T7). Parity: detection+embedding (T8/T9), euclidean+threshold (T3), 5-sample enroll (T10), rolling-30 FPS (T4/T9), overlay colors+labels (T9).
- **Placeholders:** none — every code step has full code; T13 README content is described by required sections (acceptable for a docs task).
- **Type consistency:** `Person`/`Match`/`DetectedFace` (T2) used identically across matcher (T3), API (T6/T7), CameraView (T9), list (T10). `CameraHandle` defined in T9 and consumed in T11. `getHuman`/`currentBackend` defined T8, used T9.
