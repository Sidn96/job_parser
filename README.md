# Job Radar

A Chrome extension (Manifest V3) that fetches job listings from public feeds,
scores them **locally** against your skills, and shows ranked matches in a
popup. No backend, no accounts, no analytics, no AI/LLM calls, no remote code.

```
packages/job_core/  pure Dart: models, feed adapters, normalization, dedupe,
                    tokenizer, scoring, summaries, storage schema (unit-tested)
worker/             service worker (Dart → dart2js → background.js)
popup/              Flutter Web: toolbar popup + options page (#/settings)
extension/          manifest.json, icons
tool/               build.sh, chrome_check.mjs, icon/glyph generators
```

## Setup

Requirements: Flutter 3.24+ (Dart 3.5+), Node 18+ (only for the checks), and
Chrome 120+.

```bash
export FLUTTER_ROOT=/path/to/flutter   # or put flutter/dart on PATH
```

## Build

```bash
tool/build.sh              # analyze + test all three packages, then build
tool/build.sh --skip-tests # build only
```

The script fails on the first error. It:

1. runs `dart analyze`/`dart test` (job_core, worker) and
   `flutter analyze`/`flutter test` (popup);
2. compiles `worker/bin/background.dart` with `dart compile js -O2`;
3. builds the popup with
   `flutter build web --release --no-web-resources-cdn --base-href /popup/`
   (CanvasKit bundled, nothing loaded from a CDN);
4. assembles `dist/`, dropping files an extension page never loads
   (Flutter's service worker, skwasm, the non-Chromium CanvasKit build, debug
   symbols);
5. verifies `dist/`: manifest references, no inline scripts or handlers, no
   `eval`/`new Function`, classic (non-module) service worker.

## Load

1. Open `chrome://extensions` and turn on **Developer mode**.
2. Click **Load unpacked** and pick the `dist/` folder.
3. Pin Job Radar. On install it seeds a starter profile (Flutter, Dart,
   mobile, Firebase) and fetches all four sources; open **Settings** (the
   gear, or the extension's *Options*) to enter your own skills.

### Automated check

```bash
node tool/chrome_check.mjs dist [--runs 5] [--screenshots out/]
```

Loads `dist/` into a **throwaway** Chrome profile over the DevTools protocol
(your own profile is never touched), waits for the first real fetch, opens the
popup and options page, and fails on any console error, uncaught exception or
CSP violation. It also prints per-source results and the popup's time to
first frame.

## How it works

- **Fetching** happens only in the service worker: on install, on a
  `chrome.alarms` schedule (every 30 min by default; 1 min to 1 day in
  Settings), shortly after a profile change, and on **Refresh now**. On
  browser start it restores the alarm and badge; the alarm then catches up. The worker holds no state in memory; everything lives
  in `chrome.storage.local` under versioned `v1.*` keys. Fetches run in
  parallel with a 15 s timeout each, and one failing source never blocks the
  others.
- **Opening the popup never fetches.** It shows the cache at once (a native
  HTML skeleton covers the moment before Flutter's first frame), marks
  everything seen (which clears the badge), and offers **Refresh now**.
- **The badge** counts unseen jobs scoring at or above the badge threshold.
- **Actions** (Apply, Save, Dismiss, mark seen) are sent to the worker as
  messages; the popup itself writes only your profile, sources and settings.
  Apply opens the job in a new tab and marks it applied. Dismissed jobs never
  come back.
- **Salaries** come from each feed's salary field (Remotive text, RemoteOK
  numbers, generic JSON `salary`/`salary_min`/`salary_max`) or, failing that,
  from the description: an amount with an explicit currency on the line of a
  word like *salary*, *compensation* or *Gehalt* (or the line after a heading
  such as "Salary range:"). Perks next to an amount (budget, stipend,
  allowance, *Zuschuss*) are skipped. Cards show the salary in the listing's
  currency and period; **Settings → Salary → Show salaries in** converts them
  (e.g. to Indian rupees, shown in lakh/crore) using the European Central
  Bank's daily reference rates from [Frankfurter](https://frankfurter.dev)
  (no key, no tracking). Rates are downloaded only while a currency is
  chosen, at most every 12 hours, and stored in `v1.rates`; a failed download
  keeps the previous rates and never counts as a source failure.

### Scoring

Text is tokenized (Unicode-aware, keeps tech tokens like `c++`, `.net`,
`node.js`, `ci/cd`), stopwords dropped, words lightly stemmed, and matched as
1–3 word phrases. Synonyms map aliases to a canonical term (`k8s` →
`kubernetes`).

```
raw    = Σ over matched skills: weight × (3·[in title] + 2·[in tags] + 1·[in description])
base   = min(100, raw / (sum of your top-3 skill weights × 4) × 100)
score  = base × (1 + recency) × (1 + location boost), capped at 100,
         minus the penalty of every negative keyword found, floored at 0
```

- Each skill counts once per field. The denominator means a job matching your
  three strongest skills everywhere scores 100.
- Recency adds up to +10 % for a job posted today, fading to 0 at 14 days.
- The location boost (+10 %) applies when the job's location matches one of
  your preferred locations.
- A negative keyword in the **title** hides the job outright (switchable).
  With **Only remote jobs** on, jobs explicitly marked on-site are hidden.
- Ties are ranked by posting date, newest first.

Each card shows an **extractive** summary: the first two sentences, plus up to
three sentences mentioning your skills (under *Show more*).

## Adding a feed adapter

Built-in sources: Remotive, RemoteOK, Arbeitnow and We Work Remotely. Any
other RSS, Atom, JSON Feed or JSON array URL can be added in Settings without
code (the extension asks for permission for that site). Write a dedicated
adapter only when a feed needs special field mapping:

1. **Adapter**: in `packages/job_core/lib/src/adapters/` (`json_adapters.dart`
   or `xml_adapters.dart`, to reuse their helpers), subclass `FeedAdapter` and
   build each item with `buildJob(...)`. It cleans HTML, entities and
   mojibake, canonicalizes the URL and rejects non-http(s) links. Throw
   `FeedParseException` for a malformed body; skip bad entries.
2. **Kind**: add a value to `FeedKind` (`models/feed_source.dart`) and map it
   in `adapterFor` (`adapters/registry.dart`).
3. **Test**: put a real (trimmed) response in
   `packages/job_core/test/fixtures/` and cover it in `adapters_test.dart`.
4. **Built-in?** To ship it as a default, add a `FeedSource` to
   `defaultSources` and its origin to `host_permissions` in
   `extension/manifest.json`. Only use sites that publish a public feed or
   API; Job Radar does not scrape (no LinkedIn, Indeed, etc.).

Existing installs pick up new default sources only through a storage
migration (`RadarService(migrations: ...)`), because sources are user data
once seeded.

## Known limitations

- **Flutter popup cold start.** The popup is a Flutter Web app with bundled
  CanvasKit (~5 MB wasm). The HTML skeleton paints almost at once, but the
  first Flutter frame takes about 0.2–0.3 s on a cold open (tens of ms warm)
  on a recent Mac, and more on slower machines. The unpacked extension is
  ~10 MB, mostly CanvasKit, `main.dart.js` and the licence notices.
- **Extractive summaries only.** Sentences are picked from the posting, never
  generated, so a poorly written description gives a poor summary.
- **Sources are limited to public feeds and APIs**, and they vary: Arbeitnow
  is mostly German on-site roles, RemoteOK is sometimes slow to connect
  (failures show in the popup banner and are retried on the next run), and a
  feed may carry no jobs for your stack on a given day.
- **Keyword matching, not understanding.** "mobile" also matches *mobiles
  Arbeiten*, and listings that name every technology can score well. Tune
  weights, negatives and synonyms in Settings.
- **Characters outside the bundled Roboto font** (emoji, CJK and other
  scripts Roboto lacks) are removed from displayed text rather than
  downloading fallback fonts from Google.
- **Profile import** pastes JSON into a dialog; export downloads a file.
- **Salaries are best-effort.** About a quarter of listings state one in a
  form the parser recognises (most Arbeitnow jobs give none). Converted
  amounts are approximate (prefixed `≈`), keep the listing's period, and use
  the ECB set of ~30 currencies. A posting with several ranges (by region or
  currency) shows the first one; the original is in the tooltip on converted
  amounts.
- **Apply opens the posting; it doesn't apply for you.** Filling in forms on
  job sites is deliberately out of scope.

## Development

```bash
(cd packages/job_core && dart test)
(cd worker && dart test)
(cd popup && flutter test)
(cd popup && flutter run -d chrome)      # UI with in-memory demo data
python3 tool/make_icons.py               # regenerate icons
python3 tool/gen_glyph_coverage.py       # after changing bundled fonts
node worker/tool/smoke_test.mjs worker/build/background.js packages/job_core/test/fixtures
node worker/tool/live_run.mjs worker/build/background.js   # real feeds, no browser
```
