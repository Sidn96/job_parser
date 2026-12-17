// Runs the compiled worker against the LIVE public feeds (real network) with
// a fake chrome.* in memory, and prints what it would store and show.
//
// Usage: node tool/live_run.mjs <background.js> [profile.json] [--top N]
//
// profile.json uses the stored Profile shape, e.g.
//   {"skills":[{"keyword":"Flutter","weight":10}],"negatives":[],"synonyms":{}}
// Without it, the worker's starter profile is used.

import { readFileSync } from 'node:fs';

import { loadWorker } from './fake_chrome.mjs';

const args = process.argv.slice(2);
const topIndex = args.indexOf('--top');
const top = topIndex >= 0 ? Number(args.splice(topIndex, 2)[1]) : 10;
const [scriptPath, profilePath] = args;
if (!scriptPath) {
  console.error('usage: node tool/live_run.mjs <background.js> [profile.json] [--top N]');
  process.exit(2);
}

const requests = [];
async function loggingFetch(url, init) {
  const started = Date.now();
  const entry = { url, ms: null, status: null, bytes: null, error: null };
  requests.push(entry);
  try {
    const response = await fetch(url, init);
    const body = await response.text();
    Object.assign(entry, { ms: Date.now() - started, status: response.status, bytes: body.length });
    return new Response(body, { status: response.status, statusText: response.statusText });
  } catch (e) {
    Object.assign(entry, { ms: Date.now() - started, error: String(e.cause ?? e) });
    throw e;
  }
}

const worker = loadWorker({ scriptPath, fetch: loggingFetch });
const { chrome, storageData, badge, logs, json, until, sendMessage } = worker;

if (profilePath) {
  // Pre-seed like a returning user: seeding keeps an existing profile.
  storageData.set('v1.profile', readFileSync(profilePath, 'utf8'));
}

const ago = (iso) => {
  if (!iso) return 'date unknown';
  const hours = (Date.now() - Date.parse(iso)) / 36e5;
  return hours < 1 ? 'just now' : hours < 48 ? `${Math.round(hours)}h ago` : `${Math.round(hours / 24)}d ago`;
};
const kb = (n) => `${(n / 1024).toFixed(0)} KB`;
const line = (s = '') => console.log(s);

// --- 1. install: seed + alarm + first fetch ------------------------------------
const t0 = Date.now();
chrome.runtime.onInstalled.fire({ reason: 'install' });
await until('first refresh', () => storageData.has('v1.meta') && json('v1.meta').lastRunAt, 60000);
await new Promise((r) => setTimeout(r, 200));
const firstMs = Date.now() - t0;

const meta = json('v1.meta');
const jobs = json('v1.jobs');
const profile = json('v1.profile');
const settings = json('v1.settings');

line('=== Install + first refresh ===============================================');
line(`total time ${firstMs} ms   alarm: every ${worker.alarms.get('job-radar-fetch')?.periodInMinutes} min`);
line(`profile: ${profile.skills.map((s) => `${s.keyword}(${s.weight})`).join(', ')}` +
  (profile.negatives.length ? `   negatives: ${profile.negatives.map((n) => `${n.keyword}(-${n.penalty})`).join(', ')}` : ''));
line();
line('source           HTTP  time     size     items  new  skipped  error');
for (const r of requests) {
  const s = meta.sourceStatus[sourceIdFor(r.url)] ?? {};
  line(`${sourceIdFor(r.url).padEnd(16)} ${String(r.status ?? '-').padEnd(5)} ${String(r.ms).padStart(5)} ms ` +
    `${(r.bytes ? kb(r.bytes) : '-').padStart(7)}  ${String(s.lastItemCount ?? 0).padStart(5)} ` +
    `${String(s.lastNewCount ?? 0).padStart(4)} ${String(s.lastSkipped ?? 0).padStart(8)}  ${s.lastError ?? r.error ?? ''}`);
}
function sourceIdFor(url) {
  return url.includes('remotive') ? 'remotive' : url.includes('remoteok') ? 'remoteok'
    : url.includes('arbeitnow') ? 'arbeitnow' : url.includes('weworkremotely') ? 'weworkremotely' : url;
}

const storedBytes = [...storageData.values()].reduce((a, v) => a + v.length, 0);
const scores = jobs.map((j) => j.scored.score);
const buckets = [[80, 101], [60, 80], [40, 60], [20, 40], [1, 20], [0, 1]];
line();
line(`cached jobs: ${jobs.length}   seen ids: ${Object.keys(json('v1.seen').lastSeen).length}   storage: ${kb(storedBytes)}`);
line(`badge: "${badge.text}" (threshold ${settings.scoreThreshold}, colour ${badge.color})`);
line('score distribution: ' + buckets.map(([lo, hi]) =>
  `${lo === 0 ? '0' : `${lo}-${hi === 101 ? 100 : hi - 1}`}: ${scores.filter((s) => s >= lo && s < hi).length}`).join('  '));

line();
line(`=== Top ${top} matches ===================================================`);
for (const [i, c] of jobs.slice(0, top).entries()) {
  const j = c.scored.job;
  const where = [j.location, j.remote === true ? 'remote' : j.remote === false ? 'on-site' : null]
    .filter(Boolean).join(' · ');
  line(`${String(i + 1).padStart(2)}. [${c.scored.score.toFixed(1).padStart(5)}] ${j.title} — ${j.company || '(no company)'}`);
  line(`    ${where || 'location unknown'} · ${ago(j.publishedAt)} · ${j.sourceId}`);
  line(`    skills: ${c.scored.matchedSkills.join(', ') || '-'}` +
    (c.scored.matchedNegatives.length ? `   negatives: ${c.scored.matchedNegatives.join(', ')}` : ''));
  if (c.scored.summary.lead) line(`    ${c.scored.summary.lead}`);
  for (const h of c.scored.summary.highlights) line(`      • ${h}`);
  line(`    ${j.url}`);
}

// --- 2. second refresh: everything already seen ---------------------------------
requests.length = 0;
const t1 = Date.now();
const second = await sendMessage(JSON.stringify({ type: 'refreshNow' }));
line();
line('=== Second refresh (refreshNow) ==========================================');
line(`${Date.now() - t1} ms, response: ${JSON.stringify(second)}, cached: ${json('v1.jobs').length}`);

// --- 3. popup opens: markSeen clears the badge ----------------------------------
const seenResponse = await sendMessage(JSON.stringify({ type: 'markSeen' }));
line(`markSeen → ${JSON.stringify(seenResponse)}, badge now "${badge.text}"`);

const errors = logs.filter(([level]) => level === 'error');
line();
line(`worker console: ${logs.length} lines, ${errors.length} errors`);
for (const [level, m] of logs) line(`  ${level}: ${m.split('\n')[0]}`);
