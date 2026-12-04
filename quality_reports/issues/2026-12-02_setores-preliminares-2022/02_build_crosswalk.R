suppressMessages({library(readxl); library(data.table); library(arrow)})
f <- "../ibge_dl/historico.xlsx"
x <- read_excel(f, sheet = 1, col_types = "text")
setDT(x)
cw <- x[, .(pub = `GEOCODIGO_2022_DIVULGAÇÃO`, inter = GEOCODIGO_2022_INTERMEDIARIA,
            prelim = GEOCODIGO_2022_PRELIMINAR, g2010 = GEOCODIGO_2010)]
cw <- unique(cw)
cat("rows:", nrow(cw), " pub:", uniqueN(cw$pub), " prelim:", uniqueN(cw$prelim), " 2010:", uniqueN(cw$g2010), "\n")
write_parquet(cw, "../crosswalk_full.parquet")

# compare with the repo's tracts_info.rds
old <- readRDS("L:/Proj_acess_oport/git_rafa/padronizacao_cnefe/data_raw/tracts_info.rds"); setDT(old)
old[, `:=`(pub = sprintf("%.0f", code_tract_2022), g2010 = sprintf("%.0f", code_tract_2010))]
cat("old pairs:", nrow(unique(old[, .(pub, g2010)])), " new pairs:", nrow(unique(cw[, .(pub, g2010)])), "\n")
cat("old pub codes not in new:", sum(!unique(old$pub) %in% cw$pub), "\n")
cat("new pub codes not in old:", sum(!unique(cw$pub) %in% old$pub), "\n")
# how often prelim == 2010 code, and how often prelim is a code of ANOTHER 2010 tract
cat("prelim == 2010 (row share):", mean(cw$prelim == cw$g2010, na.rm=TRUE), "\n")
p2 <- unique(cw[, .(prelim, g2010)])
set10 <- unique(cw$g2010)
cat("distinct prelim codes:", uniqueN(p2$prelim), "; of which also a 2010 code:", sum(unique(p2$prelim) %in% set10), "\n")
# prelim codes that are a 2010 code but of a different tract (coincidental)
coinc <- p2[prelim %in% set10 & prelim != g2010]
cat("prelim codes equal to some 2010 code but mapping disagrees:", uniqueN(coinc$prelim), "\n")
# prelim -> pub multiplicity
mult <- cw[, .(n_pub = uniqueN(pub)), by = prelim]
print(mult[, .N, by = n_pub][order(n_pub)])
cat("prelim codes not in published mesh:", sum(!unique(cw$prelim) %in% cw$pub), "\n")
