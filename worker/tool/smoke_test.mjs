// Smoke test for the compiled service worker, without a browser.
//
// Loads background.js into Node with an in-memory fake of the chrome.*
// APIs it uses and a fake `fetch` serving fixture files, then drives the
// install → fetch → message → profile-change flow end to end. This checks
// the dart:js_interop bindings and the dart2js output, which the Dart VM
// tests cannot reach.
//
// Usage: node tool/smoke_test.mjs <background.js> <fixtures dir>

import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import assert from 'node:assert/strict';

import { loadWorker } from './fake_chrome.mjs';

const [scriptPath, fixtures] = process.argv.slice(2);
if (!scriptPath || !fixtures) {
  console.error('usage: node tool/smoke_test.mjs <background.js> <fixtures dir>');
  process.exit(2);
}

// --- fake fetch ---------------------------------------------------------------

const routes = {
  'https://remotive.com/api/remote-jobs': 'remotive.json',
  'https://remoteok.com/api': 'remoteok.json',
  'https://www.arbeitnow.com/api/job-board-api': 'arbeitnow.json',
  'https://weworkremotely.com/remote-jobs.rss': 'weworkremotely.rss',
};
const fetched = [];
let failRemoteOk = false;
async function fakeFetch(url, init) {
  fetched.push({ url, credentials: init?.credentials, hasSignal: !!init?.signal });
  if (url === 'https://remoteok.com/api' && failRemoteOk) {
    return new Response('nope', { status: 503, statusText: 'Service Unavailable' });
  }
  const file = routes[url];
  if (!file) throw new TypeError('Failed to fetch');
  return new Response(readFileSync(join(fixtures, file), 'utf8'), { status: 200 });
}

const { chrome, storageData, alarms, badge, logs, json, until, sendMessage } = loadWorker({
  scriptPath,
  fetch: fakeFetch,
  hasPermission: (origin) => origin.includes('example.net'),
});

let passed = 0;
const step = async (name, fn) => {
  await fn();
  passed++;
  console.log(`  ok  ${name}`);
};

try {
  await step('registers every listener synchronously at top level', () => {
    for (const [name, event] of Object.entries({
      onInstalled: chrome.runtime.onInstalled,
      onStartup: chrome.runtime.onStartup,
      onMessage: chrome.runtime.onMessage,
      onAlarm: chrome.alarms.onAlarm,
      onChanged: chrome.storage.onChanged,
    })) {
      assert.equal(event.listeners.length, 1, `${name} listener`);
    }
  });

  await step('onInstalled seeds storage, creates the alarm and fetches', async () => {
    chrome.runtime.onInstalled.fire({ reason: 'install' });
    await until('first refresh', () => storageData.has('v1.meta') && json('v1.meta').lastRunAt);
    await new Promise((r) => setTimeout(r, 100)); // let follow-up events settle
    for (const key of ['v1.jobs', 'v1.profile', 'v1.sources', 'v1.seen', 'v1.meta', 'v1.settings']) {
      assert.equal(typeof storageData.get(key), 'string', `${key} stored as a JSON string`);
    }
    // Starter profile (Flutter, Dart, mobile, Firebase): the 4 fixture jobs
    // that match are cached; the 4 that match nothing are only remembered.
    assert.equal(json('v1.jobs').length, 4);
    assert.ok(json('v1.jobs').every((j) => j.scored.score > 0));
    assert.equal(Object.keys(json('v1.seen').lastSeen).length, 8);
    assert.deepEqual(alarms.get('job-radar-fetch'), { delayInMinutes: 30, periodInMinutes: 30 });
    assert.equal(fetched.length, 4, 'install fetches each source exactly once');
    assert.ok(fetched.every((f) => f.credentials === 'omit' && f.hasSignal), 'no cookies, abortable');
    const status = json('v1.meta').sourceStatus;
    assert.deepEqual(Object.keys(status).sort(), ['arbeitnow', 'remoteok', 'remotive', 'weworkremotely']);
    assert.ok(Object.values(status).every((s) => s.lastError === null));
    assert.equal(badge.color, '#1565C0');
    assert.equal(badge.textColor, '#FFFFFF');
  });

  await step('markSeen from the popup clears the badge', async () => {
    // Make sure the badge has something to clear.
    await chrome.storage.local.set({ 'v1.settings': JSON.stringify({ scoreThreshold: 0, fetchIntervalMinutes: 30 }) });
    await until('badge count', () => badge.text === '4');
    const response = await sendMessage(JSON.stringify({ type: 'markSeen' }));
    assert.deepEqual(response, { ok: true, newJobs: 0, failedSources: [] });
    assert.equal(badge.text, '');
  });

  await step('ignores foreign senders and malformed messages', () => {
    const fromOther = chrome.runtime.onMessage.fire('{"type":"markSeen"}', { id: 'other' }, () => {});
    const garbage = chrome.runtime.onMessage.fire({ not: 'a string' }, { id: chrome.runtime.id }, () => {});
    assert.deepEqual([fromOther[0], garbage[0]], [false, false]);
  });

  await step('refreshNow reports a failing source; others still update', async () => {
    failRemoteOk = true;
    const response = await sendMessage(JSON.stringify({ type: 'refreshNow' }));
    assert.equal(response.ok, true);
    assert.deepEqual(response.failedSources, ['remoteok']);
    assert.equal(json('v1.meta').sourceStatus.remoteok.lastError, 'HTTP 503 Service Unavailable');
    assert.equal(json('v1.meta').sourceStatus.remotive.lastError, null);
  });

  await step('a profile change rescores, then refetches to find new matches', async () => {
    const titles = () => json('v1.jobs').map((j) => j.scored.job.title);
    assert.ok(!titles().includes('Data Analyst'));
    await chrome.storage.local.set({
      'v1.profile': JSON.stringify({
        skills: [{ keyword: 'SQL', weight: 10 }, { keyword: 'Flutter', weight: 2 }],
        negatives: [], synonyms: {},
      }),
    });
    await until('one-shot refetch alarm', () => alarms.has('job-radar-profile-refresh'));
    assert.deepEqual(alarms.get('job-radar-profile-refresh'), { delayInMinutes: 0.5 });
    assert.ok(!titles().includes('Data Analyst'), 'not before the refetch');

    chrome.alarms.onAlarm.fire({ name: 'job-radar-profile-refresh' });
    await until('Data Analyst cached', () => titles().includes('Data Analyst'));
    const analyst = json('v1.jobs').find((j) => j.scored.job.title === 'Data Analyst');
    assert.deepEqual(analyst.scored.matchedSkills, ['SQL']);
    assert.ok(analyst.scored.score > 0);
  });

  await step('re-saving an unchanged profile does nothing', async () => {
    const writes = fetched.length;
    alarms.delete('job-radar-profile-refresh');
    await chrome.storage.local.set({ 'v1.profile': storageData.get('v1.profile') });
    await new Promise((r) => setTimeout(r, 100));
    assert.ok(!alarms.has('job-radar-profile-refresh'));
    assert.equal(fetched.length, writes);
  });

  await step('interval change replaces the alarm', async () => {
    await chrome.storage.local.set({ 'v1.settings': JSON.stringify({ scoreThreshold: 60, fetchIntervalMinutes: 5 }) });
    await until('alarm', () => alarms.get('job-radar-fetch').periodInMinutes === 5);
  });

  await step('the alarm triggers a refresh', async () => {
    const count = fetched.length;
    chrome.alarms.onAlarm.fire({ name: 'job-radar-fetch' });
    await until('fetch', () => fetched.length === count + 4);
  });

  const errors = logs.filter(([level, m]) => level === 'error' && !m.includes('remoteok'));
  assert.deepEqual(errors, [], 'no unexpected errors logged');
  console.log(`worker smoke test: ${passed} checks passed`);
} catch (e) {
  console.error(`worker smoke test FAILED: ${e.stack ?? e}`);
  console.error('worker console:', logs.map(([l, m]) => `${l}: ${m}`).join('\n'));
  process.exit(1);
}
