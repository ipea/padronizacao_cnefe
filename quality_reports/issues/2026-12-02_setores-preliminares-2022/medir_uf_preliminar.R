# Mede, para uma UF, quantos pontos do CNEFE caem fora do setor quando o setor eh
# atribuido pela logica do issue #28 (chave = codigo PRELIMINAR de 2022), e compara
# com a atribuicao atual em data/relacao_endereco_setor/.
#
# uso:  Rscript medir_uf_preliminar.R <codigo_uf>
# rodar a partir deste diretorio (evita o .Rprofile do renv na raiz, ver MEMORY.md).
# le apenas: CNEFE (ipeadatalake), data/ (parquets ja existentes) e o crosswalk aqui ao lado.
# escreve apenas em ./resultados/. nunca toca em data/.

suppressMessages({
  library(data.table); library(arrow); library(dplyr); library(sf)
  library(duckspatial); library(DBI)
})

args <- commandArgs(trailingOnly = TRUE)
uf <- as.integer(args[1])
stopifnot(length(uf) == 1, !is.na(uf))

# raiz do repo: sobe ate achar _targets.R
REPO <- normalizePath(".", winslash = "/")
while (!file.exists(file.path(REPO, "_targets.R"))) REPO <- dirname(REPO)
MALHA   <- file.path(REPO, "data/census_tracts_2022.parquet")
DIR_REL <- file.path(REPO, "data/relacao_endereco_setor/2022")
DIR_PAD <- file.path(REPO, "data/cnefe_padrao_geocodebr/2022/v0.5.0/microdados")
AQUI    <- file.path(REPO, "quality_reports/issues/2026-12-02_setores-preliminares-2022")
OUT     <- file.path(AQUI, "resultados")
dir.create(OUT, showWarnings = FALSE)

source(file.path(REPO, "R/identificacao_setor.R"))  # ajustar_pontos_fora_do_setor()

sigla <- enderecobr::padronizar_estados(uf, formato = "sigla")
cli::cli_h1("UF {uf} {sigla}")
t0 <- Sys.time()

# mesmos bins do relatorio do issue #23
BINS <- 10^seq(-3, 5, by = 0.05)
SEM_TETO <- 1e12

# ---- crosswalk (preliminar -> publicado), numerico como no pipeline ----------------
cw <- read_parquet(file.path(AQUI, "crosswalk_setores_2010_2022.parquet")); setDT(cw)
cw <- cw[substr(pub, 1, 2) == sprintf("%02d", uf), .(pub = as.numeric(pub), prelim = as.numeric(prelim))]
cw <- unique(cw)
pub_set <- unique(cw$pub)
mult <- cw[, .(n_pub = uniqueN(pub)), by = prelim]
one  <- cw[prelim %in% mult[n_pub == 1, prelim]]

# ---- cnefe original ---------------------------------------------------------------
cnefe <- ipeadatalake::ler_cnefe(
  ano = 2022,
  colunas = c("code_state", "code_address", "lon", "lat", "code_sector"),
  verboso = FALSE
) |>
  filter(code_state == uf) |>
  collect() |>
  unique()
setDT(cnefe)
cnefe[, code_sector := as.numeric(sub("P$", "", code_sector))]
cnefe <- unique(cnefe, by = "code_address")
n_cnefe <- nrow(cnefe)
cli::cli_inform("cnefe: {n_cnefe} enderecos")

# nv_geo_coord
pad <- unique(read_parquet(
  file.path(DIR_PAD, sprintf("estado=%s", sigla), "part-0.parquet"),
  col_select = c("code_address", "nv_geo_coord")
)); setDT(pad)
pad <- unique(pad, by = "code_address")
cnefe[pad, on = "code_address", nv_geo_coord := i.nv_geo_coord]

# atribuicao atual (antes da politica de rejeicao: coalesce com o codigo rejeitado)
rel <- read_parquet(file.path(DIR_REL, sprintf("%02d_%s.parquet", uf, sigla)),
                    col_select = c("code_address", "code_sector", "code_sector_rejeitado", "step"))
setDT(rel)
rel <- rel[, .(code_address, setor_atual = fcoalesce(code_sector, code_sector_rejeitado), step_atual = step)]
cnefe[rel, on = "code_address", `:=`(setor_atual = i.setor_atual, step_atual = i.step_atual)]
n_rel <- nrow(rel); n_comum <- sum(!is.na(cnefe$step_atual))

# ---- atribuicao pela logica do issue #28 -------------------------------------------
cnefe[, in_pub := code_sector %in% pub_set]
cnefe[mult, on = c(code_sector = "prelim"), n_pub := i.n_pub]
cnefe[, step := fcase(in_pub, 1L,
                      !is.na(n_pub) & n_pub == 1L, 2L,
                      !is.na(n_pub) & n_pub > 1L, 3L,
                      default = 4L)]
cnefe[, modo := NA_character_]
cnefe[step == 1L, setor_novo := code_sector]
cnefe[step == 2L, setor_novo := one[match(code_sector, prelim), pub]]

# malha
setores <- ddbs_open_dataset(MALHA) |> filter(code_state == uf) |> ddbs_collect()
con <- ddbs_create_conn("tempdir")
on.exit(dbDisconnect(con), add = TRUE)
ddbs_write_table(con, setores, "setores", overwrite = TRUE, quiet = TRUE)
dbWriteTable(con, "cand", as.data.frame(cw), overwrite = TRUE)

escrever_pontos <- function(dt, nome) {
  p <- st_as_sf(as.data.frame(dt), coords = c("lon", "lat"), crs = 4674)
  ddbs_write_table(con, p, nome, overwrite = TRUE, quiet = TRUE)
}

# step 3: preliminar com N sucessores -> candidato que contem; senao o mais proximo
p3 <- cnefe[step == 3L, .(code_address, code_sector, lon, lat)]
if (nrow(p3) > 0) {
  escrever_pontos(p3, "p3")
  r3 <- dbGetQuery(con, "
    SELECT p.code_address, s.code_tract AS setor,
           ST_Within(p.geometry, s.geometry) AS dentro
    FROM p3 p
    JOIN cand c ON CAST(p.code_sector AS BIGINT) = CAST(c.prelim AS BIGINT)
    JOIN setores s ON CAST(c.pub AS BIGINT) = CAST(s.code_tract AS BIGINT)
    QUALIFY ROW_NUMBER() OVER (PARTITION BY p.code_address
                               ORDER BY dentro DESC, ST_Distance(p.geometry, s.geometry)) = 1")
  setDT(r3)
  cnefe[r3, on = "code_address", `:=`(setor_novo = as.numeric(i.setor),
                                      modo = fifelse(i.dentro, "contido", "mais_proximo"))]
}

# step 4: codigo em nenhuma coluna -> within na UF inteira
p4 <- cnefe[step == 4L, .(code_address, lon, lat)]
if (nrow(p4) > 0) {
  escrever_pontos(p4, "p4")
  r4 <- dbGetQuery(con, "
    SELECT p.code_address, s.code_tract AS setor
    FROM p4 p JOIN setores s ON ST_Within(p.geometry, s.geometry)
    QUALIFY ROW_NUMBER() OVER (PARTITION BY p.code_address) = 1")
  setDT(r4)
  cnefe[r4, on = "code_address", setor_novo := as.numeric(i.setor)]
  # step 5: ainda sem setor -> mais proximo no municipio
  cnefe[step == 4L & is.na(setor_novo), step := 5L]
  p5 <- cnefe[step == 5L, .(code_address, lon, lat, code_muni = as.numeric(substr(sprintf("%.0f", code_sector), 1, 7)))]
  if (nrow(p5) > 0) {
    escrever_pontos(p5, "p5")
    r5 <- dbGetQuery(con, "
      SELECT p.code_address, s.code_tract AS setor
      FROM p5 p JOIN setores s ON p.code_muni = s.code_muni
      QUALIFY ROW_NUMBER() OVER (PARTITION BY p.code_address
                                 ORDER BY ST_Distance(p.geometry, s.geometry)) = 1")
    setDT(r5)
    cnefe[r5, on = "code_address", setor_novo := as.numeric(i.setor)]
  }
}
cnefe[, origem := fifelse(step %in% 1:2, "original", "corrigido")]
n_sem_setor <- sum(is.na(cnefe$setor_novo))
cli::cli_inform("sem setor apos step 5: {n_sem_setor}")

# ---- medicao: mesma funcao de producao, sem teto (como no issue #23) ---------------
df <- as.data.frame(cnefe[, .(code_address, code_sector = setor_novo, lon, lat)])
res <- suppressWarnings(ajustar_pontos_fora_do_setor(df, con, "setores", dist_max_metros = SEM_TETO))
setDT(res)
cnefe[res, on = "code_address", `:=`(fora = i.ajustado, dist_metros = i.dist_metros)]

# ---- ponto mudou de setor? o ponto esta dentro do setor ATUAL? ----------------------
cnefe[, mudou := !is.na(setor_atual) & !is.na(setor_novo) & setor_atual != setor_novo]
pm <- cnefe[mudou == TRUE, .(code_address, setor_atual, lon, lat)]
cnefe[, dentro_atual := NA]
if (nrow(pm) > 0) {
  escrever_pontos(pm, "pm")
  rm_ <- dbGetQuery(con, "
    SELECT p.code_address, bool_or(ST_Within(p.geometry, s.geometry)) AS dentro
    FROM pm p JOIN setores s ON CAST(p.setor_atual AS BIGINT) = CAST(s.code_tract AS BIGINT)
    GROUP BY p.code_address")
  setDT(rm_)
  cnefe[rm_, on = "code_address", dentro_atual := i.dentro]
}

# ---- saidas agregadas -------------------------------------------------------------
cnefe[, uf := sigla]
resumo <- cnefe[, .(n = .N,
                    n_fora = sum(fora, na.rm = TRUE),
                    n_acima_1km = sum(dist_metros > 1000, na.rm = TRUE)),
                by = .(uf, step, modo, origem, nv_geo_coord)]
write_parquet(resumo, file.path(OUT, sprintf("resumo_%02d_%s.parquet", uf, sigla)))

fora <- cnefe[fora == TRUE & dist_metros > 0]
if (nrow(fora) > 0) {
  idx <- findInterval(fora$dist_metros, BINS); idx[idx < 1L] <- 1L
  fora[, bin := BINS[idx]]
  hist <- fora[, .(n = .N), by = .(uf, step, modo, origem, nv_geo_coord, bin)]
} else {
  hist <- data.table(uf = character(), step = integer(), modo = character(), origem = character(),
                     nv_geo_coord = integer(), bin = numeric(), n = integer())
}
write_parquet(hist, file.path(OUT, sprintf("hist_%02d_%s.parquet", uf, sigla)))

comparacao <- cnefe[!is.na(step_atual),
                    .(n = .N),
                    by = .(uf, step_atual, step_novo = step, modo, mudou, fora_novo = fora, dentro_atual)]
write_parquet(comparacao, file.path(OUT, sprintf("comparacao_%02d_%s.parquet", uf, sigla)))

controle <- data.table(uf = sigla, codigo_uf = uf, n_cnefe = n_cnefe, n_rel = n_rel, n_comum = n_comum,
                       n_sem_nv = sum(is.na(cnefe$nv_geo_coord)), n_sem_setor = n_sem_setor,
                       minutos = as.numeric(difftime(Sys.time(), t0, units = "mins")))
write_parquet(controle, file.path(OUT, sprintf("controle_%02d_%s.parquet", uf, sigla)))

cli::cli_inform(c(
  "concluido em {round(controle$minutos, 1)} min",
  "fora do setor: {sum(cnefe$fora, na.rm = TRUE)} de {n_cnefe}",
  "mudaram de setor (vs atual): {sum(cnefe$mudou)} de {n_comum} comuns"
))
