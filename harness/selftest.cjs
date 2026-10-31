'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { main, loadPage, runConfiguration, makeDocument, formatRows, safeCopy, sha256 } = require('./run_page.cjs');
const root = path.resolve(__dirname, '..');
function assert(ok, message) { if (!ok) throw new Error(message); }

async function selftest() {
  const appRoot = path.join(root, 'app', 'original');
  let corpusFile = path.join(root, 'data', 'corpus.json');
  const temporary = path.join(__dirname, 'tmp');
  fs.mkdirSync(temporary, { recursive: true });
  let fallback = false;
  if (!fs.existsSync(corpusFile)) {
    fallback = true;
    const document = makeDocument(fs.readFileSync(path.join(appRoot, 'nma-meta-reg', 'index.html'), 'utf8'));
    const rows = document.getElementById('src').value.trim().split(/\r?\n/).map(line => {
      const [studlab, treat2, treat1, TE, seTE, covariate] = line.split(/\s*,\s*/);
      return { studlab, treat1, treat2, TE: Number(TE), seTE: Number(seTE), covariate: Number(covariate) };
    });
    assert(rows.length === 10, 'Expected ten original built-in rows');
    const input = { id: 'example.builtin', source: 'app/original/nma-meta-reg/index.html default textarea',
      sm: 'MD', covariate_name: 'covariate', rows,
      treatments: [...new Set(rows.flatMap(row => [row.treat1, row.treat2]))].sort(),
      supplied_rows: rows.length, used_rows: rows.length };
    corpusFile = path.join(temporary, 'example-corpus.json');
    fs.writeFileSync(corpusFile, JSON.stringify([input], null, 2) + '\n');
  }
  const outFile = path.join(temporary, 'selftest-output.json');
  const output = await main([appRoot, corpusFile, outFile, '--only', 'example.builtin']);
  assert(output.default_run.class === 'FIT', 'Default on-load run did not produce a fit');
  assert(output.default_run.fit.n === 10, 'Default run did not use ten rows');
  assert(JSON.stringify(output.default_run.fit.predictions.map(p => p.x)) === '[40,50,60,70]',
    'HTML predict-at default was not preserved');
  assert(output.default_run.fit.reference === 'A', 'HTML reference default was not preserved');
  const expectedKeys = ['REML', 'ML', 'FE'].flatMap(method => ['A', 'B', 'C'].map(ref => 'example.builtin|' + method + '|' + ref)).sort();
  assert(JSON.stringify(Object.keys(output.records)) === JSON.stringify(expectedKeys), 'Configuration keys differ');
  assert(Object.values(output.records).every(record => record.class === 'FIT'), 'Expected nine FIT configurations');
  assert(output.method_control === 'absent', 'Original page unexpectedly has a method selector');
  assert(output.scripts.every((script, index) => script.index === index && /^[a-f0-9]{64}$/.test(script.sha256)),
    'Script order or hashes are missing');
  assert(output.scripts.filter(script => script.type === 'inline').every(script => script.status === 'executed'),
    'An inline script was skipped');
  assert(await sha256(Buffer.from('abc')) === 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
    'SHA-256 failed');
  const before = fs.readFileSync(outFile, 'utf8');
  await main([appRoot, corpusFile, outFile, '--only', 'example.builtin']);
  assert(fs.readFileSync(outFile, 'utf8') === before, 'Output is not deterministic');

  const driver = await loadPage(appRoot);
  const input = JSON.parse(fs.readFileSync(corpusFile, 'utf8')).find(item => item.id === 'example.builtin');
  const fit = runConfiguration(driver, input, 'REML', 'B', { xbar: 57.125 });
  assert(fit.fit.reference === 'B' && fit.fit.predictions[1].x === 57.125, 'Reference/predict-at controls were not applied');
  const snapshot = JSON.stringify(fit);
  const refuse = runConfiguration(driver, { ...input, rows: input.rows.slice(0, 2) }, 'FE', 'A');
  assert(refuse.class === 'REFUSE' && refuse.message.includes('Need \u2265 4'), 'Stale fit leaked into a refusal');
  assert(JSON.stringify(fit) === snapshot, 'Captured fit mutated after another run');
  const constant = runConfiguration(driver, {
    ...input, rows: input.rows.map(row => ({ ...row, covariate: 2000 }))
  }, 'ML', 'A');
  assert(constant.class === 'REFUSE' && constant.message.includes('Fit failed:'), 'Engine refusal was not captured');
  const dom = makeDocument('<html><head></head><body><textarea id="t">A &amp; B</textarea><input id="i" value="1.25"><select id="m"><option value="ML">ML</option><option value="FE" selected>FE</option></select></body></html>');
  assert(dom.getElementById('t').value === 'A & B' && dom.getElementById('i').value === '1.25' &&
    dom.getElementById('m').value === 'FE', 'Form defaults failed');
  dom.getElementById('m').value = 'ML';
  assert(dom.getElementById('m').value === 'ML', 'Method selection failed');
  const precise = { ...input.rows[0], TE: 0.12345678901234566 };
  const fields = formatRows([precise]).split(', ');
  assert(fields[1] === precise.treat2 && fields[2] === precise.treat1 && Number(fields[3]) === precise.TE,
    'Mapping/precision failed');
  assert(JSON.stringify(safeCopy([NaN, Infinity, -Infinity])) === '["NaN","Infinity","-Infinity"]',
    'Nonfinite serialization failed');
  console.log('PASS: default FIT (n=10); 9/9 configurations FIT; deterministic output; controls, precision, and stale-fit refusal checks pass.');
  console.log('Scripts: ' + output.scripts.length + '; skipped: ' + output.skipped_scripts.length +
    '; timers: ' + output.timers.policy + '; method control: ' + output.method_control + '.');
  for (const skip of output.skipped_scripts) {
    console.log('Skipped ' + skip.script + ': ' + skip.error.name + ': ' + skip.error.message);
  }
  console.log('Corpus: ' + (fallback ? 'temporary built-in example' : 'data/corpus.json') +
    '; output: harness/tmp/selftest-output.json');
}
selftest().catch(error => { console.error(error.stack); process.exitCode = 1; });
