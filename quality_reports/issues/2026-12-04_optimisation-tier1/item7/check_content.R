# md5 difere: verifica se o CONTEUDO eh identico (mesmas linhas, mesma ordem) e de onde vem a
# diferenca de bytes (layout de row groups / metadados).
suppressPackageStartupMessages({library(DBI); library(data.table)})
sandbox <- gsub("\\\\", "/", file.path(Sys.getenv("TEMP"), "claude/bench/item7/v0.6.0"))
ref <- "data/cnefe_final_agregado_geocodebr/2022/v0.6.0"
con <- dbConnect(duckdb::duckdb()); on.exit(dbDisconnect(con, shutdown = TRUE))
dbExecute(con, "SET threads TO 16; SET memory_limit = '40GB';")
casos <- sub(".parquet$", "", list.files(sandbox, pattern = "parquet$"))
res <- rbindlist(lapply(casos, function(caso) {
  a <- sprintf("%s/%s.parquet", ref, caso); b <- sprintf("%s/%s.parquet", sandbox, caso)
  meta <- function(f) dbGetQuery(con, sprintf(
    "SELECT COUNT(DISTINCT row_group_id) AS rg, MAX(row_group_num_rows) AS rg_max
     FROM parquet_metadata('%s')", f))
  ma <- meta(a); mb <- meta(b)
  n <- dbGetQuery(con, sprintf("SELECT (SELECT COUNT(*) FROM read_parquet('%s')) AS n_ref,
                                        (SELECT COUNT(*) FROM read_parquet('%s')) AS n_novo", a, b))
  # igualdade posicional: linha i do ref == linha i do novo (compara a linha inteira)
  pos <- dbGetQuery(con, sprintf("
    WITH a AS (SELECT *, file_row_number AS i FROM read_parquet('%s', file_row_number = true)),
         b AS (SELECT *, file_row_number AS i FROM read_parquet('%s', file_row_number = true))
    SELECT COUNT(*) AS n_dif FROM a JOIN b USING (i)
    WHERE NOT (a IS NOT DISTINCT FROM b)", a, b))
  # igualdade de conjunto (ignora ordem)
  cj <- dbGetQuery(con, sprintf("
    SELECT (SELECT COUNT(*) FROM (SELECT * FROM read_parquet('%s') EXCEPT ALL SELECT * FROM read_parquet('%s'))) AS so_ref,
           (SELECT COUNT(*) FROM (SELECT * FROM read_parquet('%s') EXCEPT ALL SELECT * FROM read_parquet('%s'))) AS so_novo",
    a, b, b, a))
  out <- data.table(caso, n_ref = n$n_ref, n_novo = n$n_novo, linhas_dif_posicao = pos$n_dif,
                    so_ref = cj$so_ref, so_novo = cj$so_novo,
                    rg_ref = ma$rg, rg_novo = mb$rg, rgmax_ref = ma$rg_max, rgmax_novo = mb$rg_max)
  print(out); out
}))
cat("\n== resumo ==\n"); print(res)
cat("\nconteudo identico (linhas e ordem) em todos os casos:",
    all(res$n_ref == res$n_novo & res$linhas_dif_posicao == 0 & res$so_ref == 0 & res$so_novo == 0), "\n")
