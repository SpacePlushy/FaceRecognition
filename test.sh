#!/usr/bin/env bash
#
# FaceRecognition — plug-and-play test + launch script.
#
# Run from anywhere; it cd's to its own directory first.
#
# Usage:
#   ./test.sh              # preflight → tests → build → launch (default)
#   ./test.sh tests        # preflight → tests only
#   ./test.sh build        # preflight → build only, no tests, no launch
#   ./test.sh run          # preflight → build → launch, skip tests
#   ./test.sh check        # preflight only (verify env is ready)
#   ./test.sh -h           # this help
#
# Preflight does, in order:
#   1. Confirms /Applications/Xcode.app exists.
#   2. Points xcode-select at Xcode.app (sudo) if it currently points at the
#      Command Line Tools.
#   3. Accepts the Xcode license (sudo) if not yet accepted.
#   4. Runs the Xcode first-launch installer (sudo) if needed.
#   5. Installs xcodegen via Homebrew if missing.
#   6. Regenerates FaceRecognition.xcodeproj from project.yml.
#
# Sudo prompts happen only if actually needed. Re-running on an already-set-up
# machine does no work and asks for no password.
#
# Build outputs (DerivedData) go to:
#   ~/Library/Caches/io.palmisano.FaceRecognition/DerivedData/
# This is outside ~/Desktop on purpose: if iCloud's "Desktop & Documents
# Folders" sync is on, the file-provider daemon attaches xattrs to new bundles
# inside ~/Desktop that codesign then refuses to sign. ~/Library is not synced.
# To wipe build cache: rm -rf ~/Library/Caches/io.palmisano.FaceRecognition

set -euo pipefail

# ── colors (only when stdout is a tty) ──────────────────────────────────────
if [[ -t 1 ]]; then
  BOLD=$'\e[1m'; DIM=$'\e[2m'; RED=$'\e[31m'; GRN=$'\e[32m'
  YLW=$'\e[33m'; BLU=$'\e[34m'; CLR=$'\e[0m'
else
  BOLD=''; DIM=''; RED=''; GRN=''; YLW=''; BLU=''; CLR=''
fi

step() { printf '\n%s==>%s %s%s%s\n' "$BLU" "$CLR" "$BOLD" "$1" "$CLR"; }
ok()   { printf '    %s✓%s %s\n' "$GRN" "$CLR" "$1"; }
info() { printf '    %s%s%s\n' "$DIM" "$1" "$CLR"; }
warn() { printf '    %s!%s %s\n' "$YLW" "$CLR" "$1"; }
die()  { printf '\n%s✗%s %s\n' "$RED" "$CLR" "$1" >&2; exit 1; }

# ── chdir to script location so relative paths work ─────────────────────────
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

MODE="${1:-all}"
case "$MODE" in
  all|tests|build|run|check) ;;
  -h|--help|help)
    # Print the leading comment block. `next` is load-bearing: without it,
    # sub() rewrites $0, and then the /^[^#]/ pattern fires on the *stripped*
    # line and we exit after a single print.
    awk '
      NR==1 && /^#!/ { next }
      /^# ?/ { sub(/^# ?/, ""); print; next }
      { exit }
    ' "$0"
    exit 0
    ;;
  *) die "Unknown mode: $MODE (try: all | tests | build | run | check | -h)" ;;
esac

LOG_DIR="$SCRIPT_DIR/build"
mkdir -p "$LOG_DIR"

# DerivedData lives OUTSIDE the repo. If the repo lives under ~/Desktop or
# ~/Documents with iCloud's "Desktop & Documents Folders" enabled (it is by
# default on most modern Macs), the iCloud file-provider daemon attaches
# com.apple.fileprovider.fpfs#P and com.apple.FinderInfo xattrs to every new
# directory it sees -- including the .xctest bundle xcodebuild creates during
# the test build. codesign then refuses to sign that bundle with:
#   "resource fork, Finder information, or similar detritus not allowed"
# ~/Library/ is not synced by iCloud, so putting DerivedData there is the
# durable fix. We pick a project-namespaced subdir so cleaning up is one
# `rm -rf ~/Library/Caches/io.palmisano.FaceRecognition`.
DERIVED_DATA="$HOME/Library/Caches/io.palmisano.FaceRecognition/DerivedData"
mkdir -p "$DERIVED_DATA"

# ────────────────────────────────────────────────────────────────────────────
# Preflight
# ────────────────────────────────────────────────────────────────────────────

step "Preflight 1/6: Xcode.app installed?"
XCODE_APP="/Applications/Xcode.app"
if [[ ! -d "$XCODE_APP" ]]; then
  die "Xcode.app not found at $XCODE_APP. Install Xcode from the App Store and re-run."
fi
ok "$XCODE_APP present"

step "Preflight 2/6: xcode-select points at Xcode.app?"
CURRENT_DEV_DIR="$(xcode-select -p 2>/dev/null || echo '')"
TARGET_DEV_DIR="$XCODE_APP/Contents/Developer"
if [[ "$CURRENT_DEV_DIR" != "$TARGET_DEV_DIR" ]]; then
  warn "Currently: $CURRENT_DEV_DIR"
  info "Switching to $TARGET_DEV_DIR (will prompt for sudo)…"
  sudo xcode-select -s "$TARGET_DEV_DIR"
  ok "xcode-select switched"
else
  ok "Already $TARGET_DEV_DIR"
fi

step "Preflight 3/6: Xcode license accepted?"
# `xcodebuild -version` is the cheapest way to test the license/first-launch state.
# It emits an obvious "license" or "first launch" string on stderr if not set up.
XCB_PROBE="$(xcodebuild -version 2>&1 || true)"
if echo "$XCB_PROBE" | grep -qi 'license'; then
  info "License not yet accepted. Accepting now (will prompt for sudo)…"
  sudo xcodebuild -license accept
  ok "License accepted"
elif echo "$XCB_PROBE" | grep -qi 'first launch'; then
  info "Xcode first launch not run. Running now (will prompt for sudo)…"
  sudo xcodebuild -runFirstLaunch
  ok "First-launch installer completed"
elif echo "$XCB_PROBE" | grep -q '^Xcode '; then
  ok "$(echo "$XCB_PROBE" | head -1)"
else
  die "Unexpected xcodebuild state: $XCB_PROBE"
fi

step "Preflight 4/6: Xcode first-launch components installed?"
# Even after license accept, the first-launch packages may still be pending.
# `xcodebuild -checkFirstLaunchStatus` returns non-zero in that case.
if ! xcodebuild -checkFirstLaunchStatus >/dev/null 2>&1; then
  info "First-launch components missing. Installing now (will prompt for sudo)…"
  sudo xcodebuild -runFirstLaunch
  ok "First-launch components installed"
else
  ok "First-launch components present"
fi

step "Preflight 5/6: xcodegen installed?"
if ! command -v xcodegen >/dev/null 2>&1; then
  warn "xcodegen not found"
  if command -v brew >/dev/null 2>&1; then
    info "Installing via Homebrew…"
    brew install xcodegen
    ok "xcodegen installed ($(xcodegen --version 2>&1 | head -1))"
  else
    die "Homebrew not found either. Install brew (https://brew.sh) or xcodegen manually, then re-run."
  fi
else
  ok "xcodegen $(xcodegen --version 2>&1 | head -1)"
fi

step "Preflight 6/6: regenerate FaceRecognition.xcodeproj"
xcodegen generate >/dev/null
ok "Project regenerated from project.yml"

if [[ "$MODE" == "check" ]]; then
  echo
  ok "Preflight complete. Environment is ready."
  info "Next: ./test.sh tests    (run XCTest suite)"
  info "      ./test.sh          (tests + build + launch app)"
  exit 0
fi

# ────────────────────────────────────────────────────────────────────────────
# Tests
# ────────────────────────────────────────────────────────────────────────────

run_tests() {
  step "Running XCTest suite"
  info "First xcodebuild invocation can take 30-60 s while the toolchain warms up."
  local log="$LOG_DIR/test-output.log"
  set +e
  xcodebuild test \
    -project FaceRecognition.xcodeproj \
    -scheme FaceRecognition \
    -destination "platform=macOS" \
    -configuration Debug \
    -derivedDataPath "$DERIVED_DATA" \
    > "$log" 2>&1
  local status=$?
  set -e
  if [[ $status -ne 0 ]]; then
    warn "xcodebuild test failed (exit $status). Last 40 lines of $log:"
    tail -40 "$log" | sed 's/^/      /'
    die "Tests failed. Full log: $log"
  fi
  # Pull the pass/fail summary out of the log
  local summary
  summary="$(grep -E '^Test Suite .*passed|^Test Suite .*failed|^\*\* TEST SUCCEEDED \*\*|^\*\* TEST FAILED \*\*|Executed [0-9]+ tests' "$log" | tail -10)"
  if [[ -n "$summary" ]]; then
    echo "$summary" | sed 's/^/    /'
  fi
  ok "Tests passed"
}

# ────────────────────────────────────────────────────────────────────────────
# Build
# ────────────────────────────────────────────────────────────────────────────

run_build() {
  step "Building FaceRecognition.app (Debug)"
  local log="$LOG_DIR/build-output.log"
  set +e
  xcodebuild build \
    -project FaceRecognition.xcodeproj \
    -scheme FaceRecognition \
    -destination "platform=macOS" \
    -configuration Debug \
    -derivedDataPath "$DERIVED_DATA" \
    > "$log" 2>&1
  local status=$?
  set -e
  if [[ $status -ne 0 ]]; then
    warn "Build failed (exit $status). Last 40 lines of $log:"
    tail -40 "$log" | sed 's/^/      /'
    die "Build failed. Full log: $log"
  fi
  ok "Build succeeded"
}

# ────────────────────────────────────────────────────────────────────────────
# Launch
# ────────────────────────────────────────────────────────────────────────────

run_launch() {
  step "Launching FaceRecognition.app"
  local app_path="$DERIVED_DATA/Build/Products/Debug/FaceRecognition.app"
  if [[ ! -d "$app_path" ]]; then
    die "App bundle not found at $app_path. Did the build run?"
  fi
  open "$app_path"
  ok "Launched"
  cat <<EOF

${BOLD}Hand-off checklist${CLR} — walk through these to verify the app on your hardware:

  ${BOLD}Stage 1 (detection)${CLR}
    1. Grant camera permission when macOS prompts.
    2. Live preview appears within ~1s.
    3. A green box tracks your face when you move.
    4. Two faces in frame → two boxes.
    5. FPS in the toolbar ≥ 25 (target 30 on M4).
    6. Switching camera from the toolbar swaps cleanly.
    7. Memory in Activity Monitor stays flat over 60 s.

  ${BOLD}Stage 2 (recognition)${CLR}
    1. Click ${BOLD}Enroll${CLR}. Vary your head angle across the 5 captures.
    2. Enter your name → ${BOLD}Save${CLR}.
    3. Your face is now labeled green with the embedding distance.
    4. Camera at a phone photo of someone else → labels ${BOLD}Unknown${CLR} (orange).
    5. Enroll a second person; both are recognized together.
    6. Quit and relaunch — enrollments persist.
    7. Threshold slider: lower → more "Unknown"; higher → more matches.

${DIM}If anything diverges from the above, note which step + what happened.${CLR}
EOF
}

case "$MODE" in
  all)
    run_tests
    run_build
    run_launch
    ;;
  tests)
    run_tests
    echo
    ok "Done. Run ./test.sh to also build and launch the app."
    ;;
  build)
    run_build
    APP="$DERIVED_DATA/Build/Products/Debug/FaceRecognition.app"
    echo
    ok "App at: $APP"
    info "Launch with: open \"$APP\""
    ;;
  run)
    run_build
    run_launch
    ;;
esac
