# Isola a causa da diferenca de bytes: caminho antigo (CREATE TABLE em disco + COPY) vs COPY direto,
# 16 vs 6 threads, banco em disco vs memoria. Casos pequenos (municipio, municipio_cep), md5 vs v0.6.0.
suppressPackageStartupMessages(library(DBI))
ref <- "data/cnefe_final_agregado_geocodebr/2022/v0.6.0"
sb <- gsub("\\\\", "/", file.path(Sys.getenv("TEMP"), "claude/bench/item7/isolate")); dir.create(sb, showWarnings = FALSE)
raiz <- "./data/cnefe_agregados_particionados/2022/v0.6.0"
for (caso in c("municipio", "municipio_cep")) {
  arqs <- list.files(file.path(raiz, caso), pattern = "parquet$", recursive = TRUE, full.names = TRUE)
  lista <- paste(sprintf("'%s'", arqs), collapse = ", ")
  ord <- if (caso == "municipio") "estado DESC, municipio ASC" else "estado DESC, municipio ASC, cep ASC"
  ord2 <- if (caso == "municipio") "estado DESC, municipio ASC, code_muni ASC" else "estado DESC, municipio ASC, code_muni ASC, cep ASC"
  md5ref <- tools::md5sum(file.path(ref, paste0(caso, ".parquet")))
  for (modo in c("antigo_disco", "antigo_memoria", "direto_memoria", "direto_disco")) for (thr in c(6, 16)) for (chave in c("sem_code_muni", "com_code_muni")) {
    disco <- grepl("disco", modo)
    con <- if (disco) dbConnect(duckdb::duckdb(), dbdir = tempfile(fileext = ".duckdb")) else dbConnect(duckdb::duckdb())
    dbExecute(con, sprintf("SET threads TO %d", thr))
    o <- if (chave == "com_code_muni") ord2 else ord
    f <- sprintf("%s/%s_%s_%d_%s.parquet", sb, caso, modo, thr, chave)
    if (grepl("antigo", modo)) {
      dbExecute(con, sprintf("CREATE OR REPLACE TABLE agr AS SELECT * FROM READ_PARQUET([%s]) ORDER BY %s", lista, o))
      dbExecute(con, sprintf("COPY (SELECT * FROM agr) TO '%s' (FORMAT parquet, COMPRESSION zstd, COMPRESSION_LEVEL 20)", f))
    } else {
      dbExecute(con, sprintf("COPY (SELECT * FROM READ_PARQUET([%s]) ORDER BY %s) TO '%s' (FORMAT parquet, COMPRESSION zstd, COMPRESSION_LEVEL 20)", lista, o, f))
    }
    dbDisconnect(con, shutdown = TRUE)
    cat(sprintf("%-14s %-15s thr=%2d %-14s bytes=%9d  md5==ref: %s\n", caso, modo, thr, chave, file.size(f), unname(tools::md5sum(f) == md5ref)))
  }
}
