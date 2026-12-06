# Read-back after the 2026-12-05 full run on main (e941cc9): INV-4/5/7 + schema.
suppressPackageStartupMessages({library(arrow); library(dplyr); library(data.table)})
err <- targets::tar_meta(fields = error, complete_only = TRUE)
cat("targets with error:", nrow(err), "\n")
base <- "data/cnefe_agregados_particionados/2022/v0.6.0"
p <- list.files(file.path(base, "municipio_logradouro_numero_cep_localidade"), recursive = TRUE,
                pattern = "parquet$", full.names = TRUE)
cat("caso-1 part files:", length(p), "\n")
tb <- open_dataset(p[grepl("estado=AC", p)])
print(tb$schema)
dt <- as.data.table(collect(tb))
cat("AC caso 1 rows:", nrow(dt), "\n")
cat("desvio class:", class(dt$desvio_metros), " min:", min(dt$desvio_metros, na.rm = FALSE), "\n")
chk6 <- function(x) all(as.numeric(x) == as.numeric(round(as.numeric(x), 6)), na.rm = FALSE)
f32 <- function(x) as.numeric(arrow::Array$create(x, type = float32())$as_vector())
cat("lon 6dp (float32 check):", all(f32(round(dt$lon, 6)) == dt$lon), "\n")
cat("lat 6dp (float32 check):", all(f32(round(dt$lat, 6)) == dt$lat), "\n")
cat("cod_setor NA where n_setor==1:", dt[n_setor == 1L, sum(is.na(cod_setor))],
    "| non-NA where n_setor>1:", dt[n_setor > 1L, sum(!is.na(cod_setor))], "\n")
cat("n_casos<=20 with desvio==6 share:", dt[n_casos > 1L & n_casos <= 20L, mean(desvio_metros == 6L)], "\n")
# national table schema
nat <- open_dataset("data/cnefe_final_agregado_geocodebr/2022/v0.6.0/municipio_logradouro_numero_cep_localidade.parquet")
print(nat$schema$GetFieldByName("desvio_metros"))
cat("national caso-1 rows:", nrow(nat), "\n")
