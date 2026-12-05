sg <- commandArgs(trailingOnly = TRUE)[[1]]
repo <- "L:/Proj_acess_oport/git_rafa/padronizacao_cnefe"
.libPaths(c(file.path(repo, "renv/library/windows/R-4.6/x86_64-w64-mingw32"), .libPaths()))
suppressPackageStartupMessages({library(arrow); library(data.table)})
bench <- file.path(Sys.getenv("TEMP"), "claude/bench")
casos <- list.dirs(file.path(bench, "run_new/data/cnefe_agregados_particionados/2022/bench"), recursive = FALSE, full.names = FALSE)
res <- rbindlist(lapply(casos, function(cs) {
  rel <- file.path("data/cnefe_agregados_particionados/2022/bench", cs, paste0("estado=", sg, "/part-0.parquet"))
  tn <- setDT(read_parquet(file.path(bench, "run_hav", rel))); th <- setDT(read_parquet(file.path(bench, "run_repo", rel)))
  d <- abs(as.numeric(th$desvio_metros) - as.numeric(tn$desvio_metros))
  moved <- !mapply(identical, tn$lon, th$lon) | !mapply(identical, tn$lat, th$lat)
  data.table(caso = cs, rows = nrow(tn), multi = sum(tn$n_casos > 1L),
             any_diff = sum(d > 0), gt_1m = sum(d > 1), gt_10m = sum(d > 10), gt_50m = sum(d > 50),
             gt_200m = sum(d > 200), gt_500m = sum(d > 500), max_m = max(d), lonlat_moved = sum(moved))
}))
res[, caso := sub("^municipio_?", "", caso)]; res[caso == "", caso := "(municipio)"]
print(res, nrows = 20)
cat("\nTOTAL rows with |d desvio| > 200 m:", res[, sum(gt_200m)], "of", res[, sum(rows)], "rows\n")
