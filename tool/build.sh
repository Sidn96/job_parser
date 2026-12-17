#!/usr/bin/env bash
# Builds Job Radar into dist/, ready for chrome://extensions → "Load unpacked".
#
#   tool/build.sh               analyze + test everything, then build
#   tool/build.sh --skip-tests  build only
#
# Needs `dart` and `flutter` on PATH (or FLUTTER_ROOT pointing at the SDK).
# Fails on the first error.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST="$ROOT/dist"
RUN_TESTS=1
for arg in "$@"; do
  case "$arg" in
    --skip-tests) RUN_TESTS=0 ;;
    -h|--help) sed -n '2,9p' "$0"; exit 0 ;;
    *) echo "Unknown option: $arg" >&2; exit 2 ;;
  esac
done

if [[ -n "${FLUTTER_ROOT:-}" ]]; then
  export PATH="$FLUTTER_ROOT/bin:$PATH"
fi
for tool in dart flutter; do
  command -v "$tool" >/dev/null || { echo "error: '$tool' not found on PATH (set FLUTTER_ROOT)" >&2; exit 1; }
done

step() { printf '\n\033[1m==> %s\033[0m\n' "$*"; }
fail() { echo "error: $*" >&2; exit 1; }

# 1. Dependencies, analysis, tests ------------------------------------------
step "Fetching dependencies"
(cd "$ROOT/packages/job_core" && dart pub get >/dev/null)
(cd "$ROOT/worker" && dart pub get >/dev/null)
(cd "$ROOT/popup" && flutter pub get >/dev/null)

if [[ $RUN_TESTS == 1 ]]; then
  step "job_core: analyze + test"
  (cd "$ROOT/packages/job_core" && dart analyze --fatal-infos && dart test)
  step "worker: analyze + test"
  (cd "$ROOT/worker" && dart analyze --fatal-infos && dart test)
  step "popup: analyze + test"
  (cd "$ROOT/popup" && flutter analyze --fatal-infos && flutter test)
fi

# 2. Compile ----------------------------------------------------------------
step "Compiling the service worker (dart2js -O2)"
mkdir -p "$ROOT/worker/build"
(cd "$ROOT/worker" && dart compile js -O2 bin/background.dart -o build/background.js)

step "Building the popup (Flutter web, CanvasKit bundled)"
(cd "$ROOT/popup" && flutter build web --release --no-web-resources-cdn --base-href /popup/)

# 3. Assemble dist/ ---------------------------------------------------------
step "Assembling dist/"
rm -rf "$DIST"
mkdir -p "$DIST/popup"
cp -R "$ROOT/extension/." "$DIST/"
cp "$ROOT/worker/build/background.js" "$DIST/background.js"
cp -R "$ROOT/popup/build/web/." "$DIST/popup/"

# Drop what an extension page never loads:
#  - Flutter's service worker (extension pages can't register one)
#  - skwasm and the generic CanvasKit build: Chrome ≥120 always takes the
#    canvaskit/chromium variant (it has Intl.v8BreakIterator/Segmenter)
#  - debug symbols and source-map references
(
  cd "$DIST/popup"
  rm -f flutter_service_worker.js version.json .last_build_id
  rm -f canvaskit/skwasm* canvaskit/canvaskit.js canvaskit/canvaskit.wasm
  find . -name '*.symbols' -delete
  sed -i.bak '/^\/\/# sourceMappingURL=/d' flutter.js && rm -f flutter.js.bak
)

# 4. Verify -----------------------------------------------------------------
step "Verifying dist/"
node - "$DIST" <<'JS'
const fs = require('fs');
const path = require('path');
const dist = process.argv[2];
const errors = [];
const exists = (p) => fs.existsSync(path.join(dist, p.split('#')[0]));

const manifest = JSON.parse(fs.readFileSync(path.join(dist, 'manifest.json'), 'utf8'));
if (manifest.manifest_version !== 3) errors.push('manifest_version must be 3');
const referenced = [
  manifest.background.service_worker,
  manifest.action.default_popup,
  manifest.options_page,
  ...Object.values(manifest.icons),
  ...Object.values(manifest.action.default_icon),
];
for (const f of referenced) if (!exists(f)) errors.push(`missing ${f}`);
for (const f of ['popup/main.dart.js', 'popup/flutter_bootstrap.js',
  'popup/canvaskit/chromium/canvaskit.js', 'popup/canvaskit/chromium/canvaskit.wasm']) {
  if (!exists(f)) errors.push(`missing ${f}`);
}

// MV3 CSP: no inline scripts or handlers on extension pages.
const html = fs.readFileSync(path.join(dist, 'popup/index.html'), 'utf8');
for (const m of html.matchAll(/<script\b([^>]*)>([\s\S]*?)<\/script>/g)) {
  if (!/\bsrc=/.test(m[1]) || m[2].trim()) errors.push(`inline script: ${m[0].slice(0, 80)}`);
}
if (/\son[a-z]+\s*=/i.test(html)) errors.push('inline event handler in index.html');
if (!html.includes('<base href="/popup/">')) errors.push('base href is not /popup/');

// No eval / new Function in our own bundles.
for (const f of ['background.js', 'popup/main.dart.js', 'popup/flutter.js', 'popup/flutter_bootstrap.js']) {
  const js = fs.readFileSync(path.join(dist, f), 'utf8');
  if (/\beval\s*\(|new Function\s*\(/.test(js)) errors.push(`eval/new Function in ${f}`);
}
// The service worker is a classic script (no "type": "module").
const bg = fs.readFileSync(path.join(dist, 'background.js'), 'utf8');
if (/^\s*(import|export)\s/m.test(bg)) errors.push('background.js contains ES module syntax');

if (errors.length) { console.error(errors.map((e) => '  - ' + e).join('\n')); process.exit(1); }
console.log('  manifest, files, CSP and bundle checks passed');
JS

# 5. Report -----------------------------------------------------------------
step "Done"
bytes=$(find "$DIST" -type f -exec stat -f %z {} + 2>/dev/null | awk '{s+=$1} END {print s}' \
  || find "$DIST" -type f -printf '%s\n' | awk '{s+=$1} END {print s}')
printf '  dist/ %s files, %.1f MB unpacked\n' "$(find "$DIST" -type f | wc -l | tr -d ' ')" "$(echo "$bytes / 1048576" | bc -l)"
printf '  background.js %s KB, main.dart.js %s KB\n' \
  "$(( $(wc -c < "$DIST/background.js") / 1024 ))" "$(( $(wc -c < "$DIST/popup/main.dart.js") / 1024 ))"
echo "  Load it: chrome://extensions → Developer mode → Load unpacked → $DIST"
