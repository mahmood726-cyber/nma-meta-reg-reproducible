# Codex task 6 — archive documentation and verifier (paper 28)

Work only inside this folder. Read PREREG.md (incl. amendments A1–A5), validate.R, R/*.R, harness/*.cjs, figures/*, and the model
archive README at ../work/p17/correlation-ma-reproducible/README.md (style model; do not copy its numbers).
Leave every number that is not yet known as a token `{{NAME}}` (e.g. `{{FIXED_PASS}}/{{FIXED_N}}`); the reviewer fills them from
the final run. Never invent numbers.

1. README.md — sections: title "Network meta-regression in the browser: validation against netmeta::netmetareg";
   validated page (allmeta nma-meta-reg, original commit 31e48df21ba12b1d69618417387714e5d897811b; fixed = branch
   f1000/p28-nma-meta-reg commit {{FIX_COMMIT}}); release placeholders `<ALLMETA_RELEASE>` / `<ALLMETA_RELEASE_DOI>`;
   What is validated (model scope, oracle pins, contrast-level input, sign mapping, tolerances, conditional + optimality
   companions); Corpus (13 inputs incl. probes; screening; exclusions; configuration classes FIT/REFUSE/REDUCED/NONCONV);
   Oracle defects and amendments (A2 make.names reference defect in netmetareg 3.7-0; A5 ill-conditioning of uncentred
   covariate; A3 non-convergence) with the archived evidence files (results/reference-rawlabels.json,
   results/reference-unshifted.json); Reproduce (`Rscript --no-environ validate.R` from the root, runtime {{RUNTIME}};
   `python analysis/verify_archive.py`; node harness commands to regenerate app outputs); Faults found and fixed in the app
   (table with {{...}} counts: PM instead of REML; multi-arm contrasts treated as independent and all used; no FE/ML;
   no refusal semantics; footer's false parity claim); Limits (Node simulated DOM not a browser for the gate; Edge used only
   for figures; contrast-level input so within-study covariance of multi-arm studies is not modelled — informative arm-level
   table results/reference-arm.json; assumption "common" and UMIE not implemented; single covariate; R 4.6.0 only);
   Layout (folders). MIT licence for archive tooling.
2. CITATION.cff (cff-version 1.2.0; title as above; authors Mahmood Ahmad (ORCID 0000-0001-9107-3704), Gabriel Kwaku
   Agbeshie (ORCID 0009-0009-6135-7111), Qudsia Fatimah Hussain, Ann Kalu (ORCID 0009-0001-9412-0198), Andrew Woo — in this
   order; version 1.0.0; license MIT; references the allmeta release `<ALLMETA_RELEASE>` doi `<ALLMETA_RELEASE_DOI>`).
3. .zenodo.json with the same metadata (upload_type software, creators with affiliations: MA "Tahir Heart Institute, Rabwah,
   Pakistan"; GKA "TUM School of Medicine and Health, Technical University of Munich, Munich, Germany"; QFH "Barnet Hospital";
   ANK "UCL Medical School, University College London, London, UK"; AW "City St George's, University of London, London, UK"),
   related_identifiers isSupplementTo `<ALLMETA_RELEASE_DOI>`.
4. analysis/verify_archive.py (stdlib only): (a) SOURCE_SHA256.json covers exactly every file (excluding .git/, .validate-work/,
   the manifest) with matching SHA-256; (b) app/original and app/fixed match their app-sha256.json; (c) app/original matches the
   upstream blobs listed in app/original/source-manifest.json if present (skip with a printed note if absent);
   (d) PREREG.md contains the amendment headers A1..A5; (e) README has no unfilled `{{` tokens (fail if any);
   (f) no absolute local paths (C:/Users) in README/CITATION/.zenodo.json; (g) CITATION.cff and .zenodo.json contain the
   placeholders. Print `ARCHIVE PASS` or the failures and exit 1.
List files written and doubts. Node/Python cannot run in your sandbox; write carefully.
