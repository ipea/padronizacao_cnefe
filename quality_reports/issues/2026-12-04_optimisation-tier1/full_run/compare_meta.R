# Compara tar_meta antes (ultima rodada, codigo antigo) e depois (rodada 2026-12-04, Tier 1 + 2)
suppressPackageStartupMessages(library(data.table))
d <- "quality_reports/issues/2026-12-04_optimisation-tier1/full_run"
b <- fread(file.path(d, "meta_before.csv")); a <- fread(file.path(d, "meta_after.csv"))
alvo <- function(m) fifelse(grepl("_", m$name), sub("_[0-9a-f]+$", "", m$name), m$name)
b[, alvo := alvo(b)]; a[, alvo := alvo(a)]
res <- function(m, lab) m[type %in% c("branch", "stem") & !is.na(seconds),
  .(n = .N, total_s = sum(seconds), max_s = max(seconds), tot_GB = sum(bytes, na.rm = TRUE) / 1e9), by = alvo][
  , versao := lab][]
out <- rbind(res(b, "antes"), res(a, "depois"))
out <- dcast(out, alvo ~ versao, value.var = c("n", "total_s", "max_s", "tot_GB"))
out[, ganho_total := round(total_s_antes / total_s_depois, 2)]
out[, ganho_max := round(max_s_antes / max_s_depois, 2)]
print(out[order(-total_s_antes)], digits = 4)
# por branch de agregacao: casa pelo nome do branch (hash do valor de codigo_uf)
ba <- b[alvo == "agregacao" & type == "branch", .(name, antes = seconds)]
aa <- a[alvo == "agregacao" & type == "branch", .(name, depois = seconds, time)]
j <- merge(ba, aa, by = "name", all = TRUE)
j[, ganho := round(antes / depois, 2)]
cat("\nagregacao por branch (ordenado por antes):\n"); print(j[order(-antes)])
cat("\nbranches casados:", sum(!is.na(j$antes) & !is.na(j$depois)), "de", nrow(j), "\n")
cat("\ntime span depois:", format(range(a$time, na.rm = TRUE)), "\n")
cat("\ntargets skipped (time igual ao antes):\n")
print(merge(b[, .(name, t_b = time)], a[, .(name, t_a = time)], by = "name")[t_b == t_a, name])
