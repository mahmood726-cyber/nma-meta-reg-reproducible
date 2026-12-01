# Network meta-regression in the browser: validation against netmeta::netmetareg

Validated page: allmeta `nma-meta-reg` (`nma-meta-reg/index.html` and
`shared/nma-meta-regression.js`). Original: commit
`31e48df21ba12b1d69618417387714e5d897811b`, archived in `app/original/`.
Fixed: branch `f1000/p28-nma-meta-reg`, commit `df7a2fef9b9b72b01948dadb66977f45f2510e2d`, in `app/fixed/`.
Upstream: https://github.com/mahmood726-cyber/allmeta.
Release: cites allmeta `v1.10.0` (https://github.com/mahmood726-cyber/allmeta/releases/tag/v1.10.0); DOI: `10.5281/zenodo.24515927`. The validated bytes are allmeta commit `df7a2fef9b9b72b01948dadb66977f45f2510e2d`, an ancestor of v1.10.0 and not byte-identical to v1.10.0; see the paper's refreeze trace (12 Nov 2026).

The protocol is [PREREG.md](PREREG.md), including amendments A1-A5.
Original: **1251/9312 checks pass**.
Fixed: **9312/9312 checks pass**.
Counts are from the final gate run, `results/table1.csv` (TOTAL row); `validate.R` reproduces them.

## What is validated

The model is `netmeta::netmetareg(consistency = TRUE, assumption = "independent")`,
with a single numeric study-level covariate, one interaction slope per
non-reference treatment, and REML, ML or fixed-effect (FE) estimation.
Pins: **R 4.6.0, netmeta 3.7-0, meta 8.5-0, metafor 5.2-1, metadat 1.6-0,
jsonlite 2.0.0**. `R/versions.R` rejects other versions and sets
`LC_COLLATE = "C"` before fitting: treatment order determines multi-arm baselines.

Both sides receive contrast-level input. R uses
`netmeta(TE, seTE, treat1, treat2, studlab)`; page rows are
`studlab, trtA, trtB, yi, sei, covariate`, with `trtA = treat2`,
`trtB = treat1`, `yi = TE`, and `sei = seTE`.
Thus `yi = beta[trtB] - beta[trtA]` and `TE = d[treat1] - d[treat2]`
have the same sign. The fixed model keeps study-baseline contrasts for multi-arm
studies, with random-effect correlation 0.5. Sampling covariance remains
`V = diag(seTE^2)`; it is distinct from the random-effect correlation.

For each non-reference treatment the gate compares estimates, SEs and normal
95 percent confidence limits for effects at covariate zero (`d0`), interaction slopes
(`gamma`) and effects at the mean covariate of retained rows (`dbar`).
Predictions use `c'b`, SE `sqrt(c'Vc)`, and `qnorm(0.975)`.
Global quantities are REML/ML tau-squared, retained-row count `k`, residual
heterogeneity `QE` and its degrees of freedom `QEdf`.

Normalised differences are `abs(app - R) / max(1, abs(R))`.

| Check | Tolerance |
|---|---|
| FE estimates, SEs and limits | 1e-9 |
| REML/ML tau-squared and quantities depending on it | 1e-6 |
| QE (independent of tau-squared) | 1e-9 |
| Configuration coverage, treatment sets, k, df and class semantics | Exact |
| CONDITIONAL: R refitted at the app's tau-squared | 1e-9 for all estimates, SEs and limits |
| OPTIMALITY: R log-likelihood at the app's tau-squared | At least R's optimised log-likelihood minus 1e-9 |

Both companions apply to every REML/ML oracle FIT. A1 fixes `rma.mv`'s
`tau2` argument, including zero, rather than `sigma2`.
NONCONV uses A3's separate procedure below. Missing or extra configurations fail.
Planted numeric, coverage and refusal defects must also be rejected.

## Corpus

PREREG records screening every Rd page identifying network meta-analysis in
netmeta 3.7-0 and metadat 1.6-0: 13 datasets in each package.
The corpus contains **13 inputs including probes**.

| Input | Source / outcome | Covariate |
|---|---|---|
| `baker2009` | netmeta::Baker2009, exac/total, OR | year |
| `hasselblad1998` | metadat::dat.hasselblad1998, xi/ni, OR | year |
| `linde2015.resp` | netmeta::Linde2015, early response, OR | year |
| `linde2015.remi` | netmeta::Linde2015, remission, OR | year |
| `linde2015.loss` | netmeta::Linde2015, loss to follow-up, OR | year |
| `linde2015.loss.ae` | netmeta::Linde2015, loss due to adverse events, OR | year |
| `linde2015.ae` | netmeta::Linde2015, adverse events, OR | year |
| `linde2016.netmeta` | netmeta::Linde2016, supplied lnOR/selnOR contrasts | year |
| `linde2016.metadat` | metadat::dat.linde2016, resp/n, OR | year |
| `smokingcessation.rob` | netmeta::smokingcessation | Fictitious `rob <- rep(1:2, 12)` from netmetareg help |
| `probe.constcov` | Baker contrasts with constant covariate | year set to 2000 |
| `probe.disconnected` | Built-in example plus isolated D/E studies | Supplied covariate |
| `example.builtin` | Original page's built-in example | Supplied covariate |

Excluded for lacking a study-level covariate: Dogliotti2014, Dong2013,
Franchini2012/parkinson, Gurusamy2011, Senn2013, Stowe2010, Woods2010 and
pagliaro1992. Dietaryfat supplies arm-level person-years; lopez2019 supplies
arm-level delivery features and a `scale` factor with more than two levels.
No covariate is inferred from labels.
Arm-level sources use `pairwise(..., sm = "OR")` defaults, including the
0.5 zero-cell correction and omission of unusable contrasts.
[data/row-ledger.csv](data/row-ledger.csv) records supplied, used and dropped
rows and reasons; [data/dataset-ledger.csv](data/dataset-ledger.csv) records
inclusions and exclusions.

Every input is crossed with REML, ML and FE and every treatment as reference.
Final configurations: 360; supplied rows: 939;
retained input contrasts: 793; dropped candidate contrasts:
97. Source rows may be arms, wide studies or contrasts; the
ledgers preserve these units. A model's retained rows are recorded separately.

| Oracle class | Required app behaviour | Final configurations |
|---|---|---:|
| FIT: all expected effects and slopes returned | FIT and numeric agreement | 81 |
| REFUSE: netmeta/netmetareg rejects the configuration | Refuse without numbers | 111 |
| REDUCED: R drops redundant coefficients | Refuse, without fitting a reduced model | 168 |
| NONCONV: oracle optimiser fails | Fixed-tau-squared probe decides FIT or refusal under A3 | 0 |

## Oracle defects and amendments

**A2: reference-label defect in netmetareg 3.7-0.** Reference-column removal
matches treatment labels against design-column names altered by `make.names()`.
For labels such as `Low-dose SARI`, the reference column can remain while a
different treatment is dropped, changing the effective reference.
The gated oracle uses syntactic codes `T01`, `T02`, etc., assigned in C order
after replacing spaces with underscores, preserving the multi-arm baseline
selection, then maps labels back. Raw-label evidence:
[results/reference-rawlabels.json](results/reference-rawlabels.json).

**A5: ill-conditioning of the uncentred covariate.** Publication years make the
uncentred design ill-conditioned, affecting closed-form estimates, optimisation
and rank decisions. The gated oracle fits `covariate - s`, where
`s = round(mean(input covariate))`, and reports predictions and uncertainty on
the data scale. This is a reparameterisation, exact for the integer covariates
here; tolerances are unchanged. Coded, unshifted evidence:
[results/reference-unshifted.json](results/reference-unshifted.json).
The coded, shifted oracle is [results/reference.json](results/reference.json).

**A3: non-convergence.** An `nlminb` convergence failure is an oracle failure,
not automatically a principled refusal. R refits at fixed tau-squared 0.01 to
check identifiability without optimisation. Probe FIT requires an app FIT,
checked against R refitted at the app's tau-squared: conditional quantities at
1e-9, k and QEdf exactly, and QE at 1e-9. Probe REDUCED or REFUSE requires
app refusal. There is no optimality claim against a failed R optimum.

**A1** corrects `sigma2` to `tau2` in conditional fits.
**A4** changes the worked example to Linde 2015 adverse events
(`linde2015.ae`), REML, reference Placebo, because the early-response
interaction model is not fully identifiable.

## Reproduce

Requirements: the pinned R and packages above; Python 3 with its standard
library for the verifier; Node 24 only to regenerate page captures.
Validation scripts install no packages. Set `R_LIBS_USER` / `R_LIBS` to the
pinned libraries. Run from the archive root:

```text
Rscript --no-environ validate.R
python analysis/verify_archive.py
```

Final R validation runtime: **2 h 32 min (9093 s wall clock; R 4.6.0 on Windows 11, host shared with other jobs; 31 Oct 2026)**.
`validate.R` checks versions and the full SHA-256 inventory, refuses an existing
`.validate-work/`, rebuilds the corpus and refits the oracle. It requires corpus
equality and fresh reference numeric leaves within absolute 1e-12 of the archive,
with identical structure and classes. It compares both archived page captures
with fresh R results and conditional fits, writes checks and tables under
`.validate-work/`, and compares tables with archived versions when present.
Observed counts must match reviewer-owned `expected/paper_values.json`;
missing expected counts cause a nonzero exit. All fixed checks must pass, and
planted defects must be rejected. A successful final line has the form:

```text
9312/9312 checks pass
```

R validation reuses archived page observations. To regenerate them, with
`results/reference.json` available for the R prediction means:

```text
node harness/run_page.cjs app/original data/corpus.json results/app-original.json
node harness/run_page.cjs app/fixed data/corpus.json results/app-fixed.json
node harness/selftest.cjs
```

The Node harness uses built-ins, loads referenced scripts in page order, executes
the inline page code, fills controls, clicks Run and reads
`window.__almLastNmaMetaReg()`. Prediction points are zero and R's retained-row
mean when available. Captures record script hashes, skipped UI scripts, ignored
timers and method-control availability. An absent original selector is recorded;
the harness does not manufacture FE or ML support.

For finalisation, the reviewer supplies `expected/paper_values.json` with
`original` and `fixed` objects, each with integer `passed` and `checks`,
fills the README tokens and fixed commit, and finishes the intended outputs.
Regenerate the inventory last:

```text
Rscript --no-environ tools/make_inventory.R
```

Then run validation and the verifier from a clean archive without an existing
`.validate-work/`. Preserve previous validation output before a new run.
Subsequent changes to inventoried files require a new inventory.
The verifier checks exact file coverage and SHA-256 bytes, both app manifests,
optional upstream blob evidence, amendment headers A1-A5, unfilled README tokens,
local-path hygiene and citation release placeholders. It prints `ARCHIVE PASS`
only when all its checks pass; failures exit with status 1.
Release placeholders are intentionally retained at this preparation stage.

Assembly issues noted while drafting this README (stale inventory, absent
`expected/paper_values.json`, NONCONV handling in `R/tables.R`, figure scripts
targeting `linde2015.resp`) were resolved before the final run: the figure
scripts target A4's `linde2015.ae|REML|Placebo`.
Figure 1 (`figures/out/`) was captured in headless Microsoft Edge 155.0.4283.62;
`figures/check_figure_values.py` found all 114 displayed values within 1e-12 of
`results/app-fixed.json`. Known cosmetic defects of the page's effect-by-covariate plot
(panel C), not fixed here: legend labels are truncated at the right edge, and
series colours repeat (Hypericum and TCA share a colour, as do Low-dose SARI and rMAO-A).
The optional `app/original/source-manifest.json` is absent, so upstream blob
verification prints a skip note; app SHA-256 checks still apply.

## Faults found and fixed in the app

Counts are gate checks (`results/checks-original.csv`, `results/checks-fixed.csv`)
in the configurations each fault bears on; the strata overlap and are not additive.
PM: REML configurations of oracle class FIT. Multi-arm: FIT configurations of inputs
with at least one retained multi-arm study (`data/row-ledger.csv`). FE/ML: FE and ML
configurations of class FIT. Refusal: configurations of class REFUSE or REDUCED
(`results/reference.json`). The page footer's parity claim and sign explanation were
also corrected; that is a textual change with no counted check, so it has no row here.

| Original fault | Fixed behaviour | Original passed / total | Fixed passed / total |
|---|---|---:|---:|
| PM instead of REML | REML optimisation with conditional and optimality checks | 413/3597 | 3597/3597 |
| All multi-arm contrasts treated as independent and all used | Study-baseline contrasts with random-effect correlation 0.5 | 582/8616 | 8616/8616 |
| No FE or ML selection | Explicit REML, ML and FE selector and fitting methods | 568/5436 | 5436/5436 |
| No oracle-compatible refusal semantics | Refuse disconnected, constant-covariate and non-identifiable models without numeric fits | 270/279 | 279/279 |

## Limits

- The gate uses a Node simulated DOM, not a browser. Ignored timers and skipped UI
  helpers are recorded. Browser layout, accessibility and download behaviour are
  not established by the gate. Edge is used only for the figure workflow.
- Contrast-level input does not model within-study sampling covariance of
  multi-arm studies. The informative arm-level results in
  [results/reference-arm.json](results/reference-arm.json) include that
  information where available and are not gated. They are restricted to REML
  at the first treatment and do not establish parity for arm-level analysis.
- `assumption = "common"` and UMIE (`consistency = FALSE`) are not implemented
  in this scope. Only a single numeric study-level covariate is supported;
  multiple and factor covariates are outside scope.
- Only R 4.6.0 and the pinned packages are supported. Other versions and future
  app revisions are not assumed equivalent.

## Layout

| Path | Contents |
|---|---|
| `app/original/`, `app/fixed/` | Page snapshots, assets, SHA-256 manifests and upstream licences |
| `data/` | Corpus and dataset/row ledgers, including smoke subset |
| `results/` | App captures, oracle variants, informative arm-level results and run evidence |
| `R/` | Corpus construction, oracle, conditional fits, comparison, tables and planted defects |
| `harness/` | Node page driver and self-test |
| `figures/` | Edge capture, value checking and PNG/TIFF conversion scripts |
| `analysis/` | Standard-library archive verifier |
| `tools/` | SHA-256 inventory generation and checking |
| `tasks/` | Implementation tasks and notes |
| `expected/` | Reviewer-supplied final counts, required before validation |
| `.validate-work/` | Fresh validation output, excluded from the inventory |

`PREREG.md` records the protocol; `validate.R` runs fresh R validation;
`SOURCE_SHA256.json` inventories the archive; `CITATION.cff` and `.zenodo.json`
supply citation/deposit metadata. The [MIT licence](LICENSE) applies to archive
tooling. App snapshots retain their licences; datasets retain upstream terms.
