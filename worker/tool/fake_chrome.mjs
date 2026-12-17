// In-memory fake of the chrome.* APIs the worker uses, plus a loader that
// runs the compiled background.js against it in a fresh `vm` context.
// Shared by smoke_test.mjs (fixture fetch) and live_run.mjs (real fetch).

import { readFileSync } from 'node:fs';
import vm from 'node:vm';

function makeEvent() {
  const listeners = [];
  return {
    listeners,
    addListener(fn) { listeners.push(fn); },
    fire(...args) { return listeners.map((fn) => fn(...args)); },
  };
}

/**
 * Loads [scriptPath] with a fake `chrome` and the given [fetch].
 * [hasPermission] decides `chrome.permissions.contains` per origin.
 */
export function loadWorker({ scriptPath, fetch, hasPermission = () => false }) {
  const storageData = new Map();
  const onChanged = makeEvent();
  const alarms = new Map();
  const badge = { text: null, color: null, textColor: null };
  const logs = [];

  const chrome = {
    storage: {
      local: {
        async get(keys) {
          const out = {};
          for (const k of keys) if (storageData.has(k)) out[k] = storageData.get(k);
          return out;
        },
        async set(items) {
          const changes = {};
          for (const [k, v] of Object.entries(items)) {
            changes[k] = { oldValue: storageData.get(k), newValue: v };
            storageData.set(k, v);
          }
          queueMicrotask(() => onChanged.fire(changes, 'local'));
        },
      },
      onChanged,
    },
    alarms: {
      async create(name, info) { alarms.set(name, { ...info }); },
      async get(name) { return alarms.has(name) ? { name, ...alarms.get(name) } : undefined; },
      onAlarm: makeEvent(),
    },
    action: {
      async setBadgeText({ text }) { badge.text = text; },
      async setBadgeBackgroundColor({ color }) { badge.color = color; },
      async setBadgeTextColor({ color }) { badge.textColor = color; },
    },
    runtime: {
      id: 'job-radar-test-id',
      onInstalled: makeEvent(),
      onStartup: makeEvent(),
      onMessage: makeEvent(),
    },
    permissions: {
      async contains({ origins }) { return origins.every(hasPermission); },
    },
  };

  const context = {
    chrome,
    fetch,
    Response,
    AbortController,
    setTimeout,
    clearTimeout,
    queueMicrotask,
    console: {
      info: (m) => logs.push(['info', String(m)]),
      log: (m) => logs.push(['log', String(m)]),
      error: (m) => logs.push(['error', String(m)]),
      warn: (m) => logs.push(['warn', String(m)]),
    },
  };
  context.self = context;
  context.globalThis = context;
  vm.createContext(context);
  vm.runInContext(readFileSync(scriptPath, 'utf8'), context, { filename: 'background.js' });

  const json = (key) => JSON.parse(storageData.get(key));

  const until = async (what, check, ms = 5000) => {
    const start = Date.now();
    while (!check()) {
      if (Date.now() - start > ms) throw new Error(`Timed out waiting for ${what}`);
      await new Promise((r) => setTimeout(r, 10));
    }
  };

  /** Sends [message] as the popup would; resolves to the parsed response. */
  const sendMessage = (message) => new Promise((resolve, reject) => {
    const results = chrome.runtime.onMessage.fire(
      message, { id: chrome.runtime.id }, (response) => resolve(JSON.parse(response)));
    if (results[0] !== true) reject(new Error('onMessage did not return true'));
  });

  return { chrome, storageData, alarms, badge, logs, json, until, sendMessage };
}
