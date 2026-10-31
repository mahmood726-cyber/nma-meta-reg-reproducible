'use strict';

// Node 24 built-ins only: drive the real page, never call the engine directly.
const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const { spawn } = require('node:child_process');
const ROOT = fs.realpathSync(path.resolve(__dirname, '..'));
const EDGE = 'C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe';
const TIMEOUT = 60_000;
const KEY = 'linde2015.ae|REML|Placebo';
const MIME = {
  '.html': 'text/html; charset=utf-8', '.css': 'text/css; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8', '.mjs': 'text/javascript; charset=utf-8',
  '.json': 'application/json; charset=utf-8', '.svg': 'image/svg+xml',
  '.png': 'image/png', '.jpg': 'image/jpeg', '.jpeg': 'image/jpeg',
  '.gif': 'image/gif', '.ico': 'image/x-icon', '.webp': 'image/webp',
  '.woff': 'font/woff', '.woff2': 'font/woff2', '.ttf': 'font/ttf',
  '.txt': 'text/plain; charset=utf-8', '.map': 'application/json',
  '.webmanifest': 'application/manifest+json', '.wasm': 'application/wasm'
};
function assert(ok, message) { if (!ok) throw new Error(message); }
function within(root, file) {
  const rel = path.relative(root, file);
  return rel !== '..' && !rel.startsWith('..' + path.sep) && !path.isAbsolute(rel);
}
function local(file) {
  const absolute = path.resolve(file);
  assert(within(ROOT, absolute), 'Path outside project: ' + file);
  let ancestor = absolute;
  while (!fs.existsSync(ancestor)) ancestor = path.dirname(ancestor);
  assert(within(ROOT, fs.realpathSync(ancestor)), 'Symlink outside project: ' + file);
  return absolute;
}
const readJSON = file => JSON.parse(fs.readFileSync(file, 'utf8').replace(/^\uFEFF/, ''));
async function sha256(bytes) {
  return Buffer.from(await globalThis.crypto.subtle.digest('SHA-256', bytes)).toString('hex');
}
function bounded(promise, label, ms = TIMEOUT) {
  let timer;
  return Promise.race([promise, new Promise((_, reject) => {
    timer = setTimeout(() => reject(new Error(label + ' timed out')), ms);
  })]).finally(() => clearTimeout(timer));
}
const delay = ms => new Promise(resolve => setTimeout(resolve, ms));

function staticServer(root) {
  return http.createServer((req, res) => {
    function reply(status, body) {
      res.writeHead(status, { 'Content-Type': 'text/plain; charset=utf-8' });
      res.end(req.method === 'HEAD' ? undefined : body);
    }
    if (!['GET', 'HEAD'].includes(req.method)) return reply(405, 'Method not allowed');
    try {
      // Check before normalisation: encoded traversal, ADS and Windows paths fail closed.
      const pathname = decodeURIComponent(req.url.split('?')[0]);
      if (!pathname.startsWith('/') || /[\\:\0]/.test(pathname) ||
          pathname.split('/').some(part => part === '..' || /[. ]$/.test(part))) {
        return reply(403, 'Forbidden');
      }
      let file = path.resolve(root, '.' + pathname);
      if (!within(root, file)) return reply(403, 'Forbidden');
      file = fs.realpathSync(file);
      if (!within(root, file)) return reply(403, 'Forbidden');
      const stat = fs.statSync(file);
      if (!stat.isFile()) return reply(403, 'No directory listing');
      res.writeHead(200, {
        'Content-Type': MIME[path.extname(file).toLowerCase()] || 'application/octet-stream',
        'Content-Length': stat.size, 'Cache-Control': 'no-store',
        'X-Content-Type-Options': 'nosniff'
      });
      if (req.method === 'HEAD') return res.end();
      const stream = fs.createReadStream(file);
      stream.on('error', error => res.destroy(error));
      res.on('close', () => stream.destroy());
      stream.pipe(res);
    } catch (error) {
      reply(error instanceof URIError ? 400 :
        ['ENOENT', 'ENOTDIR'].includes(error.code) ? 404 : 403, 'Unavailable');
    }
  });
}

class CDP {
  constructor(socket) {
    this.socket = socket; this.nextId = 0; this.pending = new Map(); this.events = new Map();
    socket.addEventListener('message', event => {
      try {
        const message = JSON.parse(event.data);
        if (message.id) {
          const job = this.pending.get(message.id);
          if (!job) return;
          this.pending.delete(message.id);
          if (message.error) job.reject(new Error(JSON.stringify(message.error)));
          else job.resolve(message.result);
        } else {
          for (const job of this.events.get(message.method) || []) job.resolve(message.params);
          this.events.delete(message.method);
        }
      } catch (error) { this.fail(error); }
    });
    socket.addEventListener('close', () => this.fail(new Error('DevTools socket closed')));
    socket.addEventListener('error', () => this.fail(new Error('DevTools socket error')));
  }
  fail(error) {
    for (const job of this.pending.values()) job.reject(error);
    for (const jobs of this.events.values()) for (const job of jobs) job.reject(error);
    this.pending.clear(); this.events.clear();
  }
  async send(method, params = {}, timeout = TIMEOUT) {
    const id = ++this.nextId;
    try {
      return await bounded(new Promise((resolve, reject) => {
        this.pending.set(id, { resolve, reject });
        if (this.socket.readyState !== WebSocket.OPEN) return reject(new Error('DevTools not open'));
        this.socket.send(JSON.stringify({ id, method, params }));
      }), method, timeout);
    } finally { this.pending.delete(id); }
  }
  event(method) {
    let job;
    const promise = new Promise((resolve, reject) => { job = { resolve, reject }; });
    const jobs = this.events.get(method) || new Set();
    jobs.add(job); this.events.set(method, jobs);
    const result = bounded(promise, method).finally(() => jobs.delete(job));
    // Navigation can fail before its load-event promise is awaited.
    result.catch(() => {});
    return result;
  }
  async evaluate(expression) {
    const response = await this.send('Runtime.evaluate', {
      expression, awaitPromise: true, returnByValue: true, userGesture: true
    });
    assert(!response.exceptionDetails, 'Page evaluation failed: ' +
      JSON.stringify(response.exceptionDetails));
    return response.result.value;
  }
}

// These functions are serialised into Runtime.evaluate and run only in Edge.
function configurePage(inputText) {
  function set(id, value, optional = false) {
    const el = document.getElementById(id);
    if (!el && optional) return false;
    if (!el) throw new Error('Missing #' + id);
    el.value = value;
    if (el.value !== value) throw new Error('#' + id + ' rejected value');
    el.dispatchEvent(new Event('input', { bubbles: true }));
    el.dispatchEvent(new Event('change', { bubbles: true }));
    return true;
  }
  set('src', inputText);
  set('f-ref', 'Placebo');
  const hasMethod = set('f-method', 'REML', true);
  set('f-predict', '1975, 1985, 1995, 2005');
  const button = document.getElementById('btn-run');
  if (!button || button.disabled) throw new Error('Run button unavailable');
  window.__almLastNmaMetaReg = undefined;
  button.click();
  const back = document.getElementById('hub-back');
  const before = back ? back.style.display : null;
  if (back) back.style.display = 'none';
  return { method_control: hasMethod ? 'f-method' : 'absent',
    display_changes: back ? [{ selector: '#hub-back', before, after: 'none' }] : [],
    hub_back_present: !!back };
}
function collectPage() {
  const fit = window.__almLastNmaMetaReg();
  if (!fit || fit.ok === false || fit.reference !== 'Placebo') throw new Error('Invalid worked-example fit');
  if (fit.method !== undefined && fit.method !== 'REML') throw new Error('Fit did not use REML');
  if (JSON.stringify(fit.predictions.map(p => p.x)) !== '[1975,1985,1995,2005]')
    throw new Error('Unexpected prediction values');
  const text = id => {
    const el = document.getElementById(id);
    if (!el || !el.innerText.trim()) throw new Error('Empty #' + id);
    return el.innerText;
  };
  const panels = [...document.querySelectorAll('section.panel')];
  const left = panels.find(el => el.contains(document.getElementById('src')));
  const right = panels.find(el => el.contains(document.getElementById('summary')));
  const plot = document.querySelector('.plot');
  if (!left || !right || left === right || !plot || !plot.querySelector('svg polyline'))
    throw new Error('Missing figure panels or prediction plot');
  for (const id of ['beta', 'gamma', 'pred']) {
    if (!right.contains(document.getElementById(id))) throw new Error('Results outside panel B');
  }
  function box(el) {
    const r = el.getBoundingClientRect();
    if (r.width <= 0 || r.height <= 0) throw new Error('Empty capture rectangle');
    return { x: r.left + scrollX, y: r.top + scrollY, width: r.width, height: r.height, scale: 1 };
  }
  if (left.getBoundingClientRect().left >= right.getBoundingClientRect().left)
    throw new Error('Page is not in the requested two-column layout');
  return JSON.parse(JSON.stringify({ fit, summary: text('summary'),
    beta: text('beta'), gamma: text('gamma'), pred: text('pred'),
    clips: { fig1A: box(left), fig1B: box(right), fig1C: box(plot) },
    viewport: { width: innerWidth, height: innerHeight, devicePixelRatio },
    controls: { src: document.getElementById('src').value,
      reference: document.getElementById('f-ref').value,
      method: document.getElementById('f-method')?.value ?? null,
      predict: document.getElementById('f-predict').value }
  }, (_, value) => typeof value === 'number' && !Number.isFinite(value) ? String(value) : value));
}

async function main(args) {
  assert(args.length === 3, 'Usage: node figures/capture.cjs <appRoot> <corpus.json> <outDir>');
  assert(process.versions.node.split('.')[0] === '24', 'Node 24 required');
  const appRoot = fs.realpathSync(local(args[0]));
  const corpusFile = local(args[1]), outDir = local(args[2]);
  const corpus = readJSON(corpusFile);
  assert(Array.isArray(corpus), 'Corpus must be an array');
  const matches = corpus.filter(input => input.id === 'linde2015.ae');
  assert(matches.length === 1, 'Corpus must contain exactly one linde2015.ae input');
  const rows = matches[0].rows;
  assert(Array.isArray(rows) && rows.length >= 4, 'Worked example needs at least four rows');
  const inputText = rows.map((row, i) => {
    const labels = [row.studlab, row.treat2, row.treat1];
    assert(labels.every(x => typeof x === 'string' && x.trim() === x && x.length && !/[,\r\n]/.test(x)),
      'Unrepresentable label in row ' + (i + 1));
    assert(!row.studlab.startsWith('#'), 'Study label would be parsed as a comment');
    const numbers = [row.TE, row.seTE, row.covariate];
    assert(numbers.every(Number.isFinite) && row.seTE > 0, 'Invalid numeric data in row ' + (i + 1));
    return [...labels, ...numbers.map(String)].join(', ');
  }).join('\n');
  assert(rows.some(row => row.treat1 === 'Placebo' || row.treat2 === 'Placebo'), 'Placebo absent');
  const sourcePaths = {
    'index.html': local(path.join(appRoot, 'nma-meta-reg', 'index.html')),
    engine: local(path.join(appRoot, 'shared', 'nma-meta-regression.js'))
  };
  const hashes = {};
  for (const [name, file] of Object.entries(sourcePaths)) {
    assert(within(appRoot, fs.realpathSync(file)), 'Source outside app root: ' + file);
    hashes[name] = await sha256(fs.readFileSync(file));
  }
  fs.mkdirSync(outDir, { recursive: true });
  const pngDir = local(path.join(outDir, 'png'));
  fs.mkdirSync(pngDir, { recursive: true });
  const profile = local(path.join(outDir, '.edge-profile'));
  fs.mkdirSync(profile, { recursive: true });
  const lock = local(path.join(profile, 'capture.lock'));
  const lockFd = fs.openSync(lock, 'wx');
  fs.closeSync(lockFd);
  let server, child, client, socket, spawnError, failure, edgeExited;
  let edgeLog = '';
  const written = [];
  const interrupted = () => {
    failure = new Error('Capture interrupted');
    client?.fail(failure);
    if (child && child.exitCode === null && child.signalCode === null) child.kill();
  };
  process.once('SIGINT', interrupted); process.once('SIGTERM', interrupted);
  try {
    const portFile = local(path.join(profile, 'DevToolsActivePort'));
    const previousPortTime = fs.existsSync(portFile) ? fs.statSync(portFile).mtimeMs : null;
    server = staticServer(appRoot);
    await bounded(new Promise((resolve, reject) => {
      server.once('error', reject);
      server.listen(0, '127.0.0.1', resolve);
    }), 'Static server startup');
    const origin = 'http://127.0.0.1:' + server.address().port;
    const url = origin + '/nma-meta-reg/index.html';
    child = spawn(EDGE, [
      '--headless=new', '--disable-gpu', '--no-first-run', '--no-default-browser-check',
      '--user-data-dir=' + profile, '--remote-debugging-port=0', '--window-size=1400,1000',
      '--force-device-scale-factor=3', 'about:blank'
    ], { windowsHide: true, stdio: ['ignore', 'ignore', 'pipe'] });
    child.on('error', error => { spawnError = error; });
    child.stderr.on('data', data => { edgeLog = (edgeLog + data.toString()).slice(-8000); });
    edgeExited = new Promise(resolve => child.once('close', resolve));
    const deadline = Date.now() + TIMEOUT;
    let target;
    while (!target) {
      if (failure) throw failure;
      if (spawnError) throw spawnError;
      assert(child.exitCode === null && child.signalCode === null, 'Edge exited before DevTools was ready');
      assert(Date.now() < deadline, 'DevTools startup timed out');
      if (fs.existsSync(portFile) && fs.statSync(portFile).mtimeMs !== previousPortTime) {
        const port = Number(fs.readFileSync(portFile, 'utf8').split(/\r?\n/)[0]);
        if (Number.isInteger(port) && port > 0 && port <= 65535) {
          try {
            const response = await fetch('http://127.0.0.1:' + port + '/json/list', {
              signal: AbortSignal.timeout(Math.max(1, deadline - Date.now()))
            });
            assert(response.ok, 'DevTools target list HTTP ' + response.status);
            target = (await response.json()).find(item => item.type === 'page' && item.url === 'about:blank');
          } catch (error) {
            if (Date.now() >= deadline) throw error;
          }
        }
      }
      if (!target) await delay(100);
    }
    assert(target.webSocketDebuggerUrl, 'Page target has no WebSocket URL');
    socket = new WebSocket(target.webSocketDebuggerUrl);
    client = new CDP(socket);
    await bounded(new Promise((resolve, reject) => {
      socket.addEventListener('open', resolve, { once: true });
      socket.addEventListener('error', () => reject(new Error('DevTools connection failed')), { once: true });
    }), 'DevTools connection');
    const edgeVersion = await client.send('Browser.getVersion');
    await client.send('Page.enable');
    await client.send('Runtime.enable');
    // Reused profiles must not restore another example through the page's autosave.
    await client.send('Storage.clearDataForOrigin', { origin, storageTypes: 'all' });
    const loaded = client.event('Page.loadEventFired');
    const navigation = await client.send('Page.navigate', { url });
    assert(!navigation.errorText, 'Navigation failed: ' + navigation.errorText);
    await loaded;
    const setup = await client.evaluate('(' + configurePage.toString() + ')(' + JSON.stringify(inputText) + ')');
    const fitDeadline = Date.now() + TIMEOUT;
    while (!await client.evaluate('typeof window.__almLastNmaMetaReg === \'function\'')) {
      const summary = await client.evaluate('document.getElementById(\'summary\')?.innerText || \'\'');
      assert(!/Fit failed:|Need .+valid contrast rows/i.test(summary), 'Page refused fit: ' + summary);
      assert(Date.now() < fitDeadline, 'Timed out waiting for a fresh page fit: ' + summary);
      if (failure) throw failure;
      await delay(100);
    }
    await client.evaluate('(async () => { await document.fonts.ready; ' +
      'await new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve))); })()');
    const state = await client.evaluate('(' + collectPage.toString() + ')()');
    assert(state.controls.src === inputText, 'Page changed the input rows');
    assert(state.viewport.devicePixelRatio === 3, 'Expected device scale factor 3');
    // netmetareg's multi-arm rule drops contrasts not involving a study's baseline; every other row must be used.
    assert(state.fit.n + state.fit.droppedRows.length === rows.length &&
      state.fit.droppedRows.every(r => r.reason === 'multi-arm contrast not involving study baseline'),
      'Fit did not use every supplied row (apart from multi-arm non-baseline contrasts)');
    for (const [name, clip] of Object.entries(state.clips)) {
      const shot = await client.send('Page.captureScreenshot', {
        format: 'png', fromSurface: true, captureBeyondViewport: true, clip
      });
      const bytes = Buffer.from(shot.data, 'base64');
      assert(bytes.subarray(0, 8).equals(Buffer.from([137, 80, 78, 71, 13, 10, 26, 10])), 'Invalid screenshot PNG');
      const file = local(path.join(pngDir, name + '.png'));
      fs.writeFileSync(file, bytes); written.push(file);
    }
    for (const [name, file] of Object.entries(sourcePaths)) {
      assert(await sha256(fs.readFileSync(file)) === hashes[name], 'Source changed during capture: ' + name);
    }
    const doubts = [];
    if (setup.method_control === 'absent') doubts.push('No #f-method: REML could not be selected; compare against the fixed-app harness.');
    if (!setup.hub_back_present) doubts.push('#hub-back absent; no display change was made.');
    const stateFile = local(path.join(outDir, 'page-state.json'));
    fs.writeFileSync(stateFile, JSON.stringify({
      key: KEY, ...state, ...setup, edge_version: edgeVersion, data_rows: rows,
      input_text: inputText, sha256: hashes, source_paths: sourcePaths,
      app_root: appRoot, corpus_file: corpusFile, page_url: url,
      requested_method: 'REML', doubts
    }, null, 2) + '\n');
    written.push(stateFile);
    // Browser.close may close the socket before returning a response.
    await client.send('Browser.close', {}, 5000).catch(() => {});
    await bounded(edgeExited, 'Edge shutdown');
    assert(child.exitCode === 0, 'Edge exited unsuccessfully');
    for (const doubt of doubts) console.warn('Doubt: ' + doubt);
  } catch (error) {
    failure = error;
  } finally {
    if (child && child.exitCode === null && child.signalCode === null && !spawnError) {
      if (client && socket?.readyState === WebSocket.OPEN) {
        await client.send('Browser.close', {}, 5000).catch(() => {});
        // Give Edge time to flush its profile and close its child processes.
        await bounded(edgeExited, 'Graceful Edge cleanup', 5000).catch(() => {});
      }
      if (child.exitCode === null && child.signalCode === null) {
        child.kill();
        await bounded(edgeExited, 'Edge cleanup').catch(error => { failure ||= error; });
      }
    }
    client?.fail(new Error('Capture finished'));
    socket?.close();
    if (server?.listening) {
      const closed = new Promise((resolve, reject) => server.close(error => error ? reject(error) : resolve()));
      server.closeAllConnections();
      await bounded(closed, 'Server shutdown').catch(error => { failure ||= error; });
    }
    fs.unlinkSync(lock);
    process.removeListener('SIGINT', interrupted); process.removeListener('SIGTERM', interrupted);
  }
  for (const file of written) console.log('Written: ' + path.relative(ROOT, file));
  console.log('Edge profile: ' + path.relative(ROOT, profile));
  if (failure) throw new Error(failure.message + (edgeLog ? '\nEdge stderr:\n' + edgeLog : ''), { cause: failure });
}

if (require.main === module) main(process.argv.slice(2)).catch(error => {
  console.error('FAIL: ' + error.stack); process.exitCode = 1;
});
