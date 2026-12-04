suppressPackageStartupMessages({library(data.table); library(dplyr)})
setDTthreads(1)
old <- new.env(); sys.source(file.path(Sys.getenv("TEMP"), "claude/bench/old/agregacao.R"), envir = old)
new <- new.env(); sys.source("R/agregacao.R", envir = new)
set.seed(1)
n <- 60000
g <- sample(1:40000, n, replace = TRUE)
dt <- data.table(
  estado = "AC", municipio = sample(c("A","B"), n, TRUE), code_muni = 1L,
  logradouro = paste0("RUA ", g %% 5000), numero = g %% 300L, cep = paste0("69900-", g %% 97),
  localidade = ifelse(g %% 13 == 0, NA_character_, paste0("B", g %% 40)),
  lon = round(-67.8 + (g %% 1000)/1e4 + rnorm(n, 0, 1e-4), 5),
  lat = round(-9.9 + (g %% 777)/1e4 + rnorm(n, 0, 1e-4), 5),
  cod_setor = ifelse(g %% 11 == 0, NA_real_, 120000000000000 + (g %% 50))
)
cols <- new$selecionar_colunas(1)
t_old <- system.time(ref <- copy(dt)[, {
  resumo <- old$resumo_espacial_duas_etapas(lon, lat, 0.95)
  s <- unique(cod_setor); k <- length(s)
  .(n_casos = .N, lon = resumo$lon, lat = resumo$lat, desvio_metros = resumo$desvio,
    cod_setor = if (k == 1L) s else NA_real_, n_setor = if (all(is.na(s))) 0L else k)
}, by = cols])
ref <- as.data.table(dplyr::arrange(ref, !!!rlang::syms(cols)))
t_new <- system.time({out <- new$agregar_grupos(copy(dt), cols, 0.95); setorderv(out, cols, na.last = TRUE)})
setcolorder(out, names(ref))
cat("old", t_old[["elapsed"]], "s  new", t_new[["elapsed"]], "s\n")
cat("identical:", identical(ref, out), "\n")
if (!identical(ref, out)) print(all.equal(ref, out))
