# compara data/relacao_endereco_setor (antes) com ./depois (nova sequencia), por UF.
suppressMessages({library(data.table); library(arrow)})
REPO <- normalizePath(".", winslash = "/")
while (!file.exists(file.path(REPO, "_targets.R"))) REPO <- dirname(REPO)
for (f in list.files("depois", pattern = "parquet$")) {
  cat("\n==========", f, "==========\n")
  d <- read_parquet(file.path("depois", f)); setDT(d)
  a <- read_parquet(file.path(REPO, "data/relacao_endereco_setor/2022", f)); setDT(a)
  cat("colunas iguais:", identical(sort(names(a)), sort(names(d))), "|", paste(names(d), collapse = " "), "\n")
  cat("linhas antes/depois:", nrow(a), nrow(d), "| code_address unicos depois:", uniqueN(d$code_address),
      "| NA code_address:", sum(is.na(d$code_address)), "| steps:", paste(sort(unique(d$step)), collapse = ","), "\n")
  d[, setor_d := fcoalesce(code_sector, code_sector_rejeitado)]
  a[, setor_a := fcoalesce(code_sector, code_sector_rejeitado)]
  m <- merge(a[, .(code_address, setor_a, step_a = step, aj_a = ajustado, rej_a = is.na(code_sector), lon_a = lon, lat_a = lat)],
             d[, .(code_address, setor_d, step_d = step, aj_d = ajustado, rej_d = is.na(code_sector), lon_d = lon, lat_d = lat)],
             by = "code_address")
  cat("comuns:", nrow(m), "| so antes:", nrow(a) - nrow(m), "| so depois:", nrow(d) - nrow(m), "\n")
  cat("setor final mudou:", m[setor_a != setor_d, .N], "\n")
  cat("coordenada mudou (>1e-7):", m[abs(lon_a - lon_d) > 1e-7 | abs(lat_a - lat_d) > 1e-7, .N], "\n")
  cat("ajustado antes/depois:", sum(m$aj_a, na.rm = TRUE), sum(m$aj_d, na.rm = TRUE),
      "| rejeitado antes/depois:", sum(m$rej_a), sum(m$rej_d), "\n")
  cat("transicao step antes (linhas) x depois (colunas):\n")
  print(dcast(m[, .N, by = .(step_a, step_d)], step_a ~ step_d, value.var = "N", fill = 0L))
  cat("step depois, incluindo enderecos so no depois:\n"); print(d[, .N, by = step][order(step)])
}
