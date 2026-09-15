#' segunda fase: descobre em qual setor de 2022 cada ponto rejeitado REALMENTE cai,
#' e grava o parquet final de inspecao.
#'
#'   Rscript quality_reports/issues/2026-09-14_pontos-rejeitados-step1/espacializar.R
#'
#' roda depois de extrair.R. le a malha nacional (data/census_tracts_2022.parquet)
#' via duckdb; nao acessa a rede do IPEA.
#'
#' saida: data/diagnostico/pontos_rejeitados_step1.parquet  -- MICRODADO, gitignored.

suppressPackageStartupMessages({
  library(data.table)
  library(arrow)
  library(duckdb)
  library(DBI)
})

setDTthreads(1)

achar_repo <- function(inicio = getwd()) {
  d <- normalizePath(inicio, winslash = "/", mustWork = TRUE)
  while (!file.exists(file.path(d, "_targets.R"))) {
    pai <- dirname(d)
    if (identical(pai, d)) stop("nao encontrei a raiz do repositorio (_targets.R)")
    d <- pai
  }
  d
}

REPO     <- achar_repo()
DIR_OUT  <- file.path(REPO, "data/diagnostico")
ARQ_TAB  <- file.path(DIR_OUT, "pontos_rejeitados_step1_tabular.rds")
ARQ_MESH <- file.path(REPO, "data/census_tracts_2022.parquet")
ARQ_MUNI <- Sys.glob(file.path(REPO, "data/cnefe_final_agregado_geocodebr/2022/*/municipio.parquet"))
ARQ_OUT  <- file.path(DIR_OUT, "pontos_rejeitados_step1.parquet")

pontos <- readRDS(ARQ_TAB)
cli::cli_inform("pontos carregados: {nrow(pontos)}")

con <- dbConnect(duckdb::duckdb(), dbdir = tempfile(fileext = ".duckdb"))
on.exit(dbDisconnect(con, shutdown = TRUE), add = TRUE)
dbExecute(con, "INSTALL spatial; LOAD spatial;")
dbExecute(con, "SET memory_limit='8GB';")

dbWriteTable(con, "pts", as.data.frame(
  pontos[, .(code_address, uf, code_state, lon, lat)]
), overwrite = TRUE)

# em qual setor de 2022 o ponto realmente cai?
#  - prefiltro por bounding box do poligono: converte um cross join espacial
#    (6k x 450k avaliacoes de ST_Covers) em uma range join numerica barata.
#  - ST_Covers, nao ST_Within: ponto sobre a borda conta como dentro, igual a
#    producao (ajustar_pontos_fora_do_setor usa ST_CoveredBy).
#  - busca NACIONAL: um ponto pode ter caido em outra UF, e isso e justamente o
#    tipo de padrao que queremos detectar.
#  - um mesmo code_tract aparece em varias linhas da malha (setor multipart), dai
#    o DISTINCT: partes diferentes do mesmo setor nao sao setores diferentes.
q <- glue::glue("
CREATE OR REPLACE TABLE contido AS
WITH s AS (
  SELECT code_tract, code_state, code_muni,
         geometry AS g
  FROM read_parquet('{ARQ_MESH}')
),
sb AS (
  SELECT code_tract, code_state, code_muni, g,
         ST_XMin(g) AS x0, ST_XMax(g) AS x1,
         ST_YMin(g) AS y0, ST_YMax(g) AS y1
  FROM s
)
SELECT DISTINCT
       p.code_address,
       p.uf,
       sb.code_tract  AS code_tract_contem,
       sb.code_muni   AS code_muni_contem,
       sb.code_state  AS code_state_contem
FROM pts p
JOIN sb
  ON p.lon BETWEEN sb.x0 AND sb.x1
 AND p.lat BETWEEN sb.y0 AND sb.y1
WHERE ST_Covers(sb.g, ST_Point(p.lon, p.lat));
")

cli::cli_inform("rodando a busca de contencao na malha nacional (pode demorar)")
dbExecute(con, q)

contido <- as.data.table(dbGetQuery(con, "SELECT * FROM contido;"))
cli::cli_inform("pontos com setor de contencao encontrado: {uniqueN(contido$code_address)}")

# um ponto so pode estar dentro de um setor; se cair em mais de um, a malha se
# sobrepoe ali e preferimos saber disso a escolher em silencio.
dup <- contido[, .N, by = .(uf, code_address)][N > 1]
if (nrow(dup) > 0) {
  cli::cli_warn("{nrow(dup)} ponto(s) caem em mais de um setor (malha sobreposta)")
}
contido <- unique(contido, by = c("uf", "code_address"))

pontos <- merge(pontos, contido, by = c("uf", "code_address"), all.x = TRUE, sort = FALSE)

# (a malha ja vem como GEOMETRY: o parquet carrega metadados GeoParquet)
  # nome do municipio onde o ponto realmente caiu
if (length(ARQ_MUNI) == 1L) {
  munis <- as.data.table(arrow::read_parquet(ARQ_MUNI, col_select = c("estado", "municipio", "code_muni")))
  munis <- unique(munis, by = "code_muni")
  setnames(munis, c("estado", "municipio"), c("uf_contem", "municipio_contem"))
  pontos <- merge(pontos, munis, by.x = "code_muni_contem", by.y = "code_muni",
                  all.x = TRUE, sort = FALSE)

  munis2 <- copy(munis)
  setnames(munis2, c("uf_contem", "municipio_contem"), c("uf_setor", "municipio_setor"))
  pontos <- merge(pontos, munis2, by.x = "code_muni_setor", by.y = "code_muni",
                  all.x = TRUE, sort = FALSE)
}

# o ponto caiu em algum setor?  (FALSE = fora de toda a malha de 2022)
pontos[, caiu_em_setor := !is.na(code_tract_contem)]
# o setor onde caiu e do mesmo municipio do setor rejeitado?
pontos[, contem_mesmo_muni := code_muni_contem == code_muni_setor]
pontos[, contem_mesma_uf   := code_state_contem == code_state_setor]

setcolorder(pontos, c("uf", "code_address", "step", "dist_metros",
                      "code_sector_rejeitado_chr", "code_muni_setor", "municipio_setor",
                      "code_muni", "municipio", "nv_geo_coord",
                      "code_tract_contem", "code_muni_contem", "municipio_contem"))

arrow::write_parquet(pontos, ARQ_OUT, compression = "zstd", compression_level = 12)
cli::cli_inform("gravado: {ARQ_OUT}  ({nrow(pontos)} linhas, {ncol(pontos)} colunas)")
