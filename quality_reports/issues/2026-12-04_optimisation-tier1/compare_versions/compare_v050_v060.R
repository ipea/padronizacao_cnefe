# Compara as tabelas nacionais v0.5.0 (set/2026, codigo antigo) e v0.6.0 (2026-12-04): linhas e
# desvio_metros, pais e por estado, por caso. Le direto do parquet com duckdb; nada eh gravado em data/.
suppressPackageStartupMessages({library(data.table); library(DBI)})
raiz <- "data/cnefe_final_agregado_geocodebr/2022"
saida <- "quality_reports/issues/2026-12-04_optimisation-tier1/compare_versions"
casos <- sub(".parquet$", "", list.files(file.path(raiz, "v0.6.0"), pattern = "parquet$"))
con <- dbConnect(duckdb::duckdb()); on.exit(dbDisconnect(con, shutdown = TRUE))
dbExecute(con, "SET threads TO 8; SET memory_limit = '24GB';")
pq <- function(v, caso) sprintf("read_parquet('%s/%s/%s.parquet')", raiz, v, caso)

res_linhas <- list(); res_desvio <- list(); res_pares <- list()
for (caso in casos) {
  cli::cli_alert_info(caso)
  chaves <- strsplit(caso, "_")[[1]]
  chaves <- c("estado", "code_muni", setdiff(chaves, "municipio"))
  # 1) linhas e distribuicao de desvio_metros por versao x estado (+ linha BR)
  q1 <- function(v) sprintf("
    SELECT '%s' AS versao, estado, COUNT(*) AS n_linhas, SUM(n_casos) AS n_casos,
           AVG(desvio_metros) AS desvio_media, MEDIAN(desvio_metros) AS desvio_mediana,
           QUANTILE_CONT(desvio_metros, 0.95) AS desvio_p95,
           AVG(CASE WHEN desvio_metros > 6 THEN 1 ELSE 0 END) AS frac_desvio_gt6,
           AVG(CASE WHEN cod_setor IS NULL THEN 1 ELSE 0 END) AS frac_setor_na
    FROM %s GROUP BY GROUPING SETS ((estado), ())", v, pq(v, caso))
  d <- rbind(dbGetQuery(con, q1("v0.5.0")), dbGetQuery(con, q1("v0.6.0")))
  d$estado[is.na(d$estado)] <- "BR"; d$caso <- caso
  res_linhas[[caso]] <- d
  # 2) pareamento pelas chaves: linhas so em uma versao, e variacao de desvio nas comuns
  on <- paste(sprintf("a.%s IS NOT DISTINCT FROM b.%s", chaves, chaves), collapse = " AND ")
  q2 <- sprintf("
    WITH j AS (
      SELECT COALESCE(a.estado, b.estado) AS estado,
             a.desvio_metros AS d_a, b.desvio_metros AS d_b,
             a.n_casos AS n_a, b.n_casos AS n_b
      FROM %s a FULL OUTER JOIN %s b ON %s)
    SELECT estado,
           SUM(CASE WHEN d_b IS NULL THEN 1 ELSE 0 END) AS so_v050,
           SUM(CASE WHEN d_a IS NULL THEN 1 ELSE 0 END) AS so_v060,
           SUM(CASE WHEN d_a IS NOT NULL AND d_b IS NOT NULL THEN 1 ELSE 0 END) AS comuns,
           SUM(CASE WHEN d_a IS NOT NULL AND d_b IS NOT NULL AND n_a <> n_b THEN 1 ELSE 0 END) AS n_casos_mudou,
           SUM(CASE WHEN d_a IS NOT NULL AND d_b IS NOT NULL AND abs(d_a - d_b) > 0.05 THEN 1 ELSE 0 END) AS desvio_mudou,
           SUM(CASE WHEN d_a IS NOT NULL AND d_b IS NOT NULL AND d_b - d_a > 50 THEN 1 ELSE 0 END) AS desvio_subiu_50m,
           SUM(CASE WHEN d_a IS NOT NULL AND d_b IS NOT NULL AND d_a - d_b > 50 THEN 1 ELSE 0 END) AS desvio_caiu_50m,
           MEDIAN(CASE WHEN d_a IS NOT NULL AND d_b IS NOT NULL THEN d_b - d_a END) AS mediana_delta_desvio
    FROM j GROUP BY GROUPING SETS ((estado), ())", pq("v0.5.0", caso), pq("v0.6.0", caso), on)
  p <- dbGetQuery(con, q2); p$estado[is.na(p$estado)] <- "BR"; p$caso <- caso
  res_pares[[caso]] <- p
}
linhas <- rbindlist(res_linhas); pares <- rbindlist(res_pares)
fwrite(linhas, file.path(saida, "linhas_desvio_por_versao.csv"))
fwrite(pares, file.path(saida, "pareamento_por_chave.csv"))

# resumo pais por caso
w <- dcast(linhas[estado == "BR"], caso ~ versao, value.var = c("n_linhas", "desvio_media", "desvio_mediana", "desvio_p95", "frac_desvio_gt6", "frac_setor_na"))
w[, delta_linhas_pct := round(100 * (n_linhas_v0.6.0 / n_linhas_v0.5.0 - 1), 2)]
cat("\n== BR por caso ==\n"); print(w[order(-n_linhas_v0.6.0), .(caso, n_linhas_v0.5.0, n_linhas_v0.6.0, delta_linhas_pct,
  desvio_media_v0.5.0 = round(desvio_media_v0.5.0, 1), desvio_media_v0.6.0 = round(desvio_media_v0.6.0, 1),
  mediana_050 = desvio_mediana_v0.5.0, mediana_060 = desvio_mediana_v0.6.0,
  p95_050 = round(desvio_p95_v0.5.0, 1), p95_060 = round(desvio_p95_v0.6.0, 1),
  gt6_050 = round(frac_desvio_gt6_v0.5.0, 3), gt6_060 = round(frac_desvio_gt6_v0.6.0, 3),
  setorNA_050 = round(frac_setor_na_v0.5.0, 4), setorNA_060 = round(frac_setor_na_v0.6.0, 4))])
cat("\n== BR pareamento por caso ==\n"); print(pares[estado == "BR"][order(-comuns)])
# por estado, caso 1
c1 <- "municipio_logradouro_numero_cep_localidade"
e <- dcast(linhas[caso == c1 & estado != "BR"], estado ~ versao, value.var = c("n_linhas", "desvio_media", "desvio_mediana", "frac_desvio_gt6"))
e[, delta_linhas_pct := round(100 * (n_linhas_v0.6.0 / n_linhas_v0.5.0 - 1), 2)]
e <- merge(e, pares[caso == c1 & estado != "BR", .(estado, so_v050, so_v060, desvio_mudou, mediana_delta_desvio)], by = "estado")
cat("\n== caso 1 por estado ==\n"); print(e[order(-n_linhas_v0.6.0), .(estado, n_050 = n_linhas_v0.5.0, n_060 = n_linhas_v0.6.0, delta_linhas_pct,
  media_050 = round(desvio_media_v0.5.0, 1), media_060 = round(desvio_media_v0.6.0, 1),
  mediana_050 = desvio_mediana_v0.5.0, mediana_060 = desvio_mediana_v0.6.0,
  gt6_050 = round(frac_desvio_gt6_v0.5.0, 3), gt6_060 = round(frac_desvio_gt6_v0.6.0, 3),
  so_v050, so_v060, desvio_mudou, mediana_delta_desvio)], nrows = 30)
