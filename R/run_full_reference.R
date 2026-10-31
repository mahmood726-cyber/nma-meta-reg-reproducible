# Rscript --no-environ R/run_full_reference.R   (from the archive root)
# Builds data/corpus.json and the netmetareg reference results/reference.json (+ reference-arm.json, informative).
source("R/reference.R")
build_corpus(out_dir = "data")
run_reference("data/corpus.json", out_dir = "results")
