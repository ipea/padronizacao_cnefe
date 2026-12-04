# Haversine vs terra::distance in resumo_espacial_vetorizado(), on real AC inputs.
# usage: Rscript hav_test.R <codigo_uf> <sigla>   (writes to %TEMP%/claude/bench/run_hav only)
args <- commandArgs(trailingOnly = TRUE); uf <- as.integer(args[[1]]); sg <- args[[2]]
repo <- "L:/Proj_acess_oport/git_rafa/padronizacao_cnefe"
bench <- file.path(Sys.getenv("TEMP"), "claude/bench")
.libPaths(c(file.path(repo, "renv/library/windows/R-4.6/x86_64-w64-mingw32"), .libPaths()))
suppressPackageStartupMessages(for (p in c("arrow","data.table","dplyr","terra","cli","sf"))
  library(p, character.only = TRUE))
setDTthreads(1)
dir.create(file.path(bench, "run_hav"), showWarnings = FALSE)
setwd(file.path(bench, "run_hav"))
source(file.path(repo, "R/agregacao.R"))

dt.haversine <- function(lat_from, lon_from, lat_to, lon_to, r = 6378137) {
  k <- pi / 180; lat_from <- lat_from * k; lat_to <- lat_to * k
  a <- sin((lat_to - lat_from) / 2)^2 + cos(lat_from) * cos(lat_to) * sin((lon_to - lon_from) * (k / 2))^2
  2 * r * asin(sqrt(pmin(a, 1)))
}

# same function as in R/agregacao.R, only the two distance calls swapped
resumo_espacial_vetorizado <- function(cnefe_filtrado, percentil) {
  tamanho <- cnefe_filtrado[, .(n = .N), by = gid]
  gid_multi <- tamanho[n > 1L, gid]
  singulares <- cnefe_filtrado[!gid %in% gid_multi, .(gid, lon, lat, desvio = 0)]
  if (length(gid_multi) == 0L) return(singulares)
  pontos <- cnefe_filtrado[gid %in% gid_multi, .(gid, lon, lat)]
  centroide <- pontos[,
    { list(c_lon = base::mean(lon, na.rm = FALSE), c_lat = base::mean(lat, na.rm = FALSE)) },
    by = gid]
  pontos[centroide, on = "gid", `:=`(c_lon = i.c_lon, c_lat = i.c_lat)]
  pontos[, dist := dt.haversine(c_lat, c_lon, lat, lon)]
  pontos[, limite := quantile(dist, probs = percentil, names = FALSE, na.rm = FALSE), by = gid]
  aparados <- pontos[dist <= limite, .(gid, lon, lat)]
  resumo <- aparados[,
    { list(lon = base::mean(lon, na.rm = FALSE), lat = base::mean(lat, na.rm = FALSE)) },
    by = gid]
  aparados[resumo, on = "gid", `:=`(m_lon = i.lon, m_lat = i.lat)]
  aparados[, dist := dt.haversine(m_lat, m_lon, lat, lon)]
  desvio <- aparados[, .(desvio = round(max(dist, na.rm = FALSE), 1)), by = gid]
  resumo[desvio, on = "gid", desvio := i.desvio]
  rbindlist(list(singulares, resumo), use.names = TRUE)
}

run_new <- file.path(bench, "run_new")
arq_pad <- file.path(run_new, "data/cnefe_padrao_geocodebr/2022/bench/microdados", paste0("estado=", sg), "part-0.parquet")
arq_set <- file.path(run_new, "data/relacao_endereco_setor/2022", paste0(uf, "_", sg, ".parquet"))

# 1) micro-benchmark of the distance call alone, on real AC coordinates
pts <- setDT(read_parquet(arq_set))[!is.na(lon) & !is.na(lat), .(lon, lat)]
pts[, `:=`(c_lon = lon + rnorm(.N, 0, 1e-3), c_lat = lat + rnorm(.N, 0, 1e-3))]
cat("n pairs:", nrow(pts), "\n")
t_terra <- system.time(d_t <- terra::distance(cbind(pts$c_lon, pts$c_lat), cbind(pts$lon, pts$lat), lonlat = TRUE, pairwise = TRUE))[["elapsed"]]
t_hav   <- system.time(d_h <- dt.haversine(pts$c_lat, pts$c_lon, pts$lat, pts$lon))[["elapsed"]]
cat(sprintf("distance call: terra %.2f s, haversine %.2f s\n", t_terra, t_hav))
rel <- (d_h - d_t) / d_t
cat(sprintf("terra - haversine: max abs %.3f m, median rel %.5f, range rel [%.5f, %.5f]\n",
            max(abs(d_h - d_t)), median(rel), min(rel), max(rel)))

# 2) full agregar_cnefe() with the haversine variant
t <- system.time(arqs <- agregar_cnefe(arq_pad, arq_set, "bench"))[["elapsed"]]
cat(sprintf("agregar_cnefe haversine: %.1f s\n", t))
cat(sprintf("hav,%d,agregar_cnefe,%.1f\n", uf, t), file = file.path(bench, "tempos.csv"), append = TRUE)

# 3) compare to run_new (terra)
md5 <- function(f) unname(tools::md5sum(f))
casos <- list.dirs(file.path(run_new, "data/cnefe_agregados_particionados/2022/bench"), recursive = FALSE, full.names = FALSE)
for (cs in casos) {
  rel <- file.path("data/cnefe_agregados_particionados/2022/bench", cs, paste0("estado=", sg), "part-0.parquet")
  tn <- setDT(read_parquet(file.path(run_new, rel))); th <- setDT(read_parquet(rel))
  same <- identical(md5(file.path(run_new, rel)), md5(rel))
  n_lon <- sum(!mapply(identical, tn$lon, th$lon)); n_lat <- sum(!mapply(identical, tn$lat, th$lat))
  n_dsv <- sum(!mapply(identical, tn$desvio_metros, th$desvio_metros))
  n_n   <- sum(!mapply(identical, tn$n_casos, th$n_casos))
  cat(sprintf("%-42s rows=%d md5 same=%s | differ: lon %d, lat %d, desvio %d (max |d| %.1f m), n_casos %d\n",
              cs, nrow(tn), same, n_lon, n_lat, n_dsv,
              max(abs(tn$desvio_metros - th$desvio_metros), na.rm = TRUE), n_n))
}
