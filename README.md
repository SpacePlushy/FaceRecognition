# FaceRecognition

A native macOS face detection and recognition app, built in Swift on Apple's **Vision** framework. Runs hardware-accelerated on the Apple Neural Engine.

Target hardware: Mac mini M4 / 24 GB, macOS 14+, Xcode 16 / Swift 5.10+.

## Status

Planning complete — see [`PLAN.md`](./PLAN.md). Implementation is staged:

- **Stage 1** — Live face *detection*: webcam preview with bounding boxes + FPS counter.
- **Stage 2** — *Recognition*: enroll specific people and label them in the live feed.

## Goal

Compare how different programming approaches handle a computer-vision task on a small device. Track 1 (this repo) is the native-Apple path; later tracks will reimplement the same pipeline in Python and JS for a cross-language benchmark.

## Build & run

```bash
brew install xcodegen           # one-time
cd ~/Desktop/FaceRecognition
xcodegen generate               # produces FaceRecognition.xcodeproj
open FaceRecognition.xcodeproj  # then Cmd+R in Xcode
```

First launch prompts for camera permission.

## Architecture

See [`PLAN.md`](./PLAN.md) for the full design, file layout, XcodeGen spec, and verification checklists for each stage.
