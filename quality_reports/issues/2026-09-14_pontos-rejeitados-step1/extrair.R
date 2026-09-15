#' extrai os pontos resolvidos pelo step 1 de identificar_setores() cuja atribuicao
#' de setor foi rejeitada pelo teto de 1 km em ajustar_pontos_fora_do_setor().
#'
#'   Rscript quality_reports/issues/2026-09-14_pontos-rejeitados-step1/extrair.R
#'
#' le apenas parquets ja gravados em data/ (nao acessa a rede do IPEA, nao roda o
#' pipeline). escreve UM parquet com os pontos e suas covariaveis, para inspecao.
#'
#' o arquivo de saida contem MICRODADO de endereco (logradouro, numero, cep,
#' coordenada) e por isso vai para data/, que e gitignored
#' (.claude/rules/confidential-data.md). nao versionar, nao publicar linha a linha.

suppressPackageStartupMessages({
  library(data.table)
  library(arrow)
  library(dplyr)
})

setDTthreads(1)

# raiz do repositorio: sobe ate achar _targets.R, para o script rodar de qualquer cwd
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
DIR_REL  <- file.path(REPO, "data/relacao_endereco_setor/2022")
DIR_PAD  <- file.path(REPO, "data/cnefe_padrao_geocodebr/2022/v0.5.0/microdados")
ARQ_TRAC <- file.path(REPO, "data_raw/tracts_info.rds")
DIR_OUT  <- file.path(REPO, "data/diagnostico")

dir.create(DIR_OUT, recursive = TRUE, showWarnings = FALSE)

arquivos <- list.files(DIR_REL, pattern = "[.]parquet$", full.names = TRUE)
stopifnot(length(arquivos) > 0)

cli::cli_inform("UFs encontradas em relacao_endereco_setor: {length(arquivos)}")

# ---- extrai os rejeitados do step 1, UF a UF --------------------------------
# memoria limitada a uma UF por vez; so as colunas necessarias saem do parquet.

extrair_uf <- function(caminho) {
  sigla <- sub("^[0-9]+_", "", tools::file_path_sans_ext(basename(caminho)))

  rel <- arrow::read_parquet(
    caminho,
    col_select = c("code_address", "step", "code_state", "code_sector",
                   "code_sector_rejeitado", "lon", "lat", "ajustado", "dist_metros")
  )
  setDT(rel)

  # rejeitado == o teto de 1 km zerou code_sector e guardou o codigo descartado
  rej     <- rel[step == 1 & !is.na(code_sector_rejeitado)]
  n_step1 <- rel[step == 1, .N]
  n_uf    <- nrow(rel)
  rm(rel); gc(verbose = FALSE)

  resumo <- data.table(uf = sigla, n_uf = n_uf, n_step1 = n_step1,
                       n_rejeitado = nrow(rej))
  if (nrow(rej) == 0L) return(list(pontos = NULL, resumo = resumo))

  # covariaveis do endereco, buscadas por code_address dentro da propria UF.
  # o filtro por %in% e empurrado para o arrow: nao materializa a UF inteira.
  pad <- arrow::open_dataset(DIR_PAD) |>
    dplyr::filter(estado == sigla, code_address %in% rej$code_address) |>
    dplyr::select(code_address, code_muni, municipio, localidade, cep,
                  logradouro, numero, nv_geo_coord, code_tract_cnefe) |>
    dplyr::collect()
  setDT(pad)
  pad <- unique(pad, by = "code_address")

  out <- merge(rej, pad, by = "code_address", all.x = TRUE, sort = FALSE)
  out[, uf := sigla]

  list(pontos = out, resumo = resumo)
}

res <- lapply(seq_along(arquivos), function(i) {
  cli::cli_inform("[{i}/{length(arquivos)}] {basename(arquivos[i])}")
  extrair_uf(arquivos[i])
})

pontos <- rbindlist(lapply(res, `[[`, "pontos"), use.names = TRUE, fill = TRUE)
resumo <- rbindlist(lapply(res, `[[`, "resumo"))

cli::cli_inform("pontos rejeitados no step 1: {nrow(pontos)}")

# ---- derivadas tabulares ----------------------------------------------------
# o codigo de setor e um double de 15 digitos: exato em double (< 2^53). compara-se
# a representacao decimal, nunca `==` entre doubles (r-code-conventions).
pontos[, code_sector_rejeitado_chr := sprintf("%.0f", code_sector_rejeitado)]
pontos[, code_tract_cnefe_chr      := sprintf("%.0f", code_tract_cnefe)]
pontos[, code_muni_setor  := as.integer(substr(code_sector_rejeitado_chr, 1, 7))]
pontos[, code_state_setor := as.integer(substr(code_sector_rejeitado_chr, 1, 2))]

# o municipio que o CNEFE declara para o endereco bate com o municipio embutido no
# codigo de setor que o CNEFE declara para o mesmo endereco?
pontos[, muni_bate := as.integer(code_muni)  == code_muni_setor]
pontos[, uf_bate   := as.integer(code_state) == code_state_setor]

# o codigo de setor sobreviveu intacto do CNEFE bruto ate a rejeicao? (step 1 deveria)
pontos[, cnefe_igual_rejeitado := code_tract_cnefe_chr == code_sector_rejeitado_chr]

# area do setor rejeitado (IBGE 2022): setor grande explica distancia grande
tracts <- as.data.table(readRDS(ARQ_TRAC))
areas  <- unique(tracts[, .(code_tract_2022, area_km2_2022)], by = "code_tract_2022")
pontos <- merge(pontos, areas, by.x = "code_sector_rejeitado",
                by.y = "code_tract_2022", all.x = TRUE, sort = FALSE)
setnames(pontos, "area_km2_2022", "area_km2_setor_rejeitado")

fwrite(resumo, file.path(DIR_OUT, "resumo_uf_step1.csv"))
saveRDS(pontos, file.path(DIR_OUT, "pontos_rejeitados_step1_tabular.rds"))

cli::cli_inform("fase tabular concluida: {nrow(pontos)} pontos, {ncol(pontos)} colunas")
