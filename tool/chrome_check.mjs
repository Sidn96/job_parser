#!/usr/bin/env node
// Loads dist/ into a throwaway Chrome profile and reports what
// chrome://extensions would show: service-worker and popup console errors,
// plus the popup's time to first frame. Uses the DevTools protocol over a
// pipe (no npm packages); never touches your own Chrome profile.
//
//   node tool/chrome_check.mjs [distDir] [--chrome PATH] [--runs N] [--headful]
//                              [--screenshots DIR]
//
// Needs Chrome ≥126 (CDP Extensions.loadUnpacked). The first fetch uses the
// real network. Exits non-zero on any console error, uncaught exception or
// CSP violation from the extension's worker, popup or options page.

import { spawn } from 'node:child_process';
import { mkdtempSync, rmSync, existsSync, mkdirSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';

const args = process.argv.slice(2);
const flag = (name, fallback) => {
  const i = args.indexOf(name);
  return i >= 0 ? args.splice(i, 2)[1] : fallback;
};
const chromePath = flag('--chrome',
  process.env.CHROME ?? '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome');
const runs = Number(flag('--runs', '5'));
const shotDir = flag('--screenshots', null);
const headful = args.includes('--headful');
if (headful) args.splice(args.indexOf('--headful'), 1);
const dist = path.resolve(args[0] ?? 'dist');
if (!existsSync(path.join(dist, 'manifest.json'))) {
  console.error(`No manifest.json in ${dist}; run tool/build.sh first.`);
  process.exit(2);
}

const profile = mkdtempSync(path.join(process.env.TMPDIR ?? tmpdir(), 'job-radar-chrome-'));
const chrome = spawn(chromePath, [
  ...(headful ? [] : ['--headless=new']),
  `--user-data-dir=${profile}`,
  '--remote-debugging-pipe',
  '--enable-unsafe-extension-debugging',
  '--no-first-run', '--no-default-browser-check', '--disable-sync',
  // Room for the full 400×580 toolbar popup (the headless default is 800×600).
  '--window-size=1280,900',
  '--screen-info={1600x1000}', // headless caps popups to its 800×600 screen
  'about:blank',
], { stdio: ['ignore', 'ignore', 'pipe', 'pipe', 'pipe'] });

// --- minimal CDP client over the pipe (NUL-delimited JSON) ----------------
let nextId = 1;
const pending = new Map();
const listeners = [];
let buffer = '';
chrome.stdio[4].on('data', (chunk) => {
  buffer += chunk.toString('utf8');
  let end;
  while ((end = buffer.indexOf('\0')) >= 0) {
    const msg = JSON.parse(buffer.slice(0, end));
    buffer = buffer.slice(end + 1);
    if (msg.id && pending.has(msg.id)) {
      const { resolve, reject } = pending.get(msg.id);
      pending.delete(msg.id);
      msg.error ? reject(new Error(`${msg.error.message} ${msg.error.data ?? ''}`)) : resolve(msg.result);
    } else {
      for (const l of listeners) l(msg);
    }
  }
});
const send = (method, params = {}, sessionId) => new Promise((resolve, reject) => {
  const id = nextId++;
  pending.set(id, { resolve, reject });
  chrome.stdio[3].write(JSON.stringify({ id, method, params, sessionId }) + '\0');
});
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
async function screenshot(sid, name) {
  if (!shotDir) return;
  mkdirSync(shotDir, { recursive: true });
  await sleep(1200); // let the list render and fonts settle
  const { data } = await send('Page.captureScreenshot', { format: 'png' }, sid);
  const file = path.join(path.resolve(shotDir), name);
  writeFileSync(file, Buffer.from(data, 'base64'));
  console.log(`  screenshot: ${file}`);
}
async function waitFor(fn, timeoutMs, what) {
  const t0 = Date.now();
  for (;;) {
    const v = await fn();
    if (v) return v;
    if (Date.now() - t0 > timeoutMs) throw new Error(`Timed out waiting for ${what}`);
    await sleep(100);
  }
}

// --- every target is attached paused, instrumented, then resumed ----------
const targets = new Map(); // sessionId -> { targetId, type, url }
const sessionOf = new Map(); // targetId -> sessionId
const events = []; // { sessionId, kind, text }

const FIRST_FRAME_PROBE = `new MutationObserver((_, obs) => {
  if (document.getElementById('skeleton')) { window.__sawSkeleton = true; return; }
  if (window.__sawSkeleton && document.body) { window.__firstFrame = performance.now(); obs.disconnect(); }
}).observe(document, { childList: true, subtree: true });`;

listeners.push(async (msg) => {
  const { method, params, sessionId } = msg;
  if (method === 'Target.attachedToTarget') {
    const { sessionId: sid, targetInfo, waitingForDebugger } = params;
    targets.set(sid, { targetId: targetInfo.targetId, type: targetInfo.type, url: targetInfo.url });
    sessionOf.set(targetInfo.targetId, sid);
    try {
      await send('Runtime.enable', {}, sid);
      await send('Log.enable', {}, sid).catch(() => {});
      if (targetInfo.type === 'page') {
        await send('Page.enable', {}, sid);
        await send('Emulation.setDeviceMetricsOverride',
          { width: 400, height: 580, deviceScaleFactor: 2, mobile: false }, sid);
        await send('Page.addScriptToEvaluateOnNewDocument', { source: FIRST_FRAME_PROBE }, sid);
      }
    } catch { /* target went away */ }
    if (waitingForDebugger) await send('Runtime.runIfWaitingForDebugger', {}, sid).catch(() => {});
  } else if (method === 'Target.targetInfoChanged') {
    const sid = sessionOf.get(params.targetInfo.targetId);
    if (sid && targets.has(sid)) targets.get(sid).url = params.targetInfo.url;
  } else if (method === 'Runtime.consoleAPICalled') {
    const text = params.args.map((a) => a.value ?? a.description ?? '').join(' ');
    events.push({ sessionId, kind: params.type, text });
  } else if (method === 'Runtime.exceptionThrown') {
    const d = params.exceptionDetails;
    events.push({ sessionId, kind: 'uncaught', text: d.exception?.description ?? d.text });
  } else if (method === 'Log.entryAdded') {
    const e = params.entry; // CSP violations and failed loads arrive here
    events.push({ sessionId, kind: `log-${e.level}`, text: `${e.source}: ${e.text} ${e.url ?? ''}`.trim() });
  }
});

let base = '';
const ours = (sid) => base && targets.get(sid)?.url.startsWith(base);
const label = (sid) => {
  const t = targets.get(sid);
  if (!t) return '?';
  if (t.type === 'service_worker') return 'worker';
  return t.url.includes('#/settings') ? 'options' : 'popup';
};
const isProblem = (e) => ['error', 'assert', 'uncaught', 'log-error'].includes(e.kind);

let exitCode = 0;
const notes = [];
try {
  await send('Target.setDiscoverTargets', { discover: true });
  await send('Target.setAutoAttach', { autoAttach: true, waitForDebuggerOnStart: true, flatten: true });

  const { id: extId } = await send('Extensions.loadUnpacked', { path: dist });
  base = `chrome-extension://${extId}/`;
  console.log(`Loaded extension ${extId} from ${dist}`);

  // --- service worker: install, seeding, first fetch ----------------------
  const workerTargetId = await waitFor(async () => (await send('Target.getTargets')).targetInfos
    .find((t) => t.type === 'service_worker' && t.url === `${base}background.js`)?.targetId,
  10000, 'service worker');
  let worker = sessionOf.get(workerTargetId);
  if (!worker) {
    worker = (await send('Target.attachToTarget', { targetId: workerTargetId, flatten: true })).sessionId;
    targets.set(worker, { targetId: workerTargetId, type: 'service_worker', url: `${base}background.js` });
    await send('Runtime.enable', {}, worker);
  }
  const evalWorker = async (expression) => {
    const r = await send('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true }, worker);
    if (r.exceptionDetails) throw new Error(r.exceptionDetails.exception?.description ?? r.exceptionDetails.text);
    return r.result.value;
  };
  const readKey = async (key) => {
    const v = await evalWorker(`chrome.storage.local.get(${JSON.stringify(key)}).then(r => r[${JSON.stringify(key)}] ?? null)`);
    return v == null ? null : JSON.parse(v);
  };

  const t0 = Date.now();
  const meta = await waitFor(async () => (await readKey('v1.meta'))?.lastRunAt ? readKey('v1.meta') : null,
    60000, 'the first fetch');
  console.log(`\nService worker: first fetch done ${((Date.now() - t0) / 1000).toFixed(1)}s after install`);
  for (const [id, s] of Object.entries(meta.sourceStatus)) {
    console.log(`  ${id.padEnd(15)} ${s.lastError ? 'FAILED: ' + s.lastError : `${s.lastItemCount} items, ${s.lastNewCount} new`}`);
  }
  const jobs = await readKey('v1.jobs');
  const bytes = await evalWorker('chrome.storage.local.getBytesInUse(null)');
  const alarms = await evalWorker(`chrome.alarms.getAll().then(a => a.map(x => x.name + ' (every ' + x.periodInMinutes + ' min)'))`);
  const badgeBefore = await evalWorker('chrome.action.getBadgeText({})');
  console.log(`  cached ${jobs.length} jobs in ${(bytes / 1024).toFixed(0)} KB; alarms: ${alarms.join(', ')}; badge "${badgeBefore}"`);
  if (jobs.length) {
    const top = jobs.slice(0, 3).map((j) => `${j.scored.score} ${j.scored.job.title}`);
    console.log(`  top: ${top.join(' | ')}`);
  }

  // --- popup: open N times, time first Flutter frame ----------------------
  async function openPage(url) {
    // Blank tab first, so the probe is installed before the page loads.
    const { targetId } = await send('Target.createTarget', { url: 'about:blank' });
    const sid = await waitFor(async () => sessionOf.get(targetId), 10000, 'page attach');
    await waitFor(async () => (await send('Runtime.evaluate',
      { expression: 'document.readyState', returnByValue: true }, sid).catch(() => null))?.result?.value === 'complete',
    10000, 'blank tab');
    await send('Page.addScriptToEvaluateOnNewDocument', { source: FIRST_FRAME_PROBE }, sid);
    await send('Page.navigate', { url }, sid);
    const timing = await waitFor(async () => {
      const r = await send('Runtime.evaluate', {
        expression: `window.__firstFrame ? { firstFrame: window.__firstFrame,
          skeleton: (performance.getEntriesByName('first-contentful-paint')[0] || {}).startTime } : null`,
        returnByValue: true,
      }, sid).catch(() => null);
      return r?.result?.value;
    }, 30000, `first frame of ${url}`);
    return { targetId, sid, timing };
  }
  const ms = (n) => (n == null ? 'n/a' : `${Math.round(n)} ms`);
  const results = [];
  for (let i = 0; i < runs; i++) {
    const page = await openPage(`${base}popup/index.html`);
    results.push(page.timing);
    await sleep(600); // let markSeen and any late errors land
    if (i === 0) {
      await screenshot(page.sid, 'popup.png');
      const badgeAfter = await evalWorker('chrome.action.getBadgeText({})');
      notes.push(`badge after first popup open: "${badgeAfter}" (was "${badgeBefore}")`);
      const seen = (await readKey('v1.jobs')).every((j) => j.seen);
      notes.push(`all cached jobs marked seen: ${seen}`);
    }
    await send('Target.closeTarget', { targetId: page.targetId });
  }
  console.log('\nPopup at 400×580 (time from navigation start):');
  results.forEach((r, i) => console.log(
    `  open ${i + 1}${i === 0 ? ' (cold)' : '       '}  skeleton painted ${ms(r.skeleton).padStart(7)}   first Flutter frame ${ms(r.firstFrame).padStart(7)}`));
  const warm = results.slice(1).map((r) => r.firstFrame).sort((a, b) => a - b);
  if (warm.length) console.log(`  warm median first frame: ${ms(warm[Math.floor(warm.length / 2)])}`);
  for (const n of notes) console.log(`  ${n}`);

  // --- the real toolbar popup: Chrome sizes it from the document ----------
  {
    const before = new Set((await send('Target.getTargets')).targetInfos.map((t) => t.targetId));
    const opened = await evalWorker('chrome.action.openPopup().then(() => "ok", (e) => String(e))');
    const target = await waitFor(async () => (await send('Target.getTargets')).targetInfos
      .find((t) => !before.has(t.targetId) && t.url.startsWith(`${base}popup/index.html`)), 5000, 'toolbar popup')
      .catch(() => null);
    if (!target) {
      notes.push(`toolbar popup: could not open here (${opened}); size not checked`);
    } else {
      const sid = sessionOf.get(target.targetId)
        ?? (await send('Target.attachToTarget', { targetId: target.targetId, flatten: true })).sessionId;
      await sleep(1500);
      const size = (await send('Runtime.evaluate', { returnByValue: true,
        expression: '({ w: innerWidth, h: innerHeight })' }, sid)).result.value;
      console.log(`\nToolbar popup opened at ${size.w}×${size.h}`);
      if (size.w < 380 || size.h < 560) {
        events.push({ sessionId: null, kind: 'error', text: `toolbar popup too small: ${size.w}×${size.h}` });
      }
      await screenshot(sid, 'toolbar-popup.png');
      await send('Target.closeTarget', { targetId: target.targetId }).catch(() => {});
    }
  }

  const options = await openPage(`${base}popup/index.html#/settings`);
  console.log(`\nOptions page first frame: ${ms(options.timing.firstFrame)}`);
  await screenshot(options.sid, 'options.png');
  await sleep(600);

  // --- salaries: choose INR as Settings does; the worker fetches rates ----
  const withSalary = (await readKey('v1.jobs')).filter((j) => j.scored.job.salary).length;
  console.log(`\nSalaries: ${withSalary} of ${jobs.length} cached jobs have one`);
  const settings = (await readKey('v1.settings')) ?? {};
  await evalWorker(`chrome.storage.local.set({'v1.settings': ${JSON.stringify(
    JSON.stringify({ ...settings, salaryCurrency: 'INR' }))}})`);
  const rates = await waitFor(async () => readKey('v1.rates'), 20000, 'exchange rates');
  console.log(`  rates downloaded: 1 USD = ₹${rates.rates.INR} (ECB ${rates.date}, ${Object.keys(rates.rates).length} currencies)`);
  // --- Apply: click the first card's Apply button like a user would --------
  {
    const page = await openPage(`${base}popup/index.html`);
    await sleep(800);
    await send('Runtime.evaluate', { expression:
      `document.querySelector('flt-semantics-placeholder')?.click()` }, page.sid);
    await sleep(800);
    const box = (await send('Runtime.evaluate', { returnByValue: true, expression: `(() => {
      const b = [...document.querySelectorAll('flt-semantics, [role=button]')]
        .find((e) => e.getAttribute('role') === 'button' && e.textContent.trim() === 'Apply');
      if (!b) return null;
      const r = b.getBoundingClientRect();
      return { x: r.x + r.width / 2, y: r.y + r.height / 2 };
    })()` }, page.sid)).result.value;
    const top = (await readKey('v1.jobs'))[0];
    const before = new Set((await send('Target.getTargets')).targetInfos.map((t) => t.targetId));
    if (!box) {
      events.push({ sessionId: null, kind: 'error', text: 'Apply button not found' });
    } else {
      for (const type of ['mousePressed', 'mouseReleased']) {
        await send('Input.dispatchMouseEvent', { type, x: box.x, y: box.y, button: 'left', clickCount: 1 }, page.sid);
      }
      const opened = await waitFor(async () => (await send('Target.getTargets')).targetInfos
        .find((t) => t.type === 'page' && !before.has(t.targetId)), 5000, 'the job tab').catch(() => null);
      await sleep(800);
      const applied = (await readKey('v1.jobs')).find((j) => j.id === top.id)?.appliedAt;
      console.log(`\nApply on "${top.scored.job.title}":`);
      console.log(`  job url:    ${top.scored.job.url}`);
      console.log(`  tab opened: ${opened ? opened.url || '(loading)' : 'NONE'}`);
      console.log(`  marked applied in storage: ${applied ?? 'no'}`);
      if (!opened) events.push({ sessionId: null, kind: 'error', text: 'Apply opened no tab' });
      if (opened) await send('Target.closeTarget', { targetId: opened.targetId });
    }
    await send('Target.closeTarget', { targetId: page.targetId }).catch(() => {});
  }

  const inr = await openPage(`${base}popup/index.html`);
  await sleep(600);
  await screenshot(inr.sid, 'popup-inr.png');
  await send('Target.closeTarget', { targetId: inr.targetId });
} catch (e) {
  events.push({ sessionId: null, kind: 'error', text: `check failed: ${e.message}` });
  exitCode = 1;
} finally {
  const mine = events.filter((e) => e.sessionId === null || ours(e.sessionId));
  const problems = mine.filter(isProblem);
  const warnings = mine.filter((e) => e.kind === 'warning' || e.kind === 'log-warning');
  console.log('\nConsole output from the extension:');
  for (const e of mine) console.log(`  [${e.sessionId ? label(e.sessionId) : 'check'}] ${e.kind}: ${e.text}`);
  if (problems.length) {
    exitCode = 1;
    console.log(`\nFAIL: ${problems.length} error(s)`);
  } else {
    console.log(`\nOK: 0 errors (${warnings.length} warnings) in the worker, popup and options page.`);
  }
  chrome.kill();
  await sleep(300);
  rmSync(profile, { recursive: true, force: true });
  process.exit(exitCode);
}
