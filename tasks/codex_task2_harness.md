# Codex task 2 — Node page harness for the allmeta nma-meta-reg page (paper 28)

Work ONLY inside this folder (nma-meta-reg-reproducible). Read PREREG.md first (binding; do not edit it).
No network, no npm install: use only Node 24 built-ins (vm, fs, path). No jsdom/linkedom.

Write `harness/run_page.cjs`:
`node harness/run_page.cjs <appRoot> <corpus.json> <out.json> [--only <id-prefix>]`
where appRoot is e.g. app/original (it contains nma-meta-reg/index.html and the referenced ../shared, ../hub files).

1. Parse `<appRoot>/nma-meta-reg/index.html`. Collect, IN DOCUMENT ORDER, every `<script src=...>` and every inline `<script>`.
   Resolve src relative to the page. Record the list (with sha256 of each external file and of each inline block) in the output.
2. Build a minimal simulated document sufficient for the page: elements by id from the HTML (at least `src` textarea, `f-ref`,
   `f-predict`, `btn-run`, `summary`, `beta`, `gamma`, `pred`, `pred-head-host`, `plot-host`, `alm-flow-mount`, `alm-cite-mount`,
   and if present a method selector — discover ids from the HTML generically: every element with an id gets a stub with
   value/innerHTML/textContent/style/classList/addEventListener/dispatchEvent/insertAdjacentHTML/querySelector/setAttribute etc.).
   Initial `.value` of inputs/textarea/select must come from the HTML (textarea text, input value attribute, selected option).
   document.querySelector('#beta tbody') etc must work for the selectors the page uses. readyState = "complete".
3. Execute in one vm context, with window === globalThis, in page order: the engine script (`shared/nma-meta-regression.js`) and
   the page's inline scripts MUST run and MUST NOT throw. The UI-only scripts (app-flow, citation, autosave, a11y-landmarks,
   results-export, chart-export-auto) are executed too; if one throws because the stub lacks something, catch it, record the
   script and error in the output `skipped_scripts` list, and continue (do not fake success). Timers: run setTimeout callbacks
   synchronously up to a small bound or ignore them, recorded.
4. For each corpus input and configuration (input x method x reference; methods REML, ML, FE): set the textarea to the input rows
   in app format `studlab, trtA, trtB, yi, sei, covariate` with trtA = treat2, trtB = treat1, yi = TE (PREREG mapping), numbers
   written with full round-trip precision (String(x) of the JS double parsed from JSON); set `f-ref` to the reference; set
   `f-predict` to `0, <xbar>` where xbar is taken from results/reference.json for that key if present (else the mean covariate of the
   input rows); if the page has a method selector set it to the method (if the page has none, record `method_control: "absent"`);
   then click `btn-run` (dispatch the click listener) exactly as a user would.
   Capture: `window.__almLastNmaMetaReg` — BEFORE each run set it to undefined so a stale fit is never read; after the run, if it is
   a function, call it and store a deep copy of the returned fit (JSON-safe; NaN/Infinity as strings); also store the text of
   `#summary` (to detect refusal messages such as "Fit failed: ..." / "Need ≥ 4 ...").
   Classify: FIT if a fit object was produced, else REFUSE with the summary text as message.
   From a FIT record per non-reference treatment: d0 = predictions[x=0], dbar = predictions[x=xbar], gamma = fit.gamma[k]
   (est/se/ci_lo/ci_hi) and global tau2, n (rows used), Q, QE/QEdf if the fit has them, xMean, method if reported.
5. Output JSON: {page, appRoot, scripts:[...], skipped_scripts:[...], node_version, records: {"<input>|<method>|<ref>": {...}}}.
   Keys must equal the reference keys (input|method|ref). Deterministic output (sorted keys).

Write `harness/selftest.cjs`: runs the harness on app/original with only `example.builtin` and asserts the page's default run
(on load) produced a fit, prints a short summary. Run it and report the output.
Only data/corpus.json may be missing when you start; if so, create a tiny temporary corpus file under harness/tmp/ for the self-test
with the example.builtin rows (format described in tasks/codex_task1_R.md) and delete nothing else.
At the end list every file written and every assumption.
