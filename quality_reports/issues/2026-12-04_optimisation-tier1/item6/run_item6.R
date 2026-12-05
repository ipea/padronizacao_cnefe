repo <- "L:/Proj_acess_oport/git_rafa/padronizacao_cnefe"
bench <- file.path(Sys.getenv("TEMP"), "claude/bench")
.libPaths(c(file.path(repo, "renv/library/windows/R-4.6/x86_64-w64-mingw32"), .libPaths()))
suppressPackageStartupMessages(for (p in c("arrow","data.table","dplyr","duckdb","duckspatial","sf","terra","ipeadatalake","glue","cli","sfheaders","lwgeom")) library(p, character.only = TRUE))
Sys.setenv(ITEM6_SNIPPET = file.path(bench, "item6/snippet_item6.R"))
setwd(file.path(bench, "item6/run"))
source(file.path(bench, "item6/identificacao_setor_patched.R"))
t <- system.time(identificar_setores(33L,
  census_tracts_2022 = file.path(repo, "data/census_tracts_2022.parquet"),
  historico_setores  = file.path(repo, "data_raw/crosswalk_setores_2010_2022.parquet"),
  dir_destino = "./data/relacao_endereco_setor/2022"))[["elapsed"]]
cat(sprintf("identificar_setores total (incl. snippet): %.1f s\n", t),
    file = file.path(bench, "item6/result.txt"), append = TRUE)
