# Codex task 5 — figure capture from the real page in headless Edge (paper 28)

Work only inside this folder. No npm packages (Node 24 built-ins only: http, fs, path, child_process, global WebSocket/fetch).
Python 3.13 with Pillow 12 is available. You cannot execute node/python/msedge in your sandbox: write careful code; the
reviewer runs it.

## figures/capture.cjs
`node figures/capture.cjs <appRoot> <corpus.json> <outDir>`
1. Start a static HTTP server on 127.0.0.1 (random free port) serving <appRoot> (the folder containing nma-meta-reg/, shared/, hub/),
   correct MIME types, no directory listing, refuse paths outside the root.
2. Launch Edge: "C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe" --headless=new --disable-gpu --no-first-run
   --no-default-browser-check --user-data-dir=<outDir>/.edge-profile --remote-debugging-port=0 --window-size=1400,1000
   --force-device-scale-factor=3 about:blank. Read the DevTools port from <profile>/DevToolsActivePort. Connect with the global
   WebSocket to the page target (GET http://127.0.0.1:<port>/json/list via fetch).
3. Navigate to http://127.0.0.1:<srv>/nma-meta-reg/index.html, wait for load. Set the worked example exactly as a user would via
   Runtime.evaluate: textarea #src = rows of input `linde2015.resp` from corpus.json in app format
   `studlab, trtA, trtB, yi, sei, covariate` with trtA = treat2, trtB = treat1, yi = TE (String(number)); #f-ref = "Placebo";
   #f-method = "REML" (if the element exists); #f-predict = "1975, 1985, 1995, 2005"; dispatch input/change events; click #btn-run.
   Hide only #hub-back (style.display = none) and record that.
4. Capture (Page.captureScreenshot, PNG, captureBeyondViewport, clip to element bounding boxes from DOM.getBoxModel / getBoundingClientRect):
   panel A = the left input <section class="panel"> ; panel B = the right results section (summary cards, beta, gamma, prediction table);
   panel C = the prediction plot (.plot). Save figures/png/fig1A.png, fig1B.png, fig1C.png (in outDir).
5. Also save outDir/page-state.json: the fit object window.__almLastNmaMetaReg() (JSON), the text of #summary, the inner text
   of #beta, #gamma, #pred tables, Edge version (Browser.getVersion), the data rows used, and SHA-256 of index.html and the engine.
6. Close Edge and the server cleanly; exit nonzero on any failure; timeouts 60 s.

## figures/totiff.py
`python figures/totiff.py <outDir>`: for each png in <outDir>/png: convert to RGB (white background), downscale only if wider than
3000 px (LANCZOS), save TIFF with compression="tiff_lzw", dpi=(300,300) to <outDir>/tiff/<name>.tif and a matching PNG copy for the
docx to <outDir>/docx/<name>.png. Then re-open every TIFF with PIL and assert mode RGB, compression tiff_lzw, dpi >= 300; print a
table name/width/height/dpi/compression/mode and write <outDir>/tiff-check.json.

## figures/check_figure_values.py
`python figures/check_figure_values.py <outDir>/page-state.json <results/app-fixed.json>`: the page-state fit (tau2, gamma, beta_at_mean)
must equal the harness record for key `linde2015.resp|REML|Placebo` (gamma est/se and tau2 within 1e-12 relative); print PASS/FAIL.
List files written and doubts.
