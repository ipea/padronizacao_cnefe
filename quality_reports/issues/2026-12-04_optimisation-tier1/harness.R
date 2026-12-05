# Harness: old vs new Tier-1 code on one UF, inside a sandbox. Never touches the repo's data/.
# usage: Rscript harness.R <old|new> <codigo_uf>
args <- commandArgs(trailingOnly = TRUE)
versao <- args[[1]]; uf <- as.integer(args[[2]])
repo <- "L:/Proj_acess_oport/git_rafa/padronizacao_cnefe"
bench <- file.path(Sys.getenv("TEMP"), "claude/bench")
.libPaths(c(file.path(repo, "renv/library/windows/R-4.6/x86_64-w64-mingw32"), .libPaths()))
suppressPackageStartupMessages(for (p in c("arrow","data.table","dplyr","duckdb","duckspatial","sf",
  "terra","ipeadatalake","stringr","glue","cli","enderecobr","sfheaders","lwgeom")) library(p, character.only = TRUE))
setwd(file.path(bench, paste0("run_", versao)))
src_dir <- if (versao == "old") file.path(bench, "old") else file.path(repo, "R")
for (f in c("padronizacao.R", "identificacao_setor.R", "agregacao.R")) source(file.path(src_dir, f))

tempo <- function(expr) system.time(expr)[["elapsed"]]
log_t <- function(fun, s) {
  cat(sprintf("%s,%d,%s,%.1f\n", versao, uf, fun, s), file = file.path(bench, "tempos.csv"), append = TRUE)
  cli::cli_alert_success("{versao} UF {uf} {fun}: {round(s, 1)} s")
}

agr_only <- length(args) >= 3
sg <- enderecobr::padronizar_estados(uf, formato = "sigla")
if (!agr_only) {
t <- tempo(arq_pad <- padronizar_cnefe(uf, "bench")); log_t("padronizar_cnefe", t)

t <- tempo(arq_set <- identificar_setores(
  uf,
  census_tracts_2022 = file.path(repo, "data/census_tracts_2022.parquet"),
  historico_setores  = file.path(repo, "data_raw/crosswalk_setores_2010_2022.parquet"),
  dir_destino = "./data/relacao_endereco_setor/2022"
)); log_t("identificar_setores", t)
} else {
  arq_pad <- file.path("./data/cnefe_padrao_geocodebr/2022/bench/microdados", paste0("estado=", sg), "part-0.parquet")
  arq_set <- file.path("./data/relacao_endereco_setor/2022", paste0(uf, "_", sg, ".parquet"))
}

# agregacao: ambas as versoes leem a MESMA entrada (as saidas do codigo novo), para que
# a comparacao md5 teste so o codigo da agregacao
run_new <- file.path(bench, "run_new")
arq_pad_new <- file.path(run_new, sub("^[.]/", "", arq_pad))
arq_set_new <- file.path(run_new, sub("^[.]/", "", arq_set))
t <- tempo(arqs_agr <- agregar_cnefe(arq_pad_new, arq_set_new, "bench")); log_t("agregar_cnefe", t)
cat("done", versao, uf, "\n")
