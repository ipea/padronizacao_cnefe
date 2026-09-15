#' terceira fase: agrega os pontos rejeitados do step 1 em tabelas pequenas, que o
#' .qmd le para renderizar o relatorio. duas fases porque a medicao e cara e o
#' documento precisa poder ser re-renderizado sem repeti-la -- e porque assim os
#' numeros do texto nao podem divergir do que o script produziu.
#'
#'   Rscript quality_reports/issues/2026-09-14_pontos-rejeitados-step1/diagnostico.R
#'
#' roda depois de extrair.R e espacializar.R. saida: _resultados/*.csv (AGREGADOS,
#' versionaveis -- nenhuma linha de microdado sai daqui).

suppressPackageStartupMessages({
  library(data.table); library(arrow); library(duckdb); library(DBI)
})
setDTthreads(1)

achar_repo <- function(inicio = getwd()) {
  d <- normalizePath(inicio, winslash = "/", mustWork = TRUE)
  while (!file.exists(file.path(d, "_targets.R"))) {
    q <- dirname(d)
    if (identical(q, d)) stop("nao encontrei a raiz do repositorio (_targets.R)")
    d <- q
  }
  d
}

REPO    <- achar_repo()
AQUI    <- file.path(REPO, "quality_reports/issues/2026-09-14_pontos-rejeitados-step1")
DIR_OUT <- file.path(REPO, "data/diagnostico")
DIR_PAD <- file.path(REPO, "data/cnefe_padrao_geocodebr/2022/v0.5.0/microdados")
DIR_REL <- file.path(REPO, "data/relacao_endereco_setor/2022")
DIR_RES <- file.path(AQUI, "_resultados")
dir.create(DIR_RES, showWarnings = FALSE, recursive = TRUE)

p   <- as.data.table(arrow::read_parquet(file.path(DIR_OUT, "pontos_rejeitados_step1.parquet")))
res <- fread(file.path(DIR_OUT, "resumo_uf_step1.csv"))
p[, contem_chr := sprintf("%.0f", code_tract_contem)]

# lookup completo de municipios: os agregados em data/ cobrem so 5 UFs (rodada
# parcial), entao o nome sai do microdado padronizado, que cobre as 27.
ARQ_LOOK <- file.path(DIR_OUT, "lookup_municipios.parquet")
if (!file.exists(ARQ_LOOK)) {
  con0 <- dbConnect(duckdb::duckdb())
  dbExecute(con0, sprintf(
    "COPY (SELECT DISTINCT code_muni, municipio, estado
             FROM read_parquet('%s/**/*.parquet', hive_partitioning = true))
     TO '%s' (FORMAT parquet);", DIR_PAD, ARQ_LOOK))
  dbDisconnect(con0, shutdown = TRUE)
}
look <- unique(as.data.table(arrow::read_parquet(ARQ_LOOK)), by = "code_muni")
for (col in c("municipio_contem", "uf_contem", "municipio_setor", "uf_setor")) {
  if (col %in% names(p)) p[, (col) := NULL]
}
p <- merge(p, look[, .(code_muni, municipio_contem = municipio)],
           by.x = "code_muni_contem", by.y = "code_muni", all.x = TRUE, sort = FALSE)

# ---- cobertura --------------------------------------------------------------
fwrite(data.table(ufs_disponiveis = nrow(res), n_rejeitado = nrow(p),
                  n_step1 = sum(res$n_step1), n_total = sum(res$n_uf)),
       file.path(DIR_RES, "cobertura.csv"))

# ---- por UF -----------------------------------------------------------------
u <- merge(p[, .(n_rej = .N, p50_dist = round(median(dist_metros))), by = uf],
           res, by = "uf", all.y = TRUE)
u[is.na(n_rej), n_rej := 0L]
u[, taxa_100k := round(1e5 * n_rej / n_step1, 2)]
fwrite(u[order(-n_rej), .(uf, n_step1, n_rej, taxa_100k, p50_dist)],
       file.path(DIR_RES, "por_uf.csv"))

# ---- por municipio ----------------------------------------------------------
m <- p[, .(n = .N, p50_dist = round(median(dist_metros))), by = .(uf, municipio)][order(-n)]
fwrite(m, file.path(DIR_RES, "por_municipio.csv"))

# ---- distancia --------------------------------------------------------------
fwrite(as.data.table(as.list(round(quantile(p$dist_metros, c(0, .25, .5, .75, .9, .95, .99, 1))))),
       file.path(DIR_RES, "quantis_distancia.csv"))

# ---- estrutura do codigo: declarado vs o que contem o ponto -----------------
# codigo IBGE de 15 digitos: 1-2 UF | 3-7 municipio | 8-9 distrito |
#                            10-11 subdistrito | 12-15 setor
p[, mesmo_distrito := substr(code_sector_rejeitado_chr, 8, 9) == substr(contem_chr, 8, 9) &
                      contem_mesmo_muni]
p[, mesmo_subdistrito := mesmo_distrito &
                         substr(code_sector_rejeitado_chr, 10, 11) == substr(contem_chr, 10, 11)]
fwrite(p[, .(n = .N),
         by = .(caiu_em_setor, contem_mesmo_muni, mesmo_distrito, mesmo_subdistrito)][order(-n)],
       file.path(DIR_RES, "relacao_codigos.csv"))

# ---- nv_geo_coord -----------------------------------------------------------
# a distribuicao nos rejeitados so tem leitura contra a distribuicao nacional do
# CNEFE: sem a linha de base nao da para dizer se um nivel esta sobre-representado.
con1 <- dbConnect(duckdb::duckdb())
nac <- as.data.table(dbGetQuery(con1, sprintf(
  "SELECT nv_geo_coord, count(*) AS n_cnefe
     FROM read_parquet('%s/**/*.parquet') GROUP BY 1 ORDER BY 1", DIR_PAD)))
dbDisconnect(con1, shutdown = TRUE)
nac[, pct_cnefe := 100 * n_cnefe / sum(n_cnefe)]

nv <- p[, .(n = .N, p50_dist = round(median(dist_metros)), max_dist = round(max(dist_metros))),
        by = nv_geo_coord]
nv <- merge(nac, nv, by = "nv_geo_coord", all.x = TRUE)
nv[is.na(n), n := 0L]
nv[, pct_rej := 100 * n / sum(n)]
# lift: quantas vezes o nivel aparece mais (ou menos) entre os rejeitados
nv[, lift := round(pct_rej / pct_cnefe, 1)]
fwrite(nv[order(nv_geo_coord)], file.path(DIR_RES, "nv_geo_coord.csv"))

fwrite(p[nv_geo_coord == 6, .N, by = uf][order(-N)], file.path(DIR_RES, "nv6_por_uf.csv"))

# ---- area do setor: declarado vs o que contem -------------------------------
tr <- as.data.table(readRDS(file.path(REPO, "data_raw/tracts_info.rds")))
ar <- unique(tr[, .(code_tract_2022, area_km2_2022)], by = "code_tract_2022")
p  <- merge(p, ar, by.x = "code_tract_contem", by.y = "code_tract_2022",
            all.x = TRUE, sort = FALSE)
setnames(p, "area_km2_2022", "area_km2_contem")
fwrite(data.table(
  setor = c("declarado (rejeitado)", "que contem o ponto"),
  p10 = round(c(quantile(p$area_km2_setor_rejeitado, .1, na.rm = TRUE),
                quantile(p$area_km2_contem, .1, na.rm = TRUE)), 2),
  p50 = round(c(median(p$area_km2_setor_rejeitado, na.rm = TRUE),
                median(p$area_km2_contem, na.rm = TRUE)), 2),
  p90 = round(c(quantile(p$area_km2_setor_rejeitado, .9, na.rm = TRUE),
                quantile(p$area_km2_contem, .9, na.rm = TRUE)), 2)),
  file.path(DIR_RES, "areas.csv"))

# ---- os que caem em outro municipio -----------------------------------------
# os dois municipios sao vizinhos? sem testar, "vizinho" seria suposicao: dissolve
# os setores em poligonos municipais e pergunta se os dois se tocam.
pares <- unique(p[contem_mesmo_muni == FALSE, .(code_muni_setor, code_muni_contem)])
con2 <- dbConnect(duckdb::duckdb())
dbExecute(con2, "INSTALL spatial; LOAD spatial;")
dbWriteTable(con2, "pares", as.data.frame(pares), overwrite = TRUE)
viz <- as.data.table(dbGetQuery(con2, sprintf(
  "WITH envolvidos AS (
     SELECT code_muni_setor AS m FROM pares UNION SELECT code_muni_contem FROM pares
   ),
   mun AS (
     SELECT code_muni, ST_Union_Agg(geometry) AS g
       FROM read_parquet('%s')
      WHERE code_muni IN (SELECT m FROM envolvidos)
      GROUP BY code_muni
   )
   SELECT p.code_muni_setor, p.code_muni_contem,
          ST_Intersects(a.g, b.g) AS vizinhos
     FROM pares p
     JOIN mun a ON CAST(p.code_muni_setor  AS BIGINT) = CAST(a.code_muni AS BIGINT)
     JOIN mun b ON CAST(p.code_muni_contem AS BIGINT) = CAST(b.code_muni AS BIGINT);",
  file.path(REPO, "data/census_tracts_2022.parquet"))))
dbDisconnect(con2, shutdown = TRUE)

p <- merge(p, viz, by = c("code_muni_setor", "code_muni_contem"), all.x = TRUE, sort = FALSE)
fwrite(p[contem_mesmo_muni == FALSE,
         .(n = .N, p50_dist = round(median(dist_metros)), vizinhos = all(vizinhos)),
         by = .(uf, declarado = municipio, contem = municipio_contem)][order(-n)],
       file.path(DIR_RES, "outro_municipio.csv"))

# ---- denominador por setor-problema -----------------------------------------
# o setor inteiro esta deslocado, ou so uma parte dos seus enderecos?
alvo     <- unique(p[, .(uf, code_sector_rejeitado)])
arquivos <- list.files(DIR_REL, pattern = "[.]parquet$", full.names = TRUE)

contar_uf <- function(caminho) {
  sigla <- sub("^[0-9]+_", "", tools::file_path_sans_ext(basename(caminho)))
  a <- alvo[uf == sigla]
  if (nrow(a) == 0L) return(NULL)
  rel <- arrow::read_parquet(caminho,
    col_select = c("step", "code_sector", "code_sector_rejeitado"))
  setDT(rel)
  rel <- rel[step == 1]
  # o codigo declarado esta em code_sector quando a atribuicao sobreviveu e em
  # code_sector_rejeitado quando nao sobreviveu; juntos dao o total do setor.
  rel[, declarado := fifelse(is.na(code_sector), code_sector_rejeitado, code_sector)]
  rel[declarado %in% a$code_sector_rejeitado,
      .(n_step1_no_setor = .N, n_rejeitado = sum(is.na(code_sector))),
      by = declarado][, uf := sigla][]
}

den <- rbindlist(lapply(arquivos, contar_uf))
den[, pct_rejeitado := round(100 * n_rejeitado / n_step1_no_setor, 1)]
den <- merge(den, unique(p[, .(code_sector_rejeitado, municipio, uf)]),
             by.x = c("declarado", "uf"), by.y = c("code_sector_rejeitado", "uf"))
den[, setor := sprintf("%.0f", declarado)]
den[, declarado := NULL]
fwrite(den[order(-n_rejeitado)], file.path(DIR_RES, "setores_problema.csv"))

# ---- teto: quantos pontos do step 1 em cada faixa de distancia --------------
BINS <- c(-1, 0, 1, 10, 50, 100, 250, 500, 750, 1000, 1500, 2000, 5000, Inf)
LAB  <- c("0 (dentro)", "0-1m", "1-10m", "10-50m", "50-100m", "100-250m",
          "250-500m", "500-750m", "750m-1km", "1-1,5km", "1,5-2km", "2-5km", ">5km")

conta <- function(caminho) {
  d <- arrow::read_parquet(caminho, col_select = c("step", "dist_metros"))
  setDT(d)
  d <- d[step == 1]
  d[, .N, by = .(faixa = cut(dist_metros, BINS, labels = LAB))]
}

faixas <- rbindlist(lapply(arquivos, conta))[, .(n = sum(N)), by = faixa]
faixas <- faixas[order(match(faixa, LAB))]
faixas[, pct := round(100 * n / sum(n), 4)]
fwrite(faixas, file.path(DIR_RES, "faixas_distancia_step1.csv"))

# sensibilidade ao teto: acumulado a partir de cada corte
cortes <- data.table(teto = c("500 m", "750 m", "1 km", "1,5 km", "2 km", "5 km"), idx = 7:12)
cortes[, n_rejeitado := vapply(idx, function(i) sum(faixas$n[(i + 1):nrow(faixas)]), numeric(1))]
fwrite(cortes[, .(teto, n_rejeitado)], file.path(DIR_RES, "sensibilidade_teto.csv"))

cli::cli_inform("agregados gravados em {DIR_RES}")
