repo <- "L:/Proj_acess_oport/git_rafa/padronizacao_cnefe"
.libPaths(c(file.path(repo, "renv/library/windows/R-4.6/x86_64-w64-mingw32"), .libPaths()))
suppressPackageStartupMessages({library(arrow); library(data.table); library(terra)})
dt.haversine <- function(lat_from, lon_from, lat_to, lon_to, r = 6378137) {
  radians <- pi/180
  lat_to <- lat_to*radians; lat_from <- lat_from*radians; lon_to <- lon_to*radians; lon_from <- lon_from*radians
  dLat <- lat_to - lat_from; dLon <- lon_to - lon_from
  a <- (sin(dLat/2)^2) + (cos(lat_from)*cos(lat_to))*(sin(dLon/2)^2)
  2*atan2(sqrt(a), sqrt(1-a))*r
}
haversine <- function(lat1, lon1, lat2, lon2, r = 6378137) {
  k <- pi / 180; lat1 <- lat1 * k; lat2 <- lat2 * k
  a <- sin((lat2 - lat1) / 2)^2 + cos(lat1) * cos(lat2) * sin((lon2 - lon1) * (k / 2))^2
  2 * r * asin(sqrt(pmin(a, 1)))
}
set.seed(1)
pts <- setDT(read_parquet(file.path(Sys.getenv("TEMP"), "claude/bench/run_new/data/relacao_endereco_setor/2022/12_AC.parquet")))[!is.na(lon), .(lon, lat)]
pts[, `:=`(c_lon = lon + rnorm(.N, 0, 1e-3), c_lat = lat + rnorm(.N, 0, 1e-3))]
m1 <- cbind(pts$c_lon, pts$c_lat); m2 <- cbind(pts$lon, pts$lat)
med <- function(e) { e <- substitute(e); median(replicate(5, system.time(eval(e, parent.frame(3)))[["elapsed"]])) }
t_terra <- med(d_t <- terra::distance(m1, m2, lonlat = TRUE, pairwise = TRUE))
t_dt    <- med(d_dt <- dt.haversine(pts$c_lat, pts$c_lon, pts$lat, pts$lon))
t_h2    <- med(d_h2 <- haversine(pts$c_lat, pts$c_lon, pts$lat, pts$lon))
cat(sprintf("n=%d (median of 5)  terra %.3fs | dt.haversine (atan2) %.3fs | haversine (asin) %.3fs\n", nrow(pts), t_terra, t_dt, t_h2))
cat("asin vs atan2: identical", identical(d_h2, d_dt), " max|diff| m:", max(abs(d_h2 - d_dt)), " n differ:", sum(d_h2 != d_dt), "\n")
cat("asin vs terra: max|diff| m:", max(abs(d_h2 - d_t)), " median rel:", median((d_h2 - d_t)/d_t), "\n")
