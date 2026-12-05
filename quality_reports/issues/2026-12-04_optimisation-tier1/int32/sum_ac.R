suppressPackageStartupMessages(library(data.table))
sb <- gsub("\\\\", "/", file.path(Sys.getenv("TEMP"), "claude/bench/int32/agreg"))
f_new <- file.path(sb, "v0.6.0/municipio_logradouro_numero_cep_localidade/estado=AC/part-0.parquet")
f_old <- "data/cnefe_agregados_particionados/2022/v0.6.0/municipio_logradouro_numero_cep_localidade/estado=AC/part-0.parquet"
a <- as.data.table(arrow::read_parquet(f_old)); b <- as.data.table(arrow::read_parquet(f_new))
k <- c("estado", "municipio", "code_muni", "logradouro", "numero", "cep", "localidade")
m <- merge(a, b, by = k, suffixes = c("_antes", "_depois"))
print(m[, .(grupos = .N, desvio6_antes = sum(desvio_metros_antes <= 6.05), desvio6_depois = sum(desvio_metros_depois == 6L),
            mediana_antes = as.numeric(median(desvio_metros_antes)), mediana_depois = as.numeric(median(desvio_metros_depois)),
            media_antes = round(mean(desvio_metros_antes), 1), media_depois = round(mean(desvio_metros_depois), 1)),
        by = .(n_casos = pmin(n_casos_depois, 21L))][order(n_casos)])
cat("linhas com desvio menor que antes (so grupos > 20 re-aparados esperados):", m[desvio_metros_depois < desvio_metros_antes - 1 & n_casos_depois <= 20L, .N], "com n<=20;", m[desvio_metros_depois < desvio_metros_antes - 1 & n_casos_depois > 20L, .N], "com n>20\n")
cat("tamanho caso 1 AC: antes", round(file.size(f_old)/1e6, 2), "MB, depois", round(file.size(f_new)/1e6, 2), "MB\n")
