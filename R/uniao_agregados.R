# arqs_agregados <- tar_read(agregacao)
# versao_dados <- tar_read(versao_dados)
unir_cnefe_agregado <- function(arqs_agregados, versao_dados) {

  # banco em memoria: nada eh materializado, o COPY abaixo le os parquets, ordena e
  # grava em um unico passo (antes: CREATE TABLE em disco + COPY de volta, 2 escritas).
  # O sort pode extravasar para disco, dai o temp_directory explicito.
  tmpdir <- tempfile("duckdb_uniao_")
  dir.create(tmpdir)
  con <- duckdb::dbConnect(duckdb::duckdb())
  on.exit(
    {
      duckdb::dbDisconnect(con)
      unlink(tmpdir, recursive = TRUE)
    },
    add = TRUE
  )

  # este target roda sozinho no final (deployment = "main"), entao usa todos os
  # nucleos, nao o teto de 40 % reservado aos branches concorrentes.
  n <- DBI::dbExecute(
    con,
    glue::glue(
      "SET threads TO {parallelly::availableCores()};
       SET temp_directory = '{normalizePath(tmpdir, winslash = '/')}';"
    )
  )

  tipos_agr <- unique(basename(dirname(dirname(arqs_agregados))))

  arqs_tipo <- lapply(
    tipos_agr,
    function(tipo) {
      cli::cli_progress_step(glue::glue("Agregando caso {tipo}"))

      # lista arquivos
      arqs <- grepv(glue::glue("\\/{tipo}\\/"), arqs_agregados)
      lista_arqs <- paste(glue::glue("'{arqs}'"), collapse = ", ")

      # checa quais colunas estao presentes
      f1 <- arqs[[1]]
      cols <- DBI::dbGetQuery(
        con,
        glue::glue("DESCRIBE SELECT * FROM READ_PARQUET('{f1}');")
      )$column_name

      # colunas para dar sort. code_muni entra logo apos municipio para que a chave de
      # ordenacao seja unica por linha (nao ha municipios homonimos dentro de uma UF,
      # entao isso nao altera a ordem; garante que a saida seja deterministica).
      order_cols <- intersect(
        c("estado", "municipio", "code_muni", "logradouro", "numero", "cep", "localidade"),
        cols
      )

      # o sorting é descendente para estado. Isso porque os estados maiores/mais
      # populosos começam com letras finais do alfabeto (com algumas exceções)
      order_sql <- paste(
        ifelse(order_cols == "estado",
               "estado DESC",
               paste0(order_cols, " ASC")),
        collapse = ", "
      )

      dir_agr <- file.path(
        "./data/cnefe_final_agregado_geocodebr/2022",
        versao_dados
      )

      if (!dir.exists(dir_agr)) {
        dir.create(dir_agr, recursive = TRUE)
      }

      arq_destino <- file.path(dir_agr, glue::glue("{tipo}.parquet"))

      # le os parquets de todas as UFs, ordena pelas colunas-chave e grava o parquet nacional
      # em um unico passo, sem tabela intermediaria
      n <- DBI::dbExecute(
        con,
        glue::glue(
          "COPY
            (SELECT *
             FROM READ_PARQUET([{lista_arqs}])
             ORDER BY {order_sql})
            TO '{arq_destino}'
            (FORMAT parquet, COMPRESSION zstd, COMPRESSION_LEVEL 20);"
        )
      )

      cli::cli_progress_done()

      return(arq_destino)
    }
  )

  arqs_tipo <- unlist(arqs_tipo)

  return(arqs_tipo)
}
