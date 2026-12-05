# Item 7: roda unir_cnefe_agregado() reescrita (COPY direto, todos os nucleos, code_muni na chave)
# em sandbox, cronometra por caso e compara md5 com os arquivos nacionais v0.6.0 gravados pelo
# tar_make de 2026-12-04 (codigo antigo, 1546 s). Nao escreve em data/.
sandbox <- gsub("\\\\", "/", file.path(Sys.getenv("TEMP"), "claude/bench/item7"))
dir.create(sandbox, recursive = TRUE, showWarnings = FALSE)
src <- readLines("R/uniao_agregados.R")
src <- sub('"./data/cnefe_final_agregado_geocodebr/2022"', sprintf('"%s"', sandbox), src, fixed = TRUE)
eval(parse(text = src))
arqs <- list.files("data/cnefe_agregados_particionados/2022/v0.6.0", pattern = "parquet$",
                   recursive = TRUE, full.names = TRUE)
arqs <- sub("^data/", "./data/", arqs)
cat("arquivos de entrada:", length(arqs), "| threads:", parallelly::availableCores(), "\n")
t0 <- Sys.time()
out <- unir_cnefe_agregado(arqs, "v0.6.0")
t1 <- Sys.time()
cat(sprintf("\ntotal: %.1f s (%.1f min)\n", as.numeric(t1 - t0, units = "secs"), as.numeric(t1 - t0, units = "mins")))
ref <- file.path("data/cnefe_final_agregado_geocodebr/2022/v0.6.0", basename(out))
md5 <- data.frame(caso = sub(".parquet$", "", basename(out)),
                  MB_novo = round(file.size(out) / 1e6, 1), MB_ref = round(file.size(ref) / 1e6, 1),
                  identico = unname(tools::md5sum(out) == tools::md5sum(ref)))
print(md5, row.names = FALSE)
cat("\n12/12 identicos:", all(md5$identico), "\n")
