# FaceRecognition Web (Track 3 / JS) — Design Spec

**Date:** 2026-05-29
**Status:** Approved (design); ready for implementation planning
**Author:** Frank Palmisano (with Claude)

## Context

`FaceRecognition` is a native macOS SwiftUI app (Track 1 of a 3-track cross-language
computer-vision benchmark: Swift / Python / JS). It does live webcam **face detection**
(Stage 1) and **enrollment + recognition** (Stage 2) on Apple's Vision framework /
Neural Engine. `PLAN.md` stretch goal #3 explicitly names "JS (face-api.js in browser)"
as the JS track.

This spec defines **Track 3 (JS): a web app deployed to Vercel** that mirrors the Swift
pipeline stage-for-stage and runs the ML entirely in the browser. It is both "make this a
website" and "build the JS benchmark track" — one deliverable.

The current ML stack is Apple-only (`VNDetectFaceRectanglesRequest`,
`VNGenerateImageFeaturePrintRequest`, `AVCaptureSession`) and has **no browser equivalent**,
so the pipeline is reimplemented with browser-native APIs and a JS ML library. The pure
algorithm (`FaceStore`: euclidean distance, min-distance-across-samples, threshold gating,
JSON persistence) ports almost verbatim to TypeScript.

## Goals

- Full feature parity with the native app: live detection (boxes + face count + FPS),
  multi-sample enrollment, recognition with name/Unknown labels, live threshold slider,
  enrolled-people management (remove / clear all).
- Deploy to the user's Vercel account; reachable at a public HTTPS URL.
- Server-side persistence of enrolled embeddings (user decision), shared across visitors.
- Preserve cross-track benchmark comparability: identical pipeline shape, input resolution
  (1280×720), 5-sample enrollment, min-distance euclidean matching, and the rolling-30-frame
  FPS metric. Document what legitimately differs (embedding model, absolute threshold).

## Non-goals

- Matching the Swift app's absolute distance numbers or `0.6` threshold (different embedding
  space — retuned per track by design).
- Server-side vector search / pgvector (matching is client-side; N is tiny).
- Authentication / user accounts (open demo by design; see Guardrails).
- Mobile-optimized performance tuning beyond "it works on mobile Safari."
- Web Worker / OffscreenCanvas inference offload in v1 (documented future optimization).

## Tech stack

- **Framework:** Next.js (App Router) + TypeScript, deployed on Vercel.
- **Styling:** Tailwind CSS. Clean dark UI echoing the native app's toolbar + overlay.
- **In-browser ML:** `@vladmandic/human` (v3.3.x, actively maintained). Single library for
  detection + 1024-d face descriptor + euclidean match. Backend WebGPU → WebGL → WASM
  fallback. Models self-hosted under `/public/models` (same-origin, no CORS risk).
- **Server:** Next.js Route Handlers under `app/api/`.
- **Database:** Neon Postgres via the Vercel Marketplace integration. Access with
  `@neondatabase/serverless` (HTTP `neon()` tagged-template — no connection pool, ideal for
  serverless). Embeddings stored as `JSONB`.

### Why these choices (from research, 2026-05-29)

- `@vladmandic/human` is the only maintained library that bundles detection **and** a
  recognition embedding **and** a euclidean matcher. `@vladmandic/face-api` (128-d, closer
  numeric analog) was archived read-only 2025-02-05 — rejected for a 2026 build.
- Neon + JSONB mirrors `faces.json` 1:1 and round-trips `float[][]` losslessly. pgvector is
  unnecessary because the server never computes distances.
- HTTP `neon()` driver avoids the classic serverless connection-exhaustion problem.

## Pipeline parity (Swift → Web)

| Swift (Track 1) | Web (Track 3) |
|---|---|
| `VNDetectFaceRectanglesRequest` | Human BlazeFace face detector |
| `VNGenerateImageFeaturePrintRequest` → embedding | Human face descriptor (1024-d Float32) |
| `EmbeddingService` crop w/ 20% margin | Human handles crop/align internally; gate on face size/score |
| `FaceStore.euclideanDistance` | `matcher.ts` euclidean (identical formula) |
| `FaceStore.match` (min distance across all samples, accept if ≤ threshold) | identical, in TS |
| 5-sample enrollment, case-insensitive name merge | identical |
| `faces.json` on disk `[{id,name,embeddings:[[Float]]}]` | Neon `people(id,name,embeddings jsonb)` |
| `AVCaptureSession` 1280×720 | `getUserMedia` 1280×720 |
| `VisionPipeline.processedFPS` rolling-30 | identical rolling-30 formula |
| `FaceOverlayLayer`: green known / orange Unknown / `name d=0.34` | identical Canvas overlay |
| `matchThreshold` slider (default 0.6) | slider, default retuned for Human's space |

## Architecture

```
┌──────────────────── Browser (client) ─────────────────────┐
│  CameraView ("use client", dynamic import ssr:false)       │
│   getUserMedia → <video> (CSS scaleX(-1) mirror)           │
│        │ requestVideoFrameCallback loop (busy-flag,         │
│        │   rAF fallback for Firefox)                        │
│        ▼                                                    │
│   Human.detect(video) ── boxes + 1024-d embeddings         │
│        │                                                    │
│        ▼  match locally vs in-memory enrolled cache         │
│   matcher.ts (euclidean + threshold) → Canvas overlay       │
│        ▲                          enroll: collect 5 samples │
│        │ hydrate cache                     │ POST           │
└────────┼───────────────────────────────────┼───────────────┘
         │ GET /api/people                    ▼
┌────────┴───────────── Vercel (server) ─────────────────────┐
│  Route Handlers app/api/people  (GET, POST, DELETE one,    │
│                                  DELETE all via /clear)     │
│        │  @neondatabase/serverless  neon(`...`)            │
│        ▼                                                    │
│  Neon Postgres: people(id uuid, name text, embeddings jsonb,│
│                        created_at timestamptz)             │
└────────────────────────────────────────────────────────────┘
```

### Components (client)

Each unit has one clear purpose, a defined interface, and is independently testable.

- **`lib/matcher.ts`** (pure, no DOM/ML deps): `euclideanDistance(a,b)`,
  `match(embedding, people, threshold) → {name, distance} | null`. Direct port of
  `FaceStore.euclideanDistance` + `FaceStore.match`. Fully unit-tested (mirror of
  `FaceStoreTests.swift`).
- **`lib/human.ts`**: lazy singleton that constructs + loads the `Human` instance with the
  face-only config (detector + mesh + description enabled; body/hand/gesture/emotion/iris
  off). Exposes `detect(video)` and `warmup()`. Browser-only.
- **`lib/fps.ts`**: rolling-window FPS (window=30), identical formula to
  `VisionPipeline.recordFrameAndComputeFPS`.
- **`lib/api.ts`**: typed client for `/api/people` (list, enroll, removeOne, clearAll),
  carrying the optional enroll secret header.
- **`components/CameraView.tsx`**: owns camera lifecycle (getUserMedia, device switching,
  cleanup), the rVFC inference loop (busy-flag frame dropping), the Canvas overlay
  (mirroring-aware coordinate mapping, devicePixelRatio, green/orange boxes + labels), and
  the in-memory enrolled cache. Dynamic-imported with `ssr:false`.
- **`components/EnrollSheet.tsx`**: captures 5 valid samples (gated on face size/score),
  progress bar, consent checkbox, name input, POSTs, triggers cache refetch.
- **`components/EnrolledList.tsx`**: lists people; remove one / clear all.
- **`components/Controls.tsx`**: threshold slider, recognition toggle, camera picker, FPS +
  face-count readout (toolbar parity).

### Server / API

`app/api/people/route.ts`:
- `GET` → `SELECT id, name, embeddings FROM people ORDER BY created_at` → `Person[]`.
- `POST {name, embeddings:number[][], secret?}` → consent + (optional) `ENROLL_SECRET`
  check → upsert by case-insensitive name (append embeddings if name exists, else insert).
- `DELETE /api/people/[id]/route.ts` → delete one.
- `DELETE /api/people/clear/route.ts` (or `?all=1`) → clear all (gated by `ENROLL_SECRET`
  when set).

Validation: reject non-`number[][]` embeddings; reject empty names; cap payload size.

### Data model & DB

```sql
CREATE TABLE IF NOT EXISTS people (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name        text NOT NULL,
  embeddings  jsonb NOT NULL,           -- number[][]
  created_at  timestamptz NOT NULL DEFAULT now()
);
```

Migration via a `scripts/init-db.mjs` run once with `DATABASE_URL` (idempotent
`CREATE TABLE IF NOT EXISTS`).

### Data flow

1. Mount → `GET /api/people` → cache `Person[]` in a ref → matching is local thereafter.
2. Each frame: `human.detect(video)` → for each face, `match(embedding, cache, threshold)`
   → draw box (green+name+distance, or orange "Unknown"). Update FPS + face count.
3. Enroll: collect 5 embeddings of the current face → consent → `POST` → on success refetch
   `GET /api/people` → re-cache.
4. Remove / clear → `DELETE` → refetch.
5. Refetch also on `visibilitychange` (tab refocus), since the set is shared across visitors.

## Privacy & guardrails

Server-side biometric storage on a public URL needs deliberate guardrails. User chose the
**open demo** posture:

- Store **only** the derived embedding vectors + display name. Never store raw images/frames.
- One-time **consent checkbox** required before the first enroll ("I consent to storing a
  face descriptor for this demo; anyone can view/delete it").
- Visible **Remove person** and **Clear all** controls (parity with native `remove` /
  `removeAll`).
- Optional **`ENROLL_SECRET`** env var: unset = open demo (default); set = enroll/delete
  require a passphrase. Wired now, off by default.
- README notes the biometric-data consideration and the demo's shared/open nature.

## Benchmark comparability

**Held constant across Swift / Python / JS tracks:** detection→embed→nearest-neighbor
pipeline shape; input ~1280×720 @ ~30fps target; 5 samples per person; min-euclidean across
samples; accept if distance ≤ threshold; rolling-30 "frames actually processed" FPS metric;
green/orange/`name d=` overlay semantics.

**Legitimately differs (documented):** embedding model (Vision feature print vs Human 1024-d
FaceRes) and therefore the absolute distance scale + tuned threshold value; runtime
(Neural Engine vs WebGPU/WASM) and therefore absolute FPS. Compare *relative* separation /
ROC and FPS, **not** absolute distance numbers. Captured in `README.md` (benchmark notes).

## Error handling

- **No camera / permission denied:** clear in-UI message + retry; never a blank feed.
- **Model load failure / slow cold load:** gated "loading model…" state with progress; live
  feed only starts when Human is ready.
- **WebGPU unavailable:** automatic fallback to WebGL then WASM (Human handles; backend set
  explicitly and surfaced in UI).
- **Embedding unavailable for a frame** (tiny/non-frontal face): draw detection box without a
  label rather than erroring; enrollment gates on face size/score before counting a sample.
- **API/DB errors:** surfaced as non-blocking toasts; recognition keeps running on the cached
  set. Neon cold-start latency only affects the one-time hydrate/enroll, not per-frame match.
- **SSR safety:** all camera/ML/`window` access is client-only (`"use client"` +
  `dynamic(..., {ssr:false})`); touched only inside `useEffect`.
- **Resource leaks:** `ImageBitmap`/`VideoFrame` closed each frame; tracks stopped + srcObject
  cleared on unmount; old track stopped before switching cameras.

## Testing strategy

- **Unit (Vitest):** `lib/matcher.ts` — port of `FaceStoreTests.swift` (euclidean metric,
  threshold accept/reject, min-distance-across-samples, case-insensitive merge,
  mismatched-length guard). `lib/fps.ts` rolling-window math.
- **API:** route handlers against a disposable Neon branch / local Postgres — enroll → list
  → delete → clear round-trips; validation rejects malformed embeddings; secret gate when set.
- **Manual on-device:** the PLAN.md Stage 1 / Stage 2 checklists, adapted: feed appears, box
  tracks face, multi-face, FPS readout, enroll 5 samples, recognized with low distance,
  Unknown for a stranger, persists across reload (now via DB), threshold slider trades
  false-pos/neg.

## Deployment (executed by Claude)

1. Scaffold + implement + pass local unit tests.
2. `vercel link` (create/link project on the user's account).
3. Provision Neon via Vercel Marketplace — CLI (`vercel install neon` /
   `vercel integration add neon`) first; fall back to driving the dashboard in Chrome
   (Playwright) for the click-through. Confirm `DATABASE_URL` injected.
4. `vercel env pull .env.local`; run `scripts/init-db.mjs` to create the table.
5. `vercel deploy` (preview) → smoke test → `vercel deploy --prod`.
6. Verify the live URL: page renders, models load, `/api/people` works end-to-end; camera as
   far as headless/Playwright allows; hand the user the URL + the on-device checklist.

## File layout (target)

```
web/                              # Next.js app (keeps Swift app at repo root intact)
├── app/
│   ├── layout.tsx  page.tsx  globals.css
│   └── api/people/
│       ├── route.ts             # GET, POST
│       ├── [id]/route.ts        # DELETE one
│       └── clear/route.ts       # DELETE all
├── components/ CameraView EnrollSheet EnrolledList Controls
├── lib/ matcher.ts human.ts fps.ts api.ts db.ts types.ts
├── public/models/               # self-hosted Human model files
├── scripts/init-db.mjs
├── __tests__/ matcher.test.ts fps.test.ts
├── package.json  tsconfig.json  next.config.ts  tailwind  vitest.config.ts
└── .env.local                   # gitignored (DATABASE_URL, ENROLL_SECRET?)
```

The Next.js app lives under `web/` so the existing Swift Track 1 stays untouched at the repo
root. Vercel's project root is set to `web/`.

## Future work (out of scope for v1)

- Web Worker + OffscreenCanvas inference offload for smoother 30fps under load.
- Swap Human's FaceRes for an ArcFace ONNX model via `transformers.js` (parity with PLAN.md
  stretch goal #1 "real face model").
- Liveness / blink gate (PLAN.md stretch goal #4).
- SSE/poll to push shared-set changes to other open clients in real time.
