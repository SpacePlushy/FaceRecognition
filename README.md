# FaceRecognition

A native macOS face detection and recognition app, built in Swift on Apple's **Vision** framework. Runs hardware-accelerated on the Apple Neural Engine.

Target hardware: Mac mini M4 / 24 GB, macOS 14+, Xcode 16 / Swift 5.10+.

## Status

Stage 1 (detection) and Stage 2 (enrollment + recognition) are implemented and ready for hardware verification. See [`PLAN.md`](./PLAN.md) for design notes and the per-stage verification checklists.

## Goal

Compare how different programming approaches handle a computer-vision task on a small device. Track 1 (this repo) is the native-Apple path; later tracks will reimplement the same pipeline in Python and JS for a cross-language benchmark.

## Build & run

**Plug-and-play** — one command handles the whole flow (preflight, install xcodegen if missing, accept Xcode license if needed, regenerate the project, run tests, build, launch the app):

```bash
./test.sh
```

Sudo prompts happen only when actually needed — on a Mac that's already set up, the script asks for no password. Subcommands: `./test.sh tests` (tests only), `./test.sh build` (build, don't launch), `./test.sh run` (build + launch, skip tests), `./test.sh check` (preflight only). `./test.sh -h` for the full help.

**Manual path**, if you'd rather drive Xcode yourself:

```bash
open FaceRecognition.xcodeproj   # then Cmd+R in Xcode
```

To regenerate the Xcode project from `project.yml`:

```bash
brew install xcodegen            # one-time
xcodegen generate
```

**First launch on a new Mac:** if Xcode prompts to accept its license, run `sudo xcodebuild -license` once, then build. The app itself will prompt for camera permission the first time it runs. (`./test.sh` handles all of this automatically.)

## Using the app

- The live preview shows the default camera (built-in FaceTime HD on a MacBook). Use the camera menu in the toolbar to switch.
- Detected faces get green bounding boxes. FPS and face count are in the toolbar.
- **Enroll** in the toolbar captures 5 samples of the current face (look slightly different each capture), prompts for a name, and persists to `~/Library/Containers/io.palmisano.FaceRecognition/Data/Library/Application Support/FaceRecognition/faces.json`.
- Enrolled faces are labeled in the live feed with their name and the embedding distance (e.g. `Frank  d=0.34`). Unrecognized faces show as orange `Unknown`.
- The **Threshold** slider at the bottom tunes how strict matching is — lower = stricter (fewer false positives, more "Unknown"); higher = looser. Default `0.60`; tune empirically.
- The **Enrolled** toolbar button opens a list to inspect or remove people.

## Tests

A small XCTest suite covers `FaceStore` — the Euclidean distance metric, threshold matching, case-insensitive name handling, and JSON persistence round-trips (the parts most likely to silently regress).

In Xcode: open the project, hit **⌘U**.

From the command line:

```bash
xcodebuild test \
  -project FaceRecognition.xcodeproj \
  -scheme FaceRecognition \
  -destination "platform=macOS"
```

If `xcodebuild` errors with *"tool 'xcodebuild' requires Xcode"*, run `sudo xcode-select -s /Applications/Xcode.app/Contents/Developer`. If it errors with *"you have not agreed to the Xcode license"*, run `sudo xcodebuild -license` once.

## Verifying it works on the M4 (hand-off checklist)

The first time you sit down at the Mac mini, walk through these — they're the same checklists in [`PLAN.md`](./PLAN.md), restated inline here so you don't have to context-switch:

**Stage 1 (detection):**

1. Open `FaceRecognition.xcodeproj`, hit ⌘R.
2. Grant camera permission when prompted (once per install).
3. Live preview appears within ~1 s.
4. A green box tracks your face when you move.
5. Two faces in frame → two boxes.
6. The FPS readout in the toolbar reads ≥ 25 (target is 30 on M4).
7. Switching cameras from the toolbar swaps the feed cleanly.
8. Leave it running 60 s; memory in Activity Monitor stays flat (no slow growth).

**Stage 2 (recognition):**

1. Toggle **Recognition** on (it's on by default and persisted).
2. Click **Enroll** in the toolbar. Look at the camera, vary your head angle slightly across the 5 captures. The progress bar fills as samples land.
3. Enter your name → **Save**. The sheet dismisses.
4. Your face is now labeled green with the embedding distance (e.g. `Frank  d=0.34`).
5. Point the camera at a photo of someone else on a phone → should label **Unknown** in orange (or at least a clearly higher distance).
6. Enroll a second person. Both should be recognized correctly when in frame together.
7. Quit and relaunch the app. Enrollments persist.
8. Slide the threshold up and down: lower values force more faces to "Unknown"; higher values let more match. The default `0.60` is a starting point — tune empirically with VNFeaturePrint, which isn't face-tuned (see PLAN.md stretch goal #1 about swapping in a Core ML face model later).

If anything diverges from the above, note which step and what you saw, and we can iterate.

## Architecture

See [`PLAN.md`](./PLAN.md) for the full design, file layout, XcodeGen spec, and the original per-stage verification checklists.
