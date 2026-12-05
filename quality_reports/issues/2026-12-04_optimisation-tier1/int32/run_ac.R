# roda agregar_cnefe() (INV-6 n_minimo_aparo + desvio_metros int32/ceiling) no AC, em sandbox,
# a partir dos insumos v0.6.0 ja em data/; le de volta o caso 1 e compara com o v0.6.0 gravado.
suppressPackageStartupMessages(library(data.table))
sb <- gsub("\\\\", "/", file.path(Sys.getenv("TEMP"), "claude/bench/int32/agreg"))
dir.create(sb, recursive = TRUE, showWarnings = FALSE)
src <- readLines("R/agregacao.R")
src <- sub('"./data/cnefe_agregados_particionados/2022"', sprintf('"%s"', sb), src, fixed = TRUE)
eval(parse(text = src))
t0 <- Sys.time()
out <- agregar_cnefe("./data/cnefe_padrao_geocodebr/2022/v0.6.0/microdados/estado=AC/part-0.parquet",
                     "./data/relacao_endereco_setor/2022/12_AC.parquet", "v0.6.0")
cat(sprintf("agregar_cnefe AC: %.1f s, %d arquivos\n", as.numeric(Sys.time() - t0, units = "secs"), length(out)))
f_new <- out[grepl("numero_cep_localidade", out)]
f_old <- "data/cnefe_agregados_particionados/2022/v0.6.0/municipio_logradouro_numero_cep_localidade/estado=AC/part-0.parquet"
tb <- arrow::read_parquet(f_new, as_data_frame = FALSE); print(tb$schema$desvio_metros); cat("linhas:", nrow(tb), "vs antes", nrow(arrow::read_parquet(f_old, as_data_frame = FALSE)), "\n")
a <- as.data.table(arrow::read_parquet(f_old)); b <- as.data.table(arrow::read_parquet(f_new))
k <- c("estado", "municipio", "code_muni", "logradouro", "numero", "cep", "localidade")
m <- merge(a, b, by = k, suffixes = c("_antes", "_depois"))
cat("pareadas:", nrow(m), "| min desvio:", min(b$desvio_metros), "| inteiro:", is.integer(b$desvio_metros), "\n")
cat("desvio mudou:", m[abs(desvio_metros_antes - desvio_metros_depois) > 0.5, .N], "| lon/lat mudou:", m[abs(lon_antes - lon_depois) > 1e-6 | abs(lat_antes - lat_depois) > 1e-6, .N], "\n")
print(m[, .(grupos = .N, desvio6_antes = sum(desvio_metros_antes <= 6.05), desvio6_depois = sum(desvio_metros_depois == 6L),
            mediana_antes = median(desvio_metros_antes), mediana_depois = median(desvio_metros_depois)), by = .(n = pmin(n_casos_depois, 5L))][order(n)])
cat("depois - antes (ceiling >= antes esperado, exceto grupos re-aparados):", m[desvio_metros_depois < desvio_metros_antes - 1, .N], "linhas com desvio menor\n")
