# Compara saidas old vs new no sandbox. usage: Rscript compare.R <codigo_uf> <sigla>
args <- commandArgs(trailingOnly = TRUE); uf <- args[[1]]; sg <- args[[2]]
repo <- "L:/Proj_acess_oport/git_rafa/padronizacao_cnefe"
bench <- file.path(Sys.getenv("TEMP"), "claude/bench")
.libPaths(c(file.path(repo, "renv/library/windows/R-4.6/x86_64-w64-mingw32"), .libPaths()))
suppressPackageStartupMessages({library(arrow); library(data.table)})
setDTthreads(1)
old <- file.path(bench, "run_old"); new <- file.path(bench, "run_new")
md5 <- function(f) unname(tools::md5sum(f))
rel_cmp <- function(rel, label, key = NULL) {
  fo <- file.path(old, rel); fn <- file.path(new, rel)
  same_bytes <- identical(md5(fo), md5(fn))
  to <- setDT(read_parquet(fo)); tn <- setDT(read_parquet(fn))
  if (!is.null(key)) { setorderv(to, key); setorderv(tn, key) }
  same_tab <- identical(to, tn)
  cat(sprintf("%-22s rows old=%d new=%d  md5 identical=%s  table identical=%s\n",
              label, nrow(to), nrow(tn), same_bytes, same_tab))
  if (!same_tab) {
    ae <- all.equal(to, tn); print(ae)
    for (cl in intersect(names(to), names(tn))) {
      d <- !(mapply(identical, to[[cl]], tn[[cl]]))
      if (any(d)) cat("  col", cl, ": ", sum(d), "rows differ\n")
    }
  }
  invisible(same_tab)
}
cat("\n## UF", uf, sg, "\n")
rel_cmp(file.path("data/cnefe_padrao_geocodebr/2022/bench/microdados", paste0("estado=", sg), "part-0.parquet"),
        "padronizacao", key = "code_address")
rel_cmp(file.path("data/relacao_endereco_setor/2022", paste0(uf, "_", sg, ".parquet")),
        "identificacao_setor", key = "code_address")
casos <- list.dirs(file.path(new, "data/cnefe_agregados_particionados/2022/bench"), recursive = FALSE, full.names = FALSE)
for (c in casos) rel_cmp(file.path("data/cnefe_agregados_particionados/2022/bench", c, paste0("estado=", sg), "part-0.parquet"), c)
