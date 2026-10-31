'use strict';

// Offline Node 24 page driver. No engine calls or statistical calculations.
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const ROOT = path.resolve(__dirname, '..');
const METHODS = ['REML', 'ML', 'FE'];
const UI = new Set(['app-flow.js', 'citation.js', 'autosave.js',
  'a11y-landmarks.js', 'results-export.js', 'chart-export-auto.js']);
function assert(ok, message) { if (!ok) throw new Error(message); }
function local(file) {
  const absolute = path.resolve(file);
  function within(candidate) {
    const rel = path.relative(fs.realpathSync(ROOT), candidate);
    assert(rel !== '..' && !rel.startsWith('..' + path.sep) && !path.isAbsolute(rel),
      'Path outside project: ' + file);
  }
  within(absolute);
  let existing = absolute;
  while (!fs.existsSync(existing)) existing = path.dirname(existing);
  within(fs.realpathSync(existing));
  return absolute;
}
function relative(file) { return path.relative(ROOT, file).split(path.sep).join('/'); }
function decode(text) {
  return text.replace(/&(#x[0-9a-f]+|#\d+|amp|lt|gt|quot|apos|nbsp);/gi, (whole, entity) => {
    const key = entity.toLowerCase();
    if (key.startsWith('#x')) return String.fromCodePoint(parseInt(key.slice(2), 16));
    if (key.startsWith('#')) return String.fromCodePoint(Number(key.slice(1)));
    return { amp: '&', lt: '<', gt: '>', quot: '"', apos: String.fromCharCode(39), nbsp: '\u00a0' }[key];
  });
}
function attrs(text) {
  const result = Object.create(null);
  const re = /([^\s=/>]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+)))?/g;
  for (const m of text.matchAll(re)) result[m[1].toLowerCase()] = decode(m[2] ?? m[3] ?? m[4] ?? '');
  return result;
}
class Event {
  constructor(type, options = {}) {
    this.type = type; this.bubbles = !!options.bubbles;
    this.cancelable = !!options.cancelable; this.defaultPrevented = false;
  }
  preventDefault() { if (this.cancelable) this.defaultPrevented = true; }
  stopPropagation() { this.stopped = true; }
}
class Events {
  constructor() { this.listeners = new Map(); }
  addEventListener(type, fn, options = {}) {
    if (!fn) return;
    const items = this.listeners.get(type) || [];
    if (!items.some(item => item.fn === fn)) items.push({ fn, once: !!options.once });
    this.listeners.set(type, items);
  }
  removeEventListener(type, fn) {
    this.listeners.set(type, (this.listeners.get(type) || []).filter(item => item.fn !== fn));
  }
  dispatchEvent(event) {
    if (!event.target) event.target = this;
    event.currentTarget = this;
    for (const item of [...(this.listeners.get(event.type) || [])]) {
      if (item.once) this.removeEventListener(event.type, item.fn);
      if (typeof item.fn === 'function') item.fn.call(this, event);
      else item.fn.handleEvent(event);
    }
    if (typeof this['on' + event.type] === 'function') this['on' + event.type](event);
    if (event.bubbles && !event.stopped && this.parentNode) this.parentNode.dispatchEvent(event);
    return !event.defaultPrevented;
  }
}
// The actual pages use simple selectors, descendants, comma groups and :not.
// Fail on unsupported selectors rather than return fabricated elements.
function simple(el, selector) {
  let ok = true;
  selector = selector.replace(/:not\(([^()]*)\)/g, (_, inner) => {
    if (simple(el, inner)) ok = false;
    return '';
  });
  selector = selector.replace(/\[([^\]]+)\]/g, (_, body) => {
    const m = body.match(/^([^\s=]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s]+)))?$/);
    assert(m, 'Unsupported attribute selector: ' + body);
    const value = el.getAttribute(m[1]);
    if (value === null || (m[2] ?? m[3] ?? m[4]) !== undefined &&
      value !== (m[2] ?? m[3] ?? m[4])) ok = false;
    return '';
  });
  selector = selector.replace(/([#.])([\w-]+)/g, (_, kind, name) => {
    if (kind === '#' ? el.id !== name : !el.classList.contains(name)) ok = false;
    return '';
  });
  assert(!selector || selector === '*' || /^[\w-]+$/.test(selector), 'Unsupported selector: ' + selector);
  return ok && (!selector || selector === '*' || el.tagName.toLowerCase() === selector.toLowerCase());
}
function matches(el, selector) {
  return selector.split(/\s*,\s*/).some(group => {
    const tokens = group.trim().match(/(?:\[[^\]]*\]|[^\s])+/g) || [];
    assert(tokens.length, 'Empty selector');
    let cursor = el;
    if (!simple(cursor, tokens.pop())) return false;
    while (tokens.length) {
      const token = tokens.pop();
      cursor = cursor.parentElement;
      while (cursor && !simple(cursor, token)) cursor = cursor.parentElement;
      if (!cursor) return false;
    }
    return true;
  });
}
function escapeHTML(value) {
  return String(value).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
}
class Element extends Events {
  constructor(tag, document, attributes = {}) {
    super();
    this.tagName = tag.toUpperCase(); this.nodeType = 1; this.ownerDocument = document;
    this.attributes = Object.assign(Object.create(null), attributes);
    this.childNodes = []; this.parentNode = null; this.dataset = Object.create(null);
    this.style = {
      setProperty(name, value) { this[name] = String(value); },
      getPropertyValue(name) { return this[name] || ''; },
      removeProperty(name) { delete this[name]; }
    };
    this.checked = Object.hasOwn(attributes, 'checked');
    this.disabled = Object.hasOwn(attributes, 'disabled');
    this.classList = {
      contains: name => this.className.split(/\s+/).includes(name),
      add: (...names) => { this.className = [...new Set([...this.className.split(/\s+/).filter(Boolean), ...names])].join(' '); },
      remove: (...names) => { this.className = this.className.split(/\s+/).filter(n => !names.includes(n)).join(' '); },
      toggle: (name, force) => {
        const on = force === undefined ? !this.classList.contains(name) : !!force;
        this.classList[on ? 'add' : 'remove'](name); return on;
      }
    };
    for (const [name, value] of Object.entries(attributes)) this.setAttribute(name, value);
  }
  get id() { return this.getAttribute('id') || ''; }
  set id(v) { this.setAttribute('id', v); }
  get className() { return this.getAttribute('class') || ''; }
  set className(v) { this.setAttribute('class', v); }
  get type() { return this.getAttribute('type') || (this.tagName === 'INPUT' ? 'text' : ''); }
  get name() { return this.getAttribute('name') || ''; }
  get src() { return this.getAttribute('src') || ''; }
  set src(v) { this.setAttribute('src', v); }
  get parentElement() { return this.parentNode?.nodeType === 1 ? this.parentNode : null; }
  get children() { return this.childNodes.filter(n => typeof n !== 'string'); }
  get firstChild() { return this.childNodes[0] || null; }
  get nextSibling() { return this.parentNode?.childNodes[this.parentNode.childNodes.indexOf(this) + 1] || null; }
  get options() { return this.querySelectorAll('option'); }
  get value() {
    if (this._value !== undefined) return this._value;
    if (this.tagName === 'TEXTAREA') return this.textContent.replace(/^\r?\n/, '');
    if (this.tagName === 'SELECT') return (this.options.findLast(o => o.hasAttribute('selected')) || this.options[0])?.value || '';
    return this.getAttribute('value') ?? (this.tagName === 'OPTION' ? this.textContent.trim() : '');
  }
  set value(v) {
    const value = String(v);
    this._value = this.tagName === 'SELECT' && !this.options.some(o => o.value === value) ? '' : value;
  }
  get textContent() { return this.childNodes.map(n => typeof n === 'string' ? n : n.textContent).join(''); }
  set textContent(v) {
    for (const child of this.children) child.parentNode = null;
    this.childNodes = [String(v)];
  }
  get innerText() { return this.textContent; }
  get innerHTML() { return this.childNodes.map(n => typeof n === 'string' ? escapeHTML(n) : n.outerHTML).join(''); }
  set innerHTML(v) {
    for (const child of this.children) child.parentNode = null;
    this.childNodes = []; parseHTML(String(v), this);
  }
  get outerHTML() {
    const attributes = Object.entries(this.attributes).map(([k, v]) => ' ' + k + '="' + escapeHTML(v) + '"').join('');
    return '<' + this.tagName.toLowerCase() + attributes + '>' + this.innerHTML + '</' + this.tagName.toLowerCase() + '>';
  }
  getAttribute(name) { return this.attributes[name.toLowerCase()] ?? null; }
  hasAttribute(name) { return Object.hasOwn(this.attributes, name.toLowerCase()); }
  setAttribute(name, value) {
    name = name.toLowerCase(); this.attributes[name] = String(value);
    if (name.startsWith('data-')) this.dataset[name.slice(5).replace(/-([a-z])/g, (_, c) => c.toUpperCase())] = String(value);
  }
  removeAttribute(name) { delete this.attributes[name.toLowerCase()]; }
  appendChild(node) { return this.insertBefore(node, null); }
  insertBefore(node, before) {
    if (node.parentNode) node.parentNode.removeChild(node);
    const index = before === null ? this.childNodes.length : this.childNodes.indexOf(before);
    assert(index >= 0, 'insertBefore: reference is not a child');
    this.childNodes.splice(index, 0, node); node.parentNode = this; return node;
  }
  removeChild(node) {
    const index = this.childNodes.indexOf(node);
    assert(index >= 0, 'removeChild: node is not a child');
    this.childNodes.splice(index, 1); node.parentNode = null; return node;
  }
  remove() { if (this.parentNode) this.parentNode.removeChild(this); }
  insertAdjacentHTML(position, html) {
    const fragment = new Element('fragment', this.ownerDocument);
    parseHTML(String(html), fragment);
    let parent = this, index = this.childNodes.length;
    if (position === 'afterbegin') index = 0;
    else if (position !== 'beforeend') {
      assert(position === 'beforebegin' || position === 'afterend', 'Invalid insertion position');
      parent = this.parentNode; assert(parent, 'Insertion requires parent');
      index = parent.childNodes.indexOf(this) + (position === 'afterend' ? 1 : 0);
    }
    parent.childNodes.splice(index, 0, ...fragment.childNodes);
    for (const node of fragment.children) node.parentNode = parent;
  }
  matches(selector) { return matches(this, selector); }
  closest(selector) {
    for (let el = this; el; el = el.parentElement) if (el.matches(selector)) return el;
    return null;
  }
  querySelectorAll(selector) {
    const found = [];
    function visit(parent) {
      for (const child of parent.children) {
        if (child.matches(selector)) found.push(child);
        visit(child);
      }
    }
    visit(this); return found;
  }
  querySelector(selector) { return this.querySelectorAll(selector)[0] || null; }
  getElementsByTagName(tag) { return this.querySelectorAll(tag); }
  click() { if (!this.disabled) this.dispatchEvent(new Event('click', { bubbles: true, cancelable: true })); }
  focus() { this.ownerDocument.activeElement = this; }
  getBoundingClientRect() { return { x: 0, y: 0, top: 0, left: 0, bottom: 0, right: 0, width: 0, height: 0 }; }
}
function parseHTML(html, parent) {
  const stack = [parent];
  const tokens = /<!--[\s\S]*?-->|<![^>]*>|<\/?[a-zA-Z][^>]*>|[^<]+|</g;
  const voidTags = new Set(['area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'link', 'meta', 'param', 'source', 'track', 'wbr']);
  let m;
  while ((m = tokens.exec(html))) {
    const token = m[0], top = stack[stack.length - 1];
    if (token.startsWith('<!')) continue;
    if (token.startsWith('</')) {
      const tag = token.match(/^<\/([\w-]+)/)[1].toUpperCase();
      for (let i = stack.length - 1; i > 0; i--) {
        if (stack[i].tagName === tag) { stack.length = i; break; }
      }
    } else if (/^<[a-zA-Z]/.test(token)) {
      const tag = token.match(/^<([\w-]+)/)[1].toLowerCase();
      const el = new Element(tag, parent.ownerDocument, attrs(token.slice(tag.length + 1, -1).replace(/\/$/, '')));
      top.appendChild(el);
      if (['script', 'style', 'textarea', 'title'].includes(tag)) {
        const close = new RegExp('</' + tag + '\\s*>', 'ig');
        close.lastIndex = tokens.lastIndex;
        const end = close.exec(html);
        assert(end, 'Unclosed ' + tag);
        const raw = html.slice(tokens.lastIndex, end.index);
        el.childNodes = [tag === 'script' || tag === 'style' ? raw : decode(raw)];
        tokens.lastIndex = close.lastIndex;
      } else if (!voidTags.has(tag) && !token.endsWith('/>')) stack.push(el);
    } else top.childNodes.push(decode(token));
  }
}
function makeDocument(html) {
  const document = new Element('document', null);
  document.nodeType = 9; document.ownerDocument = document; document.readyState = 'complete';
  document.createElement = tag => new Element(tag, document);
  document.createElementNS = (_, tag) => document.createElement(tag);
  document.getElementById = id => document.querySelectorAll('*').find(el => el.id === id) || null;
  parseHTML(html, document);
  document.documentElement = document.querySelector('html');
  document.head = document.querySelector('head'); document.body = document.querySelector('body');
  document.title = document.querySelector('title')?.textContent || '';
  return document;
}
function safeCopy(value) {
  return JSON.parse(JSON.stringify(value, (_, item) =>
    typeof item === 'number' && !Number.isFinite(item) ? String(item) : item));
}
function sorted(value) {
  if (Array.isArray(value)) return value.map(sorted);
  if (!value || typeof value !== 'object') return value;
  return Object.fromEntries(Object.keys(value).sort().map(key => [key, sorted(value[key])]));
}
async function sha256(bytes) {
  // Node 24's built-in Web Crypto; no extra module required.
  return Buffer.from(await globalThis.crypto.subtle.digest('SHA-256', bytes)).toString('hex');
}
function capture(context, document) {
  const result = vm.runInContext('typeof window.__almLastNmaMetaReg === "function" ? window.__almLastNmaMetaReg() : undefined', context);
  const summary = document.getElementById('summary').textContent;
  const fit = result && typeof result === 'object' ? safeCopy(result) : undefined;
  return fit ? { class: 'FIT', summary, fit } : { class: 'REFUSE', summary, message: summary };
}
async function loadPage(appRoot) {
  assert(process.versions.node.split('.')[0] === '24', 'Node 24 required; found ' + process.version);
  appRoot = local(appRoot);
  const page = local(path.join(appRoot, 'nma-meta-reg', 'index.html'));
  const document = makeDocument(fs.readFileSync(page, 'utf8'));
  const scripts = [], skipped_scripts = [], timers = { policy: 'ignored', calls: [] };
  const storage = new Map(), events = new Events();
  let currentScript = null;
  const sandbox = {
    document, console, Event, MouseEvent: Event,
    location: { pathname: '/nma-meta-reg/index.html', search: '', hash: '' },
    localStorage: {
      getItem: key => storage.get(String(key)) ?? null,
      setItem: (key, value) => storage.set(String(key), String(value)),
      removeItem: key => storage.delete(String(key)), clear: () => storage.clear()
    },
    addEventListener: events.addEventListener.bind(events),
    removeEventListener: events.removeEventListener.bind(events),
    dispatchEvent: events.dispatchEvent.bind(events),
    setTimeout: (_, delay = 0) => {
      timers.calls.push({ script: currentScript, delay: Number(delay), action: 'ignored' });
      return timers.calls.length;
    },
    clearTimeout: () => {}
  };
  const context = vm.createContext(sandbox);
  vm.runInContext('window = globalThis; self = globalThis;', context);
  document.defaultView = sandbox;
  const scriptElements = document.querySelectorAll('script');
  for (const [index, element] of scriptElements.entries()) {
    const src = element.getAttribute('src');
    let code, descriptor;
    if (src !== null) {
      assert(!/^(?:[a-z][\w+.-]*:|\/\/)/i.test(src), 'Only local script sources allowed: ' + src);
      const file = local(path.resolve(path.dirname(page), decodeURIComponent(src.split(/[?#]/)[0])));
      const bytes = fs.readFileSync(file);
      code = bytes.toString('utf8');
      descriptor = { index, type: 'external', src, file: relative(file), sha256: await sha256(bytes) };
    } else {
      code = element.textContent;
      descriptor = { index, type: 'inline', sha256: await sha256(Buffer.from(code, 'utf8')) };
    }
    scripts.push(descriptor);
    currentScript = descriptor.file || relative(page) + '#inline-' + index;
    document.currentScript = element;
    try {
      vm.runInContext(code, context, { filename: currentScript });
      descriptor.status = 'executed';
    } catch (error) {
      if (src === null || !UI.has(path.basename(descriptor.file))) {
        throw new Error('Required script failed: ' + currentScript + ': ' + error.message, { cause: error });
      }
      descriptor.status = 'skipped';
      skipped_scripts.push({ index, script: currentScript, error: { name: error.name, message: error.message } });
    }
  }
  document.currentScript = null; currentScript = 'configuration click';
  assert(scripts.some(s => s.file?.endsWith('/shared/nma-meta-regression.js') && s.status === 'executed'),
    'Required engine script did not execute');
  for (const id of ['src', 'f-ref', 'f-predict', 'btn-run', 'summary']) assert(document.getElementById(id), 'Missing #' + id);
  assert(document.getElementById('btn-run').listeners.get('click')?.length, 'Missing run-button listener');
  const selectors = document.querySelectorAll('select').filter(el =>
    METHODS.every(method => el.options.some(o => o.value.toUpperCase() === method)));
  assert(selectors.length <= 1, 'Ambiguous method selector');
  const methodControl = selectors[0] || null;
  return { document, context, methodControl, output: {
    page: relative(page), appRoot: relative(appRoot), scripts, skipped_scripts, node_version: process.version, timers,
    method_control: methodControl ? (methodControl.id || methodControl.name || 'select') : 'absent',
    default_run: capture(context, document), records: Object.create(null)
  } };
}
function formatRows(rows) {
  return rows.map(row => {
    const labels = [row.studlab, row.treat2, row.treat1].map(String);
    assert(labels.every(label => !/[,\r\n]/.test(label)), 'Labels cannot contain commas or newlines');
    const numbers = [row.TE, row.seTE, row.covariate];
    assert(numbers.every(x => typeof x === 'number' || x === null), 'Expected numeric values or JSON null');
    // Preserve missing data for the page to handle; do not turn null into zero.
    return [...labels, ...numbers.map(x => x === null ? 'NaN' : String(x))].join(', ');
  }).join('\n');
}
function quantity(value, label) {
  assert(value && typeof value === 'object', 'Fit missing ' + label);
  for (const field of ['estimate', 'se', 'ci_lo', 'ci_hi']) assert(Object.hasOwn(value, field), 'Fit missing ' + label + '.' + field);
  return { est: value.estimate, se: value.se, ci_lo: value.ci_lo, ci_hi: value.ci_hi };
}
function runConfiguration(driver, input, method, ref, reference) {
  const { document, context, methodControl } = driver;
  const covariates = input.rows.map(row => row.covariate).filter(Number.isFinite);
  const supplied = reference && Object.hasOwn(reference, 'xbar');
  const xbar = supplied ? reference.xbar : covariates.reduce((sum, x) => sum + x, 0) / covariates.length;
  assert(Number.isFinite(xbar), 'Predict-at mean must be finite');
  document.getElementById('src').value = formatRows(input.rows);
  document.getElementById('f-ref').value = ref;
  document.getElementById('f-predict').value = '0, ' + String(xbar);
  if (methodControl) {
    methodControl.value = methodControl.options.find(o => o.value.toUpperCase() === method).value;
    assert(methodControl.value, 'Method selector rejected ' + method);
  }
  // Exactly one click, with a cleared hook: no engine calls or guessed results.
  vm.runInContext('window.__almLastNmaMetaReg = undefined; document.getElementById("btn-run").click();', context);
  const record = capture(context, document);
  Object.assign(record, { requested_method: method, reference: ref, xbar,
    method_control: driver.output.method_control,
    xbar_source: supplied ? 'results/reference.json' : 'mean of finite input covariates' });
  if (record.class === 'FIT') {
    const fit = record.fit;
    const zero = fit.predictions?.find(p => p.x === 0);
    const mean = fit.predictions?.find(p => p.x === xbar);
    assert(zero && mean, 'Fit missing requested predictions');
    assert(Array.isArray(fit.treatments), 'Fit missing treatment list');
    record.perTreatment = Object.create(null);
    for (const treatment of fit.treatments.filter(t => t !== ref)) {
      record.perTreatment[treatment] = {
        d0: quantity(zero.perTreatment[treatment], treatment + '.d0'),
        dbar: quantity(mean.perTreatment[treatment], treatment + '.dbar'),
        gamma: quantity(fit.gamma[treatment], treatment + '.gamma')
      };
    }
    for (const field of ['tau2', 'n', 'Q', 'QE', 'QEdf', 'xMean', 'method']) {
      if (Object.hasOwn(fit, field)) record[field] = fit[field];
    }
  }
  return record;
}
async function runHarness(appRoot, corpusFile, outFile, only = '') {
  corpusFile = local(corpusFile); outFile = local(outFile);
  const corpus = JSON.parse(fs.readFileSync(corpusFile, 'utf8'));
  assert(Array.isArray(corpus), 'Corpus must be an array');
  const inputs = corpus.filter(input => input.id.startsWith(only));
  assert(inputs.length, 'No inputs matched ' + only);
  const referenceFile = local(path.join(ROOT, 'results', 'reference.json'));
  const raw = fs.existsSync(referenceFile) ? JSON.parse(fs.readFileSync(referenceFile, 'utf8')) : {};
  const references = raw.records || raw;
  const driver = await loadPage(appRoot);
  for (const input of inputs) {
    assert(Array.isArray(input.rows) && Array.isArray(input.treatments), 'Invalid corpus input ' + input.id);
    for (const method of METHODS) for (const ref of [...input.treatments].sort()) {
      const key = input.id + '|' + method + '|' + ref;
      assert(!Object.hasOwn(driver.output.records, key), 'Duplicate configuration ' + key);
      driver.output.records[key] = runConfiguration(driver, input, method, ref, references[key]);
    }
  }
  const output = sorted(safeCopy(driver.output));
  fs.mkdirSync(path.dirname(outFile), { recursive: true });
  fs.writeFileSync(outFile, JSON.stringify(output, null, 2) + '\n');
  return output;
}
async function main(args = process.argv.slice(2)) {
  assert(args.length === 3 || args.length === 5 && args[3] === '--only',
    'Usage: node harness/run_page.cjs <appRoot> <corpus.json> <out.json> [--only <id-prefix>]');
  return runHarness(args[0], args[1], args[2], args[4] || '');
}
module.exports = { main, runHarness, loadPage, runConfiguration, makeDocument, formatRows, safeCopy, sha256 };
if (require.main === module) main().catch(error => { console.error(error.stack); process.exitCode = 1; });
