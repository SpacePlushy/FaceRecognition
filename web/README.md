# FaceRecognition — Web (Track 3 / JS)

The **JS track** of the Swift / Python / JS cross-language computer-vision benchmark.
A Next.js app that runs face **detection + recognition entirely in the browser**
(`@vladmandic/human`) and persists enrolled face descriptors in **Neon Postgres**.

It mirrors the native macOS Swift app (Track 1, at the repo root): live detection with
bounding boxes + FPS, 5-sample enrollment, nearest-embedding recognition by Euclidean
distance with a tunable threshold, and a green/orange `name d=0.34` overlay.

See the design spec and plan:
- [`../docs/superpowers/specs/2026-05-29-facerecognition-web-design.md`](../docs/superpowers/specs/2026-05-29-facerecognition-web-design.md)
- [`../docs/superpowers/plans/2026-05-29-facerecognition-web.md`](../docs/superpowers/plans/2026-05-29-facerecognition-web.md)
- Swift track design: [`../PLAN.md`](../PLAN.md)

## Stack

- **Next.js 16** (App Router, TypeScript) + **Tailwind CSS v4**
- **`@vladmandic/human`** — in-browser detection + 1024-d face descriptor + Euclidean match
  (WebGPU → WebGL → WASM). Models self-hosted under `public/models/`.
- **Neon Postgres** via the Vercel Marketplace, accessed with `@neondatabase/serverless`
  (HTTP driver, no connection pool). Embeddings stored as `jsonb`.
- **Vitest** for the pure matcher/FPS logic.

## Architecture

The DB is the source of truth for enrolled faces, but **matching happens client-side per
frame**: on load the browser fetches the enrolled set into memory (`GET /api/people`) and
runs the Euclidean matcher locally each frame — no per-frame server round-trips. Enrollment
`POST`s the 5 sample descriptors to the server, then the cache is refetched.

```
getUserMedia → <video> → Human.detect() → match() vs in-memory cache → canvas overlay
                                              ▲ hydrate            │ enroll
                                  GET /api/people          POST /api/people → Neon
```

Key files:
- `lib/matcher.ts` — Euclidean distance + threshold match (port of Swift `FaceStore`)
- `lib/fps.ts` — rolling-30 FPS (port of Swift `VisionPipeline`)
- `lib/human.ts` — lazy Human singleton
- `lib/db.ts` + `app/api/people/**` — Neon-backed CRUD
- `components/CameraView.tsx` — camera lifecycle, inference loop, mirror-aware overlay

## Local development

```bash
cd web
npm install
npm run models        # copy Human face models into public/models (run once)
npm test              # unit tests (matcher + fps)

# Database (after the Vercel project + Neon are provisioned — see Deploy):
vercel env pull .env.local
npm run db:init       # idempotent CREATE TABLE people

npm run dev           # http://localhost:3000  (camera needs https or localhost)
```

`getUserMedia` requires a secure context — `localhost` and any Vercel `https` URL qualify.

## Deploy (Vercel + Neon)

```bash
cd web
vercel link                       # create/link the project (root = web/)
vercel install neon               # provision Neon Postgres (or via the dashboard Storage tab)
vercel env pull .env.local        # pull DATABASE_URL locally
npm run db:init                   # create the table
vercel deploy                     # preview
vercel deploy --prod              # production
```

Optional: set `ENROLL_SECRET` in the Vercel project env to require a passphrase for
enroll/delete. With it unset, the demo is open (anyone can enroll into the shared set).
On the client, store the passphrase once: `localStorage.setItem('enrollSecret', '…')`.

## Benchmark notes (cross-track comparability)

This track is meant to be compared against the Swift (Track 1) and Python (Track 2) tracks.

**Held constant across tracks** (so comparisons are meaningful):
- Pipeline shape: detect → per-face embedding → nearest-neighbour by **Euclidean** distance.
- Input resolution target **1280×720**, ~30 fps.
- **5 samples** per enrolled person; match = **minimum distance across all of a person's
  samples**; accept if `distance ≤ threshold`, else `Unknown`.
- FPS metric: **frames actually processed**, over a **rolling window of 30** timestamps
  (`(n-1) / Δt`), identical to `VisionPipeline.recordFrameAndComputeFPS`.
- Overlay semantics: green = known, orange = `Unknown`, label `name  d=<distance>`.

**Legitimately differs (by design — record these per run):**
- **Embedding model:** Swift uses Apple Vision `VNGenerateImageFeaturePrint` (generic, not
  face-tuned); this track uses Human's FaceRes **1024-d** descriptor. Different vector spaces.
- **Threshold:** because the spaces differ, the Swift default `0.6` does **not** transfer.
  Tune the slider empirically for this model and **report the value used**. The slider default
  here is a starting point, not a calibrated constant.
- **Runtime:** Apple Neural Engine vs browser WebGPU/WebGL/WASM → absolute FPS is not directly
  comparable across hardware/runtime; compare *relative* throughput and recognition
  separation (ROC), not absolute distance numbers.

## Privacy

Only numeric face **descriptors** and a display name are stored — never images or video
frames. The store is a shared demo database; enrollment requires an on-screen consent
checkbox, and "Enrolled → Clear all" wipes it. Face embeddings are biometric-adjacent data;
treat the deployed demo accordingly.
