# roda a nova identificar_setores() para uma UF, escrevendo em ./depois/ (nunca em data/).
# uso: Rscript rodar_depois.R <codigo_uf>   -- a partir deste diretorio
suppressMessages(library(dplyr))
uf <- as.integer(commandArgs(trailingOnly = TRUE)[1])
REPO <- normalizePath(".", winslash = "/")
while (!file.exists(file.path(REPO, "_targets.R"))) REPO <- dirname(REPO)
AQUI <- getwd()
setwd(REPO)   # as funcoes usam caminhos relativos a raiz do repo
for (f in list.files("R", full.names = TRUE)) source(f)
t0 <- Sys.time()
out <- identificar_setores(
  codigo_uf = uf,
  census_tracts_2022 = "./data/census_tracts_2022.parquet",
  historico_setores = c("./data_raw/Historico_formacao_Setores_Censitarios_2010_2022.xlsx",
                        "./data_raw/crosswalk_setores_2010_2022.parquet"),
  dir_destino = file.path(AQUI, "depois")
)
cat("escrito:", out, " em", round(as.numeric(difftime(Sys.time(), t0, units = "mins")), 1), "min\n")
