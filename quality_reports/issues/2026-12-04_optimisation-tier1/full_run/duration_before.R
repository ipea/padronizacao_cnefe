suppressPackageStartupMessages(library(data.table))
d <- "quality_reports/issues/2026-12-04_optimisation-tier1/full_run"
for (f in c("meta_before.csv", "meta_after.csv")) {
  m <- fread(file.path(d, f)); m[, alvo := sub("_[0-9a-f]{16}$", "", name)]
  m <- m[type %in% c("branch", "stem") & !is.na(time)]
  m[, time := as.POSIXct(time, tz = "UTC")]
  cat("\n==", f, "==\n")
  print(m[, .(n = .N, primeiro_fim = min(time), ultimo_fim = max(time),
              max_s = max(seconds)), by = alvo][order(primeiro_fim)])
  cat("inicio estimado (menor time - seconds):", format(m[, min(time - seconds)]), "\n")
  cat("fim:", format(max(m$time)), "\n")
}
