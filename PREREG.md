# Pre-registration — paper 28: allmeta `nma-meta-reg` vs netmeta::netmetareg()

Written 2026-10-22 ~01:10 BST, BEFORE any app output was compared with any R output. Only package source/data
structure and the netmetareg source (`netmeta:::netmetareg.netmeta`, dumped to `work/netmetareg_src.txt`) had been read.
Any later change to this file is listed in the "Amendments" section at the end with time and reason.

## App under test
allmeta `nma-meta-reg/index.html` + `shared/nma-meta-regression.js`, original = allmeta main commit
`31e48df21ba12b1d69618417387714e5d897811b` (cloned 2026-10-22 00:47). Fixes (if any) on branch `f1000/p28-nma-meta-reg`.

## Oracle (pinned, asserted fail-closed)
R 4.6.0; netmeta 3.7-0 `netmetareg()` with meta 8.5-0, metafor 5.2-1 (rma.mv engine called by netmetareg), metadat 1.6-0,
jsonlite 2.0.0. `Sys.setlocale("LC_COLLATE", "C")` is set before any fit (netmetareg chooses a multi-arm study's baseline
with `sort()`, which is locale dependent; C order = JavaScript code-unit order).

## Model scope (what is compared)
netmetareg with `consistency = TRUE, assumption = "independent"` (one interaction slope per non-reference treatment), one
numeric study-level covariate, `method.tau` in {REML, ML, FE}. netmetareg is fed **contrast-level** data
(`netmeta(TE, seTE, treat1, treat2, studlab)`), exactly the rows the app receives, so R uses V = diag(seTE^2) — the
within-study sampling covariance of multi-arm studies is NOT available to either side (documented limitation; arm-level
netmetareg fits, which add that covariance, are reported separately as an informative, non-gated difference table).
Not in scope: assumption = "common", consistency = FALSE (UMIE), factor covariates.

App input row = `studlab, trtA, trtB, yi, sei, covariate` with trtA = R treat2, trtB = R treat1, yi = R TE (the app models
yi = beta[trtB] - beta[trtA]; netmeta models TE = d[treat1] - d[treat2]) so coefficients have the same sign on both sides.
The app is driven through its page: the harness loads the scripts referenced by `nma-meta-reg/index.html` in page order and
runs the page's own inline script against a minimal simulated document (textarea, reference, predict-at fields and, if the
page has one, the method selector), then reads `window.__almLastNmaMetaReg()`. Predict-at values are set to `0, xbar_R`.

## Corpus (pre-registered; every netmeta 3.7-0 / metadat 1.6-0 network dataset with a study-level covariate)
Screen: every Rd page in metadat and netmeta whose concepts/text name network meta-analysis (13 metadat + 13 netmeta
datasets, `work/concepts.txt`). Included (numeric study-level covariate present in the data as distributed):
1. `baker2009` — netmeta::Baker2009 (identical to metadat::dat.baker2009, verified), exac/total, OR, covariate `year`.
2. `hasselblad1998` — metadat::dat.hasselblad1998, xi/ni, OR, `year`.
3–7. `linde2015.<outcome>` — netmeta::Linde2015 (metadat copy checked for identity), outcomes resp, remi, loss, loss.ae, ae; OR; `year`.
8. `linde2016.netmeta` — netmeta::Linde2016 supplied lnOR/selnOR (contrast level, all pairs of multi-arm studies), `year`.
9. `linde2016.metadat` — metadat::dat.linde2016 arm level resp/n, OR via pairwise(), `year`.
10. `smokingcessation.rob` — netmeta::smokingcessation with the netmetareg help-page covariate `rob <- rep(1:2, 12)`
    (fictitious, documented example; included because it is the oracle's own example).
Excluded (recorded): Dogliotti2014, Dong2013, Franchini2012/parkinson, Gurusamy2011, Senn2013, Stowe2010, Woods2010,
pagliaro1992 (no study-level covariate column); dietaryfat (person-years are arm level); lopez2019 (only arm-level delivery
features; `scale` is a >2-level factor, refused by netmetareg). No covariate is derived (e.g. no year parsed from labels).
Arm-level data are converted with `pairwise(..., sm = "OR")` defaults (0.5 added to zero cells, all-zero studies dropped).
Rows with missing outcome are dropped by pairwise; the row ledger records supplied vs used rows.

Configurations: each input x method.tau {REML, ML, FE} x reference = every treatment in the network.
Outcome classes per configuration (decided by R, must be matched exactly by the app):
- FIT: R returns all 2p coefficients -> numeric comparison.
- REFUSE: netmeta/netmetareg stops (e.g. "Invalid reference treatment for interaction") -> app must refuse (no numbers).
- REDUCED: rma.mv silently drops redundant coefficients (not identifiable) -> app must refuse (it does not drop columns).

Probes (pre-registered): (P1) constant covariate (baker2009, year := 2000) -> R refuses, app must refuse;
(P2) disconnected network (app built-in example + an isolated D-vs-E pair, 2 studies) -> netmeta refuses, app must refuse;
(P3) the page's built-in example data x {REML, ML, FE} x ref {A, B, C} -> FIT comparison.

## Quantities (per FIT configuration)
Per non-reference treatment k: d_k at covariate 0 (estimate, SE, 95% CI lower, upper) = R coefficient k;
gamma_k (estimate, SE, lower, upper) = R coefficient `k:covar`; d_k at xbar (estimate, SE, lower, upper), xbar = mean
covariate of the rows netmetareg used, computed by R as c'b with SE sqrt(c'Vc), normal 95% limits.
Global: tau^2 (REML/ML), k = number of rows used (exact), QE (residual heterogeneity statistic, rma.mv `QE`) and its df (exact).
CI multiplier qnorm(0.975) on both sides (rma.mv test = "z").

## Tolerances
Normalised difference |app - R| / max(1, |R|).
- FE configurations (closed form): <= 1e-9 for every quantity.
- REML/ML (iterative; rma.mv/nlminb default control as users get it): <= 1e-6 for tau^2 and every tau^2-dependent quantity
  (justification: R's optimizer stops on relative objective change, so its tau^2 carries ~1e-7 relative error).
  Two exact companions for every REML/ML FIT: (i) CONDITIONAL — netmetareg refitted with `sigma2` fixed at the app's own tau^2
  must reproduce every app coefficient/SE/limit/xbar quantity within 1e-9; (ii) OPTIMALITY — R's log-likelihood (REML or ML,
  same model) at the app's tau^2 must be >= R's log-likelihood at R's tau^2 - 1e-9 (app found at least as good an optimum).
- QE (does not depend on tau^2): 1e-9. k, df, treatment set, outcome class: exact.

## Gate
Every keyed check (configuration x quantity x treatment) must pass; coverage is keyed and exact (a missing or extra
configuration fails). The gate prints `N/N checks pass` and exits nonzero on any failure.
Planted defects (each must make the gate FAIL, recorded): (D1) one app value perturbed by 1e-8 relative; (D2) one
configuration deleted from the app output; (D3) one refusal flipped to a fit.
Reported: original page (main 31e48df) vs fixed page counts.

## Worked example (paper + figures)
Real data with a real study-level covariate, not Paper 4's network: Linde 2015 early response (Ann Fam Med 2015,
doi:10.1370/afm.1687), covariate publication year, reference Placebo, REML. Licence (CC-BY) cannot be verified from this
lane (no web access) — flagged for the coordinator; fallback candidates are the other corpus networks.

## Amendments
- A1 (2026-10-22 04:50, before any app-vs-R comparison): the conditional companion fixes rma.mv's `tau2` argument, not
  `sigma2` as written above. netmetareg's `random = ~ factor(comparison) | studlab` is an inner|outer (CS) term whose variance
  rma.mv reports as `tau2`; `sigma2` (for `~ 1 | id` terms) is 0 and passing it is silently ignored. Likewise the reference
  tau^2 is `res$tau2`. Found by the R self-test (fixed value not honoured); no app output had been compared.
- A2 (2026-10-22 ~07:00, after the first full R reference run, before any app-vs-R comparison): ORACLE DEFECT. netmetareg 3.7-0
  removes the reference column by matching the treatment label against contrmat() column names, which make.names() alters
  (e.g. "Low-dose SARI" -> "Low.dose_SARI", "rMAO-A", "Face-to-face CBT"). When the reference has such a label its column stays
  in the model and rma.mv silently drops another treatment, so the returned coefficients refer to a different reference
  (e.g. linde2015.ae|FE|Low-dose SARI: coefficients relative to TCA, with "Low.dose_SARI" itself estimated). The gated reference
  therefore passes netmeta order-preserving syntactic codes T01, T02, ... (assigned in C order of the labels with " " -> "_",
  the order netmetareg's multi-arm baseline rule uses, so the kept contrasts are unchanged) and maps all labels back.
  The raw-label run is archived as results/reference-rawlabels.json (360 configurations: 68 FIT, 89 REFUSE, 203 REDUCED) and the
  defect is reported in the paper. The informative arm-level table is restricted to REML at the first treatment (runtime).
- A3 (same time): netmetareg can stop with "Optimizer (nlminb) did not achieve convergence" (2 configurations in the raw run).
  This is an oracle failure, not a principled refusal: class NONCONV. The app must FIT; its fit is checked against netmetareg
  refitted at the app's tau^2 (12 conditional quantities per treatment at 1e-9) and k, QE, QEdf from that refit.
  A3 revised (2026-10-22 ~09:00, after a preview of app-vs-R classes; 8 NONCONV in the coded run): a non-convergence can also
  hide a non-identifiable model (rma.mv's optimiser fails before coefficients would be dropped). For each NONCONV
  configuration R also refits at a fixed tau^2 = 0.01 (no optimiser); its class decides the expectation: probe FIT -> the app
  must FIT (checked as above); probe REDUCED/REFUSE -> the app must refuse.
- A4 (same time): worked example changed from Linde 2015 early response to Linde 2015 adverse events (`linde2015.ae`), REML,
  reference Placebo, because netmetareg cannot fit early response with a year interaction for every treatment (NRI's slope is
  not identifiable: REDUCED for all 24 configurations), whereas all 24 adverse-event configurations fit.
- A5 (same time, after the first app-vs-R preview): NUMERICAL CONDITIONING OF THE ORACLE. With publication year (~2000) entered
  uncentred, netmetareg's design is ill-conditioned: closed-form FE results differed from the app by up to 7.5e-8 (normalised),
  R's REML tau^2 differed by up to 1.3e-5 between references that define the same model (the app's tau^2 was identical to 16
  digits across them), and rma.mv declared "Model matrix not of full rank" for 6 baker2009 configurations that are identifiable.
  The gated reference therefore fits netmetareg on covariate - s, s = round(mean covariate of the input) (integer; exact
  reparametrisation for integer covariates), and reports every quantity on the data scale (d0 = prediction at data covariate
  0 via c'b with SE sqrt(c'Vc); dbar at the data-scale mean of used rows). The unshifted coded run is archived as
  results/reference-unshifted.json and reported (Table: oracle variants). Tolerances unchanged. Check on 4 configurations
  before relaunch: FE max difference 2.0e-14; REML 5.0e-8; R's tau^2 now within 1.3e-9 of the app.
- A6 (2026-10-22 ~10:45, AFTER the first complete gate run). Pre-registered gate result with rma.mv's default optimiser
  control (archived: results/*-defaultcontrol.*): fixed page 9,301/9,312, original page 1,251/9,312. All 11 fixed-page
  failures are REML/ML tau^2-dependent quantities with normalised differences 1.02e-6 to 2.77e-6 (tolerance 1e-6), while
  every exact companion passed: 2,556 conditional checks (netmetareg refitted at the app's tau^2) within 1.6e-11, and the
  app's log-likelihood >= R's in 54/54 fits. Hence R's default nlminb stop (it fails to converge when rel.tol is tightened)
  is the limiting factor. On linde2015.ae|REML|Hypericum the R tau^2 was 1.2e-7 (default), 1.5e-8 (BFGS), 7.4e-9
  (Nelder-Mead) and 8.7e-10 (nlm, gradtol = steptol = 1e-14) from the app's value. The gated reference therefore passes
  control = list(optimizer = "nlm", gradtol = 1e-14, steptol = 1e-14) through netmetareg's `...` for REML/ML (default
  control as fallback on error, recorded per configuration); tolerances unchanged. The paper reports BOTH the pre-registered
  default-control result and the amended result.
  A6 REVISED (2026-10-22 ~12:40): the nlm variant was run in full and was WORSE (fixed 9,218/9,312; archived as
  results/*-nlmtight.*): in 7 fits nlm errored (default used) and in 5 it stopped early, once at a lower likelihood
  (baker2009|REML|Fluticasone: logLik -7.3126 vs -7.2514 with default control). It is withdrawn. Instead, the gated REML/ML
  reference starts from netmetareg's default estimate t0 and polishes it to the root of R's own likelihood score: central
  differences of rma.mv's log-likelihood at FIXED tau^2 on netmetareg's own model frame (reconstruction asserted to reproduce
  netmetareg's coefficients and logLik at t0), uniroot, tau^2 = 0 kept when the one-sided score at 0 is <= 0; the record is
  netmetareg refitted at the root (tau2 argument) and must have logLik >= the default fit's - 1e-10. tau2_default and
  logLik_default are kept in every record. Spot check (5 hardest configurations): worst normalised difference 7.1e-9.
