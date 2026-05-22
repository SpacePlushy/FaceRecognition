# FaceRecognition — Project Plan

## Context

Frank wants to explore face detection / recognition on a Mac mini (M4, 24 GB) to compare how different programming approaches handle a computer-vision task on a small device. After discussing options, the chosen first track is:

- **Language / framework:** Swift + Apple's **Vision** framework (native macOS, hardware-accelerated on the Neural Engine)
- **End goal:** Recognize *specific people* (not just detect faces)
- **Cadence:** Build **Stage 1 (live detection)** first, verify it on hardware, then add **Stage 2 (enrollment + recognition)**
- **Project gen:** Use **XcodeGen** so the `.xcodeproj` is reproducible from a YAML file

Hardware confirmed: M4, 24 GB RAM, Xcode 16 / Swift 6.3, two cameras available (Logitech MX Brio + iPhone Continuity Camera). Project lives at `~/Desktop/FaceRecognition/`.

---

## Architecture overview

```
┌─────────────────────────────────────────────────────────┐
│  SwiftUI App  (FaceRecognitionApp)                      │
│                                                          │
│  ┌────────────────┐    ┌──────────────────────────────┐ │
│  │  ContentView   │────│  CameraPreviewView (NSView)  │ │
│  │  (controls,    │    │  AVCaptureVideoPreviewLayer  │ │
│  │   FPS, status) │    └──────────────────────────────┘ │
│  └────────┬───────┘              ▲                       │
│           │                      │ overlay (CALayer)     │
│           ▼                      │                       │
│  ┌──────────────────────────────────────────────────┐   │
│  │  CameraSession (AVCaptureSession owner)           │   │
│  │  - lists devices                                  │   │
│  │  - delivers CVPixelBuffer frames → VisionPipeline │   │
│  └──────────────────────────────────────────────────┘   │
│                          │                               │
│                          ▼                               │
│  ┌──────────────────────────────────────────────────┐   │
│  │  VisionPipeline                                    │   │
│  │  Stage 1: VNDetectFaceRectanglesRequest            │   │
│  │  Stage 2: + VNGenerateImageFeaturePrintRequest     │   │
│  │           + cosine-similarity match vs FaceStore   │   │
│  └──────────────────────────────────────────────────┘   │
│                          │                               │
│                          ▼  (Stage 2 only)               │
│  ┌──────────────────────────────────────────────────┐   │
│  │  FaceStore                                         │   │
│  │  - JSON on disk: [{name, embeddings:[Float]…}]    │   │
│  │  - enroll(name, samples) / match(embedding)       │   │
│  └──────────────────────────────────────────────────┘   │
└─────────────────────────────────────────────────────────┘
```

Key decisions:

- **AVFoundation** for capture (not `ImageCaptureCore` or screen-grab) — gives us a `CVPixelBuffer` stream we can feed straight to Vision with no copy.
- **Vision** for detection because it's hardware-accelerated and doesn't need a model file.
- **`VNGenerateImageFeaturePrintRequest`** for Stage-2 embeddings as the **first** embedding source: zero setup, ships with the OS, returns a `VNFeaturePrintObservation` that supports `computeDistance(_:to:)`. It's not face-tuned, but for a handful of enrolled people it's accurate enough and proves the pipeline. The upgrade path (drop in a Core ML face model) only changes the embedding step.
- **JSON on disk** for the enrollment store. Avoids Core Data complexity; this is exploration code, not a product.

---

## Stage 1 — Live face detection

**Goal:** webcam feed on screen with green boxes around detected faces and an FPS counter, running on the M4's Neural Engine.

### File layout

```
~/Desktop/FaceRecognition/
├── PLAN.md                    ← this file
├── README.md                  ← build/run instructions
├── project.yml                ← XcodeGen spec
├── .gitignore
└── Sources/
    └── FaceRecognition/
        ├── FaceRecognitionApp.swift     ← @main, Scene
        ├── ContentView.swift            ← top-level SwiftUI view
        ├── CameraPreviewView.swift      ← NSViewRepresentable wrapping AVCaptureVideoPreviewLayer + overlay CALayer
        ├── CameraSession.swift          ← AVCaptureSession + AVCaptureVideoDataOutput delegate
        ├── VisionPipeline.swift         ← runs VNDetectFaceRectanglesRequest, publishes [DetectedFace]
        ├── DetectedFace.swift           ← model: id, boundingBox (normalized), name?, confidence
        ├── FaceOverlayLayer.swift       ← CALayer that draws boxes + labels
        └── Info.plist                   ← NSCameraUsageDescription, etc.
```

### XcodeGen spec (`project.yml`)

```yaml
name: FaceRecognition
options:
  bundleIdPrefix: io.palmisano
  deploymentTarget:
    macOS: "14.0"
settings:
  SWIFT_VERSION: "5.10"
  MACOSX_DEPLOYMENT_TARGET: "14.0"
targets:
  FaceRecognition:
    type: application
    platform: macOS
    sources: [Sources/FaceRecognition]
    info:
      path: Sources/FaceRecognition/Info.plist
      properties:
        NSCameraUsageDescription: "FaceRecognition uses the webcam to detect and recognize faces locally on this device."
        LSApplicationCategoryType: public.app-category.developer-tools
    entitlements:
      path: Sources/FaceRecognition/FaceRecognition.entitlements
      properties:
        com.apple.security.app-sandbox: true
        com.apple.security.device.camera: true
```

### Stage-1 behavior

1. On launch, request camera permission (`AVCaptureDevice.requestAccess(for: .video)`).
2. Build a picker of available `AVCaptureDevice`s (MX Brio + iPhone Camera). Default to the first non-virtual one.
3. Configure a session at 1280×720 / 30 fps.
4. Attach two outputs:
   - `AVCaptureVideoPreviewLayer` for display (zero-cost preview)
   - `AVCaptureVideoDataOutput` on a dedicated dispatch queue for frame analysis
5. In the data-output delegate, run a `VNDetectFaceRectanglesRequest` per frame against the `CVPixelBuffer`. Throttle if needed (e.g., every other frame) — but on M4 we likely don't need to.
6. Publish results to `@Published var faces: [DetectedFace]` on the main actor.
7. `FaceOverlayLayer` draws normalized boxes mapped to the preview layer's coordinate space (Vision uses bottom-left origin, AppKit top-left — needs a flip).
8. Show FPS (frames *processed* by Vision, not just displayed) and detected-face count in the toolbar.

### Stage-1 verification

- App launches, prompts for camera permission once
- Live preview shows your face
- Green box tracks your face when you move
- Multiple faces in frame → multiple boxes
- FPS counter reads ≥ 25 (expected: 30 on M4)
- No accumulating memory in Activity Monitor over 60 s
- Switching cameras in the picker swaps the feed cleanly

---

## Stage 2 — Enrollment + recognition

**Goal:** label each detected face with a name (or "Unknown") based on a small enrolled set.

### Additions

- `FaceStore.swift` — load/save `~/Library/Application Support/FaceRecognition/faces.json`. Each entry: `{ id: UUID, name: String, embeddings: [[Float]] }`. Storing multiple embeddings per person improves match robustness — we take the minimum distance across them.
- `EmbeddingService.swift` — given a `CVPixelBuffer` + face bounding box: crop to face region (with ~20% margin), run `VNGenerateImageFeaturePrintRequest`, return the `VNFeaturePrintObservation`. Persist embeddings as `[Float]` via the observation's `data` property.
- Enrollment sheet — button "Enroll new face" → captures 5 frames over ~3 s while the user looks at the camera → asks for a name → saves.
- Matching — for each frame's detected face, generate embedding, compute distance to every enrolled embedding, take the nearest. If distance ≤ `threshold` (start at `0.6`, tune empirically), label with name; else "Unknown".
- UI — overlay shows the name and the distance score next to each box. Settings pane exposes the threshold slider so the value can be tuned live.

### Stage-2 verification

- Enroll yourself (5 captures). Box now labels you by name with a low distance score.
- Point camera at a photo of a different person on a phone → "Unknown" (or at least clearly higher distance).
- Enroll a second person; both are recognized correctly when in frame together.
- Quit and relaunch → enrollments persist.
- Threshold slider visibly trades false-positive vs false-negative behavior.

---

## Stretch goals (not Stage 1 or 2 — captured here so we don't forget)

1. **Swap to a real face-recognition model.** Convert FaceNet or ArcFace to Core ML via `coremltools`, drop the `.mlmodel` into the project, replace `VNGenerateImageFeaturePrintRequest` with `VNCoreMLRequest`. Expect a large accuracy jump.
2. **Add landmarks.** `VNDetectFaceLandmarksRequest` gives eyes/nose/mouth + head pose. Useful for "is the user looking at the camera" gating during enrollment.
3. **Cross-language benchmark.** Per the original goal ("explore different ways"), build the same pipeline in Python (OpenCV Haar, MediaPipe, face_recognition) and JS (face-api.js in browser) and benchmark FPS + CPU/ANE usage on the same input. Good portfolio artifact for QA/validation roles.
4. **Liveness check.** Cheap version: require a blink (Vision can detect eye open/closed via landmarks) before accepting a match. Defeats photo-of-a-face attacks.

---

## Build & run instructions (for `README.md`)

```bash
brew install xcodegen           # one-time
cd ~/Desktop/FaceRecognition
xcodegen generate               # produces FaceRecognition.xcodeproj
open FaceRecognition.xcodeproj  # then Cmd+R in Xcode
```

First launch will prompt for camera permission. After granting, the preview should appear within ~1 s.

---

## Open questions for Frank

1. **Bundle ID prefix** — `io.palmisano` (matches your email domain), or something else?
2. **Code signing** — fine to run unsigned (Xcode's automatic signing with your personal team) for local use? No notarization needed.
3. **Camera default** — should we default to the MX Brio or the iPhone Continuity Camera?

These are all easy to change later; defaults above are reasonable.
