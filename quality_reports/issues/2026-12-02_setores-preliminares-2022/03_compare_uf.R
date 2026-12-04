# usage: Rscript 03_compare_uf.R <codigo_uf>
suppressMessages({library(data.table); library(arrow); library(dplyr); library(sf); library(duckspatial); library(DBI)})
args <- commandArgs(trailingOnly = TRUE); uf <- as.integer(args[1])
ROOT <- "L:/Proj_acess_oport/git_rafa/padronizacao_cnefe"
sigla <- enderecobr::padronizar_estados(uf, formato = "sigla")
cat("\n########## UF", uf, sigla, "##########\n")

cw <- read_parquet("../crosswalk_full.parquet"); setDT(cw)
cw <- cw[substr(pub, 1, 2) == sprintf("%02d", uf)]
pub_set <- unique(cw$pub); prelim_set <- unique(cw$prelim); g10_set <- unique(cw$g2010)

# --- cnefe original (read-only, one UF) ---
cnefe <- ipeadatalake::ler_cnefe(ano = 2022,
  colunas = c("code_state", "code_address", "lon", "lat", "code_sector"), verboso = FALSE) |>
  filter(code_state == uf) |> collect() |> unique()
setDT(cnefe)
cnefe[, code_sector := sub("P$", "", code_sector)]
cnefe <- unique(cnefe, by = "code_address")
cat("cnefe rows:", nrow(cnefe), "\n")

# --- current pipeline output ---
cur <- read_parquet(file.path(ROOT, "data/relacao_endereco_setor/2022", sprintf("%02d_%s.parquet", uf, sigla)),
                    col_select = c("code_address", "code_sector", "code_sector_rejeitado", "step")); setDT(cur)
cur[, cur_sector := sprintf("%.0f", fcoalesce(code_sector, code_sector_rejeitado))]
cur <- cur[, .(code_address, cur_sector, step, rejected = is.na(code_sector))]

d <- merge(cnefe, cur, by = "code_address", all.x = TRUE)
cat("cnefe rows without current output:", sum(is.na(d$step)), "\n")

# --- classify declared codes ---
d[, `:=`(in_pub = code_sector %in% pub_set, in_prelim = code_sector %in% prelim_set, in_2010 = code_sector %in% g10_set)]
cat("\n-- declared code class (points) --\n")
print(d[, .N, by = .(in_pub, in_prelim, in_2010)][order(-N)])
cat("codes not in pub: points =", sum(!d$in_pub), " distinct =", uniqueN(d[in_pub == FALSE, code_sector]),
    "; of those distinct, in prelim:", uniqueN(d[in_pub == FALSE & in_prelim == TRUE, code_sector]),
    " in 2010:", uniqueN(d[in_pub == FALSE & in_2010 == TRUE, code_sector]), "\n")

# --- proposed logic ---
mult <- cw[, .(n_pub = uniqueN(pub)), by = prelim]
d <- merge(d, mult, by.x = "code_sector", by.y = "prelim", all.x = TRUE)
d[, prop_step := fcase(in_pub, "A_pub",
                       in_prelim & n_pub == 1, "B_prelim_1to1",
                       in_prelim & n_pub > 1, "C_prelim_1toN",
                       default = "D_not_in_prelim")]
d[prop_step == "A_pub", prop_sector := code_sector]
one <- unique(cw[prelim %in% mult[n_pub == 1, prelim], .(prelim, pub)])
d[prop_step == "B_prelim_1to1", prop_sector := one[match(code_sector, prelim), pub]]

# geometry for C (and D fallback)
setores <- ddbs_open_dataset(file.path(ROOT, "data/census_tracts_2022.parquet")) |>
  filter(code_state == uf) |> ddbs_collect()
setores$code_tract <- sprintf("%.0f", as.numeric(setores$code_tract))
con <- ddbs_create_conn("tempdir"); on.exit(dbDisconnect(con), add = TRUE)
ddbs_write_table(con, setores, "setores", overwrite = TRUE)
cand <- unique(cw[, .(prelim, pub)])
dbWriteTable(con, "cand", as.data.frame(cand), overwrite = TRUE)

pC <- d[prop_step == "C_prelim_1toN", .(code_address, code_sector, lon, lat)]
if (nrow(pC) > 0) {
  pC_sf <- st_as_sf(as.data.frame(pC), coords = c("lon", "lat"), crs = 4674)
  ddbs_write_table(con, pC_sf, "pc", overwrite = TRUE)
  q <- "SELECT p.code_address, s.code_tract AS prop_sector,
               ST_Within(p.geometry, s.geometry) AS inside,
               ST_Distance(p.geometry, s.geometry) AS dist
        FROM pc p JOIN cand c ON p.code_sector = c.prelim
                  JOIN setores s ON c.pub = s.code_tract
        QUALIFY ROW_NUMBER() OVER (PARTITION BY p.code_address ORDER BY inside DESC, dist) = 1"
  rC <- dbGetQuery(con, q); setDT(rC)
  cat("\nC: points", nrow(pC), " resolved", nrow(rC), " inside a candidate:", sum(rC$inside), " nearest candidate:", sum(!rC$inside), "\n")
  d[rC, on = "code_address", `:=`(prop_sector = i.prop_sector, prop_inside = i.inside)]
}
# D: spatial within over the whole UF (same as current step 4), else NA
pD <- d[prop_step == "D_not_in_prelim", .(code_address, lon, lat)]
if (nrow(pD) > 0) {
  pD_sf <- st_as_sf(as.data.frame(pD), coords = c("lon", "lat"), crs = 4674)
  ddbs_write_table(con, pD_sf, "pd", overwrite = TRUE)
  rD <- dbGetQuery(con, "SELECT p.code_address, s.code_tract AS prop_sector FROM pd p JOIN setores s ON ST_Within(p.geometry, s.geometry)
                         QUALIFY ROW_NUMBER() OVER (PARTITION BY p.code_address) = 1"); setDT(rD)
  cat("D: points", nrow(pD), " resolved by within:", nrow(rD), "\n")
  d[rD, on = "code_address", prop_sector := i.prop_sector]
}

# --- compare ---
d[, agree := prop_sector == cur_sector]
cat("\n-- proposed step x current step (points) --\n")
print(dcast(d[, .N, by = .(prop_step, step)], prop_step ~ step, value.var = "N", fill = 0))
cat("\n-- agreement of final tract, by current step --\n")
print(d[, .(n = .N, agree = sum(agree, na.rm = TRUE), disagree = sum(!agree, na.rm = TRUE), prop_na = sum(is.na(prop_sector))), by = step][order(step)])
cat("\n-- agreement by proposed step --\n")
print(d[, .(n = .N, agree = sum(agree, na.rm = TRUE), disagree = sum(!agree, na.rm = TRUE), prop_na = sum(is.na(prop_sector))), by = prop_step][order(prop_step)])

# for disagreements: is the point inside the current tract? inside the proposed one?
dis <- d[agree == FALSE, .(code_address, lon, lat, cur_sector, prop_sector, step, prop_step, rejected)]
if (nrow(dis) > 0) {
  dis_sf <- st_as_sf(as.data.frame(dis), coords = c("lon", "lat"), crs = 4674)
  ddbs_write_table(con, dis_sf, "dis", overwrite = TRUE)
  chk <- dbGetQuery(con, "
    SELECT x.code_address,
           COALESCE(ST_Within(x.geometry, a.geometry), FALSE) AS in_cur,
           COALESCE(ST_Within(x.geometry, b.geometry), FALSE) AS in_prop,
           ST_Distance_Sphere(x.geometry, ST_ClosestPoint(a.geometry, x.geometry)) AS dist_cur_m,
           ST_Distance_Sphere(x.geometry, ST_ClosestPoint(b.geometry, x.geometry)) AS dist_prop_m
    FROM dis x LEFT JOIN setores a ON a.code_tract = x.cur_sector
               LEFT JOIN setores b ON b.code_tract = x.prop_sector
    QUALIFY ROW_NUMBER() OVER (PARTITION BY x.code_address ORDER BY in_cur DESC, in_prop DESC) = 1"); setDT(chk)
  dis <- merge(dis, chk, by = "code_address")
  cat("\n-- disagreements: where does the point actually fall? --\n")
  print(dis[, .N, by = .(step, prop_step, in_cur, in_prop)][order(step, -N)])
  cat("\nmedian dist to current tract (m) when outside it:", median(dis[in_cur == FALSE, dist_cur_m]),
      "; to proposed when outside it:", median(dis[in_prop == FALSE, dist_prop_m]), "\n")
  cat("disagreements with same municipality:", mean(substr(dis$cur_sector, 1, 7) == substr(dis$prop_sector, 1, 7), na.rm = TRUE), "\n")
}
write_parquet(d, sprintf("../compare_%02d_%s.parquet", uf, sigla))
