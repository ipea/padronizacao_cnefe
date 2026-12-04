repo <- "L:/Proj_acess_oport/git_rafa/padronizacao_cnefe"
.libPaths(c('C:/Users/r1701707/AppData/Local/Temp/2/claude/s/284989291192/scratchpad/rlib', .libPaths()))
.libPaths(c(file.path(repo, "renv/library/windows/R-4.6/x86_64-w64-mingw32"), .libPaths()))
suppressPackageStartupMessages({library(arrow); library(data.table); library(terra)})
cat("geosphere installed:", requireNamespace("geosphere", quietly = TRUE), "\n")
if (!requireNamespace("geosphere", quietly = TRUE)) quit(status = 0)
cat("geosphere version:", as.character(packageVersion("geosphere")), "\n")
dt.haversine <- function(lat_from, lon_from, lat_to, lon_to, r = 6378137) {
  radians <- pi/180
  lat_to <- lat_to*radians; lat_from <- lat_from*radians; lon_to <- lon_to*radians; lon_from <- lon_from*radians
  dLat <- lat_to - lat_from; dLon <- lon_to - lon_from
  a <- (sin(dLat/2)^2) + (cos(lat_from)*cos(lat_to))*(sin(dLon/2)^2)
  2*atan2(sqrt(a), sqrt(1-a))*r
}
set.seed(1)
pts <- setDT(read_parquet(file.path(Sys.getenv("TEMP"), "claude/bench/run_new/data/relacao_endereco_setor/2022/12_AC.parquet")))[!is.na(lon), .(lon, lat)]
pts[, `:=`(c_lon = lon + rnorm(.N, 0, 1e-3), c_lat = lat + rnorm(.N, 0, 1e-3))]
m1 <- cbind(pts$c_lon, pts$c_lat); m2 <- cbind(pts$lon, pts$lat)
tm <- function(e) system.time(e)[["elapsed"]]
t_terra <- tm(d_t <- terra::distance(m1, m2, lonlat = TRUE, pairwise = TRUE))
t_dt    <- tm(d_dt <- dt.haversine(pts$c_lat, pts$c_lon, pts$lat, pts$lon))
t_gh    <- tm(d_gh <- geosphere::distHaversine(m1, m2))
t_gg    <- tm(d_gg <- geosphere::distGeo(m1, m2))
cat(sprintf("n=%d  terra %.2fs | dt.haversine %.2fs | geosphere::distHaversine %.2fs | geosphere::distGeo %.2fs\n",
            nrow(pts), t_terra, t_dt, t_gh, t_gg))
cat("distHaversine == dt.haversine (identical):", identical(d_gh, d_dt), " max|diff| m:", max(abs(d_gh - d_dt)), "\n")
cat("distHaversine vs terra  max|diff| m:", max(abs(d_gh - d_t)), "\n")
cat("distGeo vs terra identical:", identical(d_gg, d_t), " max|diff| m:", max(abs(d_gg - d_t)), " n differ:", sum(d_gg != d_t), "\n")
