# FaceRecognition

A native macOS face detection and recognition app, built in Swift on Apple's **Vision** framework. Runs hardware-accelerated on the Apple Neural Engine.

Target hardware: Mac mini M4 / 24 GB, macOS 14+, Xcode 16 / Swift 5.10+.

## Status

Stage 1 (detection) and Stage 2 (enrollment + recognition) are implemented and ready for hardware verification. See [`PLAN.md`](./PLAN.md) for design notes and the per-stage verification checklists.

## Goal

Compare how different programming approaches handle a computer-vision task on a small device. Track 1 (this repo) is the native-Apple path; later tracks will reimplement the same pipeline in Python and JS for a cross-language benchmark.

## Build & run

```bash
open FaceRecognition.xcodeproj   # then Cmd+R in Xcode
```

To regenerate the Xcode project from `project.yml`:

```bash
brew install xcodegen            # one-time
xcodegen generate
```

**First launch on a new Mac:** if Xcode prompts to accept its license, run `sudo xcodebuild -license` once, then build. The app itself will prompt for camera permission the first time it runs.

## Using the app

- The live preview shows the default camera (built-in FaceTime HD on a MacBook). Use the camera menu in the toolbar to switch.
- Detected faces get green bounding boxes. FPS and face count are in the toolbar.
- **Enroll** in the toolbar captures 5 samples of the current face (look slightly different each capture), prompts for a name, and persists to `~/Library/Containers/io.palmisano.FaceRecognition/Data/Library/Application Support/FaceRecognition/faces.json`.
- Enrolled faces are labeled in the live feed with their name and the embedding distance (e.g. `Frank  d=0.34`). Unrecognized faces show as orange `Unknown`.
- The **Threshold** slider at the bottom tunes how strict matching is — lower = stricter (fewer false positives, more "Unknown"); higher = looser. Default `0.60`; tune empirically.
- The **Enrolled** toolbar button opens a list to inspect or remove people.

## Architecture

See [`PLAN.md`](./PLAN.md) for the full design, file layout, XcodeGen spec, and verification checklists for each stage.
