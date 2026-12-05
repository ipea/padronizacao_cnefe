# Inserted (source(local = TRUE)) right after step 4 in a patched copy of
# identificar_setores(). `con`, `cnefe_none`, `q2`, `cnefe4_com_setor_dist` are in scope.
# Times the current query and two alternatives on the real step-4 points, compares results.
out <- file.path(Sys.getenv("TEMP"), "claude/bench/item6/result.txt")
log6 <- function(...) cat(sprintf(...), "\n", file = out, append = TRUE)
tm <- function(expr) system.time(expr)[["elapsed"]]

n_pts <- nrow(cnefe_none)
n_set <- DBI::dbGetQuery(con, "SELECT COUNT(*) AS n FROM setores")$n
log6("UF %s: step-4 points = %d; tracts in UF = %d", codigo_uf, n_pts, n_set)

# (0) current query, re-run for timing
t0 <- tm(r0 <- DBI::dbGetQuery(con, q2))
log6("q_atual (QUALIFY ROW_NUMBER): %.1f s, %d rows", t0, nrow(r0))

# (a) boundaries once + GROUP BY / arg_min with the same tie-break (dist, code_tract)
qa <- "
  WITH b AS (
    SELECT code_tract, code_muni, ST_Boundary(geometry) AS borda FROM setores
  )
  SELECT c.code_address,
         arg_min(b.code_tract,
                 ROW(ST_Distance_Sphere(c.geometry, ST_ClosestPoint(b.borda, c.geometry)),
                     b.code_tract)) AS code_sector
  FROM cnefe_none AS c
  JOIN b ON c.code_muni = b.code_muni
  GROUP BY c.code_address;"
ta <- tryCatch(tm(ra <- DBI::dbGetQuery(con, qa)), error = function(e) { log6("qa ERROR: %s", conditionMessage(e)); NA })
if (!is.na(ta)) {
  m <- merge(r0, ra, by = "code_address", suffixes = c("_atual", "_a"))
  log6("q_a (arg_min): %.1f s, %d rows; same code_sector: %d / %d", ta, nrow(ra),
       sum(m$code_sector_atual == m$code_sector_a), nrow(m))
}

# (b) exact prefilter: planar nearest tract -> upper bound U (m); only score tracts whose
# planar distance in degrees can be below U: d_deg <= 1.05 * U / (111195 * cos(|lat| + 0.5 deg))
qb <- "
  WITH b AS (
    SELECT code_tract, code_muni, geometry, ST_Boundary(geometry) AS borda FROM setores
  ),
  cand AS (
    SELECT c.code_address, c.geometry AS g, b.code_tract, b.borda,
           ST_Distance(c.geometry, b.geometry) AS d_deg
    FROM cnefe_none AS c JOIN b ON c.code_muni = b.code_muni
  ),
  planar AS (
    SELECT code_address, arg_min(borda, d_deg) AS borda_p, any_value(g) AS g
    FROM cand GROUP BY code_address
  ),
  ub AS (
    SELECT code_address,
           ST_Distance_Sphere(g, ST_ClosestPoint(borda_p, g)) AS u_m,
           1.05 * ST_Distance_Sphere(g, ST_ClosestPoint(borda_p, g))
             / (111195.0 * cos(radians(abs(ST_Y(g)) + 0.5))) AS r_deg
    FROM planar
  )
  SELECT cand.code_address,
         arg_min(cand.code_tract,
                 ROW(ST_Distance_Sphere(cand.g, ST_ClosestPoint(cand.borda, cand.g)),
                     cand.code_tract)) AS code_sector
  FROM cand JOIN ub ON cand.code_address = ub.code_address
  WHERE cand.d_deg <= ub.r_deg
  GROUP BY cand.code_address;"
tb <- tryCatch(tm(rb <- DBI::dbGetQuery(con, qb)), error = function(e) { log6("qb ERROR: %s", conditionMessage(e)); NA })
if (!is.na(tb)) {
  m <- merge(r0, rb, by = "code_address", suffixes = c("_atual", "_b"))
  log6("q_b (prefilter+arg_min): %.1f s, %d rows; same code_sector: %d / %d", tb, nrow(rb),
       sum(m$code_sector_atual == m$code_sector_b), nrow(m))
  # how many candidates survive the prefilter, on average
  nc <- DBI::dbGetQuery(con, "
    WITH b AS (SELECT code_tract, code_muni, geometry FROM setores),
    cand AS (SELECT c.code_address, ST_Distance(c.geometry, b.geometry) AS d_deg
             FROM cnefe_none c JOIN b ON c.code_muni = b.code_muni)
    SELECT COUNT(*) AS pares, COUNT(DISTINCT code_address) AS pontos FROM cand;")
  log6("candidate pairs before prefilter: %d (%.0f per point)", nc$pares, nc$pares / nc$pontos)
}
